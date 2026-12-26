package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Keeps lexical visibility independent of the instruction splice. */
final class NativeCompilerAggregateFrontendBindingsExampleTest {
  private static final String CONSTRUCTOR = """
      value(values, 0, 0, 1, 1, 1, 0, 1);
      value(values, 1, 2, 1, 2, 4, 2, 1);
      value(values, 2, 4, 1, 3, 6, 4, 1);
      value(values, 3, 10, 3, 4, 5, 6, 10);
      set(operations, 0, 1);
      set(operations, 256, 10);
      set(operations, 512, 3);
      set(operations, 1280, 6);
      set(operations, 1536, 10);
      set(arguments, 2048, 14);
      set(arguments, 3072, 1);
      set(statements, 16384, 6);
      set(statements, 20480, 10);
      """;

  @Test
  void selectsTheLatestVisibleArgumentAtEitherSpliceAndRewinds() throws Exception {
    for (int splice : new int[] {1, 9}) {
      var machine = constructor("set(statements, 12288, " + splice + ");");
      var before = machine.snapshot();
      machine.run();
      assertEquals(1, machine.global("valid"));
      assertEquals(4, machine.global("destination"));
      assertEquals(-1, machine.global("owner"));
      assertEquals(2, machine.global("argument"));
      assertEquals(splice, machine.global("splice"));
      assertEquals(94, machine.global("tail"));

      while (machine.historySize() > 0) {
        machine.rewindOne();
      }

      assertEquals(before, machine.snapshot());
    }
  }

  @Test
  void bindsTheInnerFieldResultBeforeLookingForANamedOwner() throws Exception {
    var machine = machine("p.tag.code", 2, 0, 3, """
        value(values, 0, 0, 1, 2, 0, 0, 1);
        value(values, 1, 0, 0, 3, 5, 0, 5);
        value(values, 2, 6, 4, 4, 5, 0, 10);
        set(operations, 0, 3);
        set(operations, 512, 1);
        set(operations, 1536, 5);
        set(operations, 1, 3);
        set(operations, 513, 5);
        set(operations, 1537, 10);
        set(statements, 20480, 10);
        """);
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(2, machine.global("owner"));
    assertEquals(3, machine.global("destination"));
    assertEquals(3, machine.global("nextOwner"));
  }

  @Test
  void rejectsFutureAmbiguousOrDetachedValuesBeforePublication() throws Exception {
    for (String change : new String[] {
        "set(values, 4098, 4);", "set(values, 4096, 6); set(values, 4097, 6);",
        "set(values, 5120, 14); set(values, 5121, 14);",
        "set(values, 5122, 14);", "set(values, 3073, 256);",
        "set(operations, 1280, 9223372036854775807);",
        "set(arguments, 0, 9223372036854775807);", "set(arguments, 2048, 0);",
        "set(statements, 20480, 9);", "set(operations, 0, 6);"
    }) {
      var machine = constructor(change);
      machine.run();
      assertEquals(0, machine.global("valid"), change);
      assertEquals(90, machine.global("destination"), change);
      assertEquals(91, machine.global("owner"), change);
      assertEquals(92, machine.global("argument"), change);
      assertEquals(93, machine.global("splice"), change);
      assertEquals(94, machine.global("tail"), change);
    }
  }

  private static VirtualMachine constructor(String change) throws Exception {
    return machine("x x x new Box(x)", 1, 1, 4, CONSTRUCTOR + change);
  }

  private static VirtualMachine machine(String text, int operations, int arguments, int values,
      String setup) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.aggregate_frontend_bindings"));
    sources.put("Bind.w", """
        module example.bind;
        import wheeler.compiler.closure.aggregate_frontend_bindings;

        classical class Bind {
          state long valid = 0;
          state long destination = 0;
          state long owner = 0;
          state long argument = 0;
          state long splice = 0;
          state long nextOwner = 0;
          state long tail = 0;

          private void value(borrow mut words rows, long row, long name, long size,
            long local, long ordinal, long start, long length) {
            set(rows, 1024 + row, name);
            set(rows, 2048 + row, size);
            set(rows, 3072 + row, local);
            set(rows, 4096 + row, ordinal);
            set(rows, 5120 + row, start);
            set(rows, 6144 + row, length);
          }

          entry void main(borrow utf8 source, borrow mut bytes output) {
            region arena = new region(321536, 8);
            words operations = allocate(arena, 2048);
            words arguments = allocate(arena, 4096);
            words values = allocate(arena, 7168);
            words statements = allocate(arena, 24576);
            words destinations = allocate(arena, 256);
            words owners = allocate(arena, 256);
            words locals = allocate(arena, 1024);
            words placements = allocate(arena, 768);
            set(statements, 8192, 5);
            set(statements, 12288, 1);
            set(destinations, 0, 90);
            set(owners, 0, 91);
            set(locals, 0, 92);
            set(placements, 512, 93);
            set(placements, 513, 94);
            %s
            AggregateFrontendBindingPlan plan = projectAggregateFrontendBindings(
              source, %d, operations, %d, arguments, %d, values, 1, statements,
              destinations, owners, locals, placements
            );
            if (plan.valid) {
              valid = 1;
            }
            destination = destinations[0];
            owner = owners[0];
            nextOwner = owners[1];
            argument = locals[0];
            splice = placements[512];
            tail = placements[513];
            setOutputLength(output, 0);
            drop(placements);
            drop(locals);
            drop(owners);
            drop(destinations);
            drop(statements);
            drop(values);
            drop(arguments);
            drop(operations);
            drop(arena);
          }
        }
        """.formatted(setup, operations, arguments, values));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.bind");
    return new VirtualMachine(program, text.getBytes(StandardCharsets.UTF_8), 1);
  }
}
