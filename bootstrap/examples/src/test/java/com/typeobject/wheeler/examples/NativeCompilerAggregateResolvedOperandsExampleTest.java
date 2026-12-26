package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Checks the last constructor and projection slots before any operand becomes visible. */
final class NativeCompilerAggregateResolvedOperandsExampleTest {
  @Test
  void joinsTheLastVariantWindowAndAnIndexedSliceAndRewinds() throws Exception {
    var machine = machine("");
    var before = machine.snapshot();
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(0x0510, machine.global("opcode"));
    assertEquals(63, machine.global("descriptor"));
    assertEquals(127, machine.global("tag"));
    assertEquals(254, machine.global("base"));
    assertEquals(2, machine.global("width"));
    assertEquals(0x0531, machine.global("projection"));
    assertEquals(255, machine.global("index"));
    assertEquals(93, machine.global("tail"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(before, machine.snapshot());
  }

  @Test
  void rejectsExcessLocalDescriptorAndTagBeforeAnyPublication() throws Exception {
    for (String change : new String[] {
        "set(destinations, 1, 256);", "set(owners, 1, 256);",
        "set(locals, 2, 256);", "set(locals, 1, 253);",
        "set(locals, 0, 9223372036854775807);", "set(constructors, 256, 64);",
        "set(constructors, 512, 128);", "set(projections, 1, OPCODE_RECORD_GET);",
        "set(arguments, 2, 0);", "set(arguments, 1026, 1);", "set(operations, 1793, 3);"
    }) {
      var machine = machine(change);
      machine.run();
      assertEquals(0, machine.global("valid"), change);
      assertEquals(91, machine.global("opcode"), change);
      assertEquals(92, machine.global("index"), change);
      assertEquals(93, machine.global("tail"), change);
    }
  }

  private static VirtualMachine machine(String change) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.aggregate_resolved_operands"));
    sources.put("Operands.w", """
        module example.operands;
        import wheeler.compiler.closure.aggregate_resolved_operands;
        import wheeler.compiler.storage_opcodes;

        classical class Operands {
          state long valid = 0;
          state long opcode = 0;
          state long descriptor = 0;
          state long tag = 0;
          state long base = 0;
          state long width = 0;
          state long projection = 0;
          state long index = 0;
          state long tail = 0;

          entry void main() {
            region arena = new region(90112, 9);
            words operations = allocate(arena, 2048);
            words arguments = allocate(arena, 4096);
            words locals = allocate(arena, 1024);
            words constructors = allocate(arena, 768);
            words projections = allocate(arena, 1024);
            words destinations = allocate(arena, 256);
            words owners = allocate(arena, 256);
            words slices = allocate(arena, 256);
            words resolved = allocate(arena, 1536);
            set(operations, 0, 2);
            set(operations, 1, 4);
            set(operations, 1793, 2);
            set(arguments, 1025, 1);
            set(arguments, 2, 1);
            set(locals, 0, 254);
            set(locals, 1, 255);
            set(locals, 2, 255);
            set(constructors, 0, OPCODE_VARIANT_NEW);
            set(constructors, 256, 63);
            set(constructors, 512, 127);
            set(projections, 1, OPCODE_SLICE_GET);
            set(destinations, 1, 1);
            set(owners, 1, 2);
            set(resolved, 0, 91);
            set(resolved, 769, 92);
            set(resolved, 770, 93);
            %s
            if (assembleAggregateResolvedOperands(2, operations, 3, arguments, locals,
              constructors, projections, destinations, owners, slices, resolved)) {
              valid = 1;
            }
            opcode = resolved[0];
            descriptor = resolved[512];
            tag = resolved[768];
            base = resolved[1024];
            width = resolved[1280];
            projection = resolved[1];
            index = resolved[769];
            tail = resolved[770];
            drop(resolved);
            drop(slices);
            drop(owners);
            drop(destinations);
            drop(projections);
            drop(constructors);
            drop(locals);
            drop(arguments);
            drop(operations);
            drop(arena);
          }
        }
        """.formatted(change));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.operands");
    return new VirtualMachine(program);
  }
}
