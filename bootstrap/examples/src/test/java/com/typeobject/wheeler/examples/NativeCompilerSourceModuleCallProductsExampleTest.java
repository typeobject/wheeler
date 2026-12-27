package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for module-wide source-call collection. */
final class NativeCompilerSourceModuleCallProductsExampleTest {
  private static final byte[] SOURCE =
      "foo(){bar()} bar(){foo()}".getBytes(StandardCharsets.UTF_8);
  private static final byte[] IMPORTED_SOURCE =
      "foo(){bar()}".getBytes(StandardCharsets.UTF_8);

  @Test
  void collectsAbsoluteCallsInCallableOrder() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false), SOURCE);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(2, machine.global("callCount"));
    assertEquals(6, machine.global("firstStart"));
    assertEquals(1, machine.global("firstTarget"));
    assertEquals(0, machine.global("firstStatement"));
    assertEquals(19, machine.global("secondStart"));
    assertEquals(0, machine.global("secondTarget"));
    assertEquals(1, machine.global("secondStatement"));
  }

  @Test
  void resolvesImportedTargetsAfterLocalMatching() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false, true), IMPORTED_SOURCE);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(1, machine.global("callCount"));
    assertEquals(6, machine.global("firstStart"));
    assertEquals(1, machine.global("firstTarget"));
    assertEquals(0, machine.global("firstStatement"));
  }

  @Test
  void rejectsDetachedModuleCallsAtomically() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(true), SOURCE);

    machine.run();

    assertEquals(0, machine.global("valid"));
    assertEquals(0, machine.global("callCount"));
    assertEquals(77, machine.global("firstStart"));
    assertEquals(78, machine.global("firstStatement"));
  }

  @Test
  void mergesBothRunsWithoutSeparatingTheirStatements() throws Exception {
    var machine = merged(2, 0, 17);
    var initial = machine.snapshot();
    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("count"));
    assertEquals(0, machine.global("first"));
    assertEquals(10, machine.global("middle"));
    assertEquals(17, machine.global("last"));
    assertEquals(1, machine.global("target"));
    assertEquals(1, machine.global("statement"));
    assertEquals(2, machine.global("endStatement"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
  }

  @Test
  void rejectsDuplicateOutOfOrderAndExcessiveMergedCallsAtomically() throws Exception {
    for (int[] run : new int[][] {{2, 0, 10}, {2, 17, 0}, {256, 0, 17}}) {
      var machine = merged(run[0], run[1], run[2]);
      CompilerMachineRunner.runWithoutRewindHistory(machine);

      assertEquals(0, machine.global("valid"));
      assertEquals(0, machine.global("count"));
      assertEquals(run[1], machine.global("first"));
      assertEquals(run[2], machine.global("middle"));
      assertEquals(77, machine.global("last"));
      assertEquals(2, machine.global("statement"));
      assertEquals(78, machine.global("endStatement"));
    }
  }

  private static VirtualMachine merged(int count, int first, int second) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_module_call_products"));
    sources.put("MergedCalls.w", """
        module example.merged_calls;

        import wheeler.compiler.closure.source_module_call_products;

        classical class MergedCalls {
          state long valid = 0;
          state long count = 0;
          state long first = 0;
          state long middle = 0;
          state long last = 0;
          state long target = 0;
          state long statement = 0;
          state long endStatement = 0;

          entry void main(borrow utf8 input) {
            region arena = new region(1700000, 15);
            words bodies = allocate(arena, 4096);
            words sizes = allocate(arena, 4096);
            words starts = allocate(arena, 4096);
            words lengths = allocate(arena, 4096);
            words arities = allocate(arena, 4096);
            words moduleStarts = allocate(arena, 4096);
            words moduleLengths = allocate(arena, 4096);
            words moduleRanks = allocate(arena, 4096);
            words ranks = allocate(arena, 4096);
            bytes names = allocateBytes(arena, 3);
            bytes modules = allocateBytes(arena, 1048576);
            words statements = allocate(arena, 28672);
            words calls = allocate(arena, 1024);
            words owners = allocate(arena, 256);

            set(bodies, 7, 42);
            set(sizes, 7, bufferLength(input));
            writeAscii(names, 0, "bar");
            writeAscii(modules, 0, "ab");
            set(lengths, 1, 3);
            set(moduleLengths, 0, 2);
            set(statements, 12289, 6);
            set(statements, 16385, 10);
            set(calls, 0, %d);
            set(calls, 1, %d);
            set(calls, 2, 77);
            set(calls, 256, 3);
            set(calls, 257, 3);
            set(owners, 1, 2);
            set(owners, 2, 78);

            SourceModuleCallPlan plan = appendQualifiedSourceModuleCallProducts(
              input, 42, 7, 1, bodies, sizes, names, starts, lengths, arities,
              1, 1, modules, moduleStarts, moduleLengths, moduleRanks, ranks,
              3, statements, %d, calls, owners
            );
            if (plan.valid) {
              valid = 1;
            }

            count = plan.callCount;
            first = calls[0];
            middle = calls[1];
            last = calls[2];
            target = calls[769];
            statement = owners[1];
            endStatement = owners[2];

            drop(owners);
            drop(calls);
            drop(statements);
            drop(modules);
            drop(names);
            drop(ranks);
            drop(moduleRanks);
            drop(moduleLengths);
            drop(moduleStarts);
            drop(arities);
            drop(lengths);
            drop(starts);
            drop(sizes);
            drop(bodies);
            drop(arena);
          }
        }
        """.formatted(first, second, count));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.merged_calls");
    return new VirtualMachine(program, "foo() ab::bar()  foo()".getBytes(StandardCharsets.UTF_8));
  }

  private static Program program(boolean detached) throws Exception {
    return program(detached, false);
  }

  private static Program program(boolean detached, boolean imported) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_module_call_products"));
    sources.put("SourceModuleCallProductsExample.w", """
        module example.source_module_call_products;

        import wheeler.compiler.closure.source_module_call_products;

        classical class SourceModuleCallProductsExample {
          state long valid = 0;
          state long callCount = 0;
          state long firstStart = 0;
          state long firstTarget = 0;
          state long firstStatement = 0;
          state long secondStart = 0;
          state long secondTarget = 0;
          state long secondStatement = 0;

          entry void main(borrow utf8 input) {
            region rows = new region(/* bytes= */ 468998, /* allocations= */ 10);
            words bodyStarts = allocate(rows, /* length= */ 4096);
            words bodyLengths = allocate(rows, /* length= */ 4096);
            bytes names = allocateBytes(rows, /* length= */ 6);
            words nameStarts = allocate(rows, /* length= */ 4096);
            words nameLengths = allocate(rows, /* length= */ 4096);
            words parameterCounts = allocate(rows, /* length= */ 4096);
            words statements = allocate(rows, /* length= */ 28672);
            words calls = allocate(rows, /* length= */ 1024);
            words callStatements = allocate(rows, /* length= */ 256);
            words dependencyRows = allocate(rows, /* length= */ DEPENDENCY_WORDS);
            writeAscii(names, 0, "foobar");
            set(bodyStarts, 0, 5);
            set(bodyLengths, 0, 7);
            set(bodyStarts, 1, 18);
            set(bodyLengths, 1, 7);
            set(nameStarts, 0, 0);
            set(nameLengths, 0, 3);
            set(nameStarts, 1, 3);
            set(nameLengths, 1, 3);
            set(statements, 0, 0);
            set(statements, 12288, STATEMENT_START);
            set(statements, 16384, 5);
            set(statements, 1, 1);
            set(statements, 12289, 19);
            set(statements, 16385, 5);
            set(calls, 0, 77);
            set(callStatements, 0, 78);
            DEPENDENCY_SETUP
            SourceModuleCallPlan plan = materializeSourceModuleCallProducts(
              input,
              /* archiveSourceStart= */ 0,
              /* firstCallable= */ 0,
              /* callableCount= */ CALLABLE_COUNT,
              bodyStarts,
              bodyLengths,
              names,
              nameStarts,
              nameLengths,
              parameterCounts,
              /* dependencyCount= */ DEPENDENCY_COUNT,
              dependencyRows,
              /* statementCount= */ STATEMENT_COUNT,
              statements,
              calls,
              callStatements
            );
            if (plan.valid) {
              valid = 1;
            }
            callCount = plan.callCount;
            firstStart = calls[0];
            firstTarget = calls[768];
            firstStatement = callStatements[0];
            secondStart = calls[1];
            secondTarget = calls[769];
            secondStatement = callStatements[1];
            drop(dependencyRows);
            drop(callStatements);
            drop(calls);
            drop(statements);
            drop(parameterCounts);
            drop(nameLengths);
            drop(nameStarts);
            drop(names);
            drop(bodyLengths);
            drop(bodyStarts);
            drop(rows);
          }
        }
        """
        .replace("STATEMENT_START", detached ? "7" : "6")
        .replace("CALLABLE_COUNT", imported ? "1" : "2")
        .replace("DEPENDENCY_COUNT", imported ? "1" : "0")
        .replace("DEPENDENCY_WORDS", imported ? "8192" : "1")
        .replace("STATEMENT_COUNT", imported ? "1" : "2")
        .replace("DEPENDENCY_SETUP", imported ? "set(dependencyRows, 4096, 1);" : ""));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.source_module_call_products");
  }
}
