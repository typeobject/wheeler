package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for root source-call instruction products. */
final class NativeCompilerSourceCallInstructionProductsExampleTest {
  @Test
  void plansCallsAcrossDirectAndLoopProductsInSourceOrder() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false, 0), new byte[0]);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("instructionCount"));
    assertEquals(80, machine.global("length"));
    assertEquals(9, machine.global("lateInstruction"));
    assertEquals(2, machine.global("earlyInstruction"));
    assertEquals(64, machine.global("lateCodeStart"));
    assertEquals(0, machine.global("earlyCodeStart"));
    assertEquals(16, machine.global("lateLength"));
    assertEquals(64, machine.global("earlyLength"));
  }

  @Test
  void retainsNestedStartsForLoopCoordinatePublication() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(true, 0), new byte[0]);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(7, machine.global("lateInstruction"));
    assertEquals(0, machine.global("earlyInstruction"));
    assertEquals(64, machine.global("lateCodeStart"));
    assertEquals(0, machine.global("earlyCodeStart"));
  }

  @Test
  void plansWideArgumentWindowsInSourceOrder() throws Exception {
    for (int arity : new int[] {8, 55, 64}) {
      VirtualMachine machine = new VirtualMachine(program(false, arity), new byte[0]);
      var initial = machine.snapshot();
      machine.run();
      assertEquals(1, machine.global("valid"));
      assertEquals(arity * 4 + 3, machine.global("instructionCount"));
      assertEquals(arity * 96 + 96, machine.global("length"));
      assertEquals(arity * 2 + 9, machine.global("lateInstruction"));
      assertEquals(arity * 48 + 64, machine.global("lateCodeStart"));
      assertEquals(arity * 48 + 32, machine.global("lateLength"));
      assertEquals(arity * 48 + 64, machine.global("earlyLength"));
      while (machine.historySize() > 0) {
        machine.rewindOne();
      }
      assertEquals(initial, machine.snapshot());
    }
  }

  @Test
  void rejectsInvalidAritiesBeforePublishingAnyWindow() throws Exception {
    for (int arity : new int[] {-1, 65}) {
      VirtualMachine machine = new VirtualMachine(program(false, arity), new byte[0]);
      machine.run();
      assertEquals(0, machine.global("valid"));
      assertEquals(77, machine.global("lateInstruction"));
      assertEquals(88, machine.global("lateCodeStart"));
    }
  }

  @Test
  void rejectsInvalidAndOverflowingPrefixesBeforePublication() throws Exception {
    for (String change : new String[] {
        "set(loopWindows, 256, 9223372036854775807);",
        "set(loopWindows, 256, -1);", "set(loopWindows, 256, 0);",
        "set(directs, 8192, 0);",
        "set(directs, 0, 4);", "set(statements, 12291, 150);",
        "set(statements, 12291, 32768);", "set(callStatements, 0, 4);"
    }) {
      var machine = new VirtualMachine(program(false, 0, change), new byte[0]);
      machine.run();
      assertEquals(0, machine.global("valid"), change);
      assertEquals(77, machine.global("lateInstruction"), change);
      assertEquals(88, machine.global("lateCodeStart"), change);
    }
  }

  @Test
  void fitsTheLastInstructionOnlyWhenTheWholeCallFits() throws Exception {
    for (int extra = 0; extra < 2; extra++) {
      String change = "set(loopWindows, 256, " + (32763 + extra) + ");";
      var machine = new VirtualMachine(program(false, 0, change), new byte[0]);
      machine.run();
      assertEquals(1 - extra, machine.global("valid"));
      assertEquals(extra == 0 ? 32767 : 77, machine.global("lateInstruction"));
    }
  }

  private static Program program(boolean nested, int arity) throws Exception {
    return program(nested, arity, "");
  }

  private static Program program(boolean nested, int arity, String change) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_call_instruction_products"));
    sources.put("SourceCallInstructionProductsExample.w", """
        module example.source_call_instruction_products;

        import wheeler.compiler.closure.source_call_instruction_products;

        classical class SourceCallInstructionProductsExample {
          state long valid = 0;
          state long instructionCount = 0;
          state long length = 0;
          state long lateInstruction = 0;
          state long earlyInstruction = 0;
          state long lateCodeStart = 0;
          state long earlyCodeStart = 0;
          state long lateLength = 0;
          state long earlyLength = 0;

          entry void main(borrow utf8 input) {
            assert(bufferLength(input) == 0);
            region rows = new region(/* bytes= */ 503808, /* allocations= */ 9);
            words calls = allocate(rows, /* length= */ 1024);
            words callStatements = allocate(rows, /* length= */ 256);
            words callArgumentCounts = allocate(rows, /* length= */ 256);
            words statements = allocate(rows, /* length= */ 28672);
            words directs = allocate(rows, /* length= */ 28672);
            words loops = allocate(rows, /* length= */ 2304);
            words loopWindows = allocate(rows, /* length= */ 768);
            words instructionStarts = allocate(rows, /* length= */ 256);
            words callWindows = allocate(rows, /* length= */ 768);
            set(callArgumentCounts, 0, ARITY);
            set(callArgumentCounts, 1, ARITY);
            set(calls, 256, 0);
            set(calls, 257, 1);
            set(callStatements, 0, 3);
            set(callStatements, 1, 2);
            set(statements, 0, 0);
            set(statements, 4096, 0);
            set(statements, 8192, 0);
            set(statements, 12288, 100);
            set(statements, 1, 0);
            set(statements, 4097, 0);
            set(statements, 8193, 1);
            set(statements, 12289, 200);
            set(statements, 2, 0);
            set(statements, 4098, NESTED_BLOCK);
            set(statements, 8194, 2);
            set(statements, 12290, 150);
            set(statements, 3, 0);
            set(statements, 4099, 0);
            set(statements, 8195, 3);
            set(statements, 12291, 300);
            set(directs, 0, 0);
            set(directs, 8192, 2);
            set(loops, 0, 0);
            set(loops, 512, 1);
            set(loops, 2048, 1);
            set(loopWindows, 256, 5);
            set(instructionStarts, 0, 77);
            set(callWindows, 0, 88);
            %s
            SourceCallInstructionPlan plan = materializeSourceCallInstructionProducts(
              /* callCount= */ 2,
              calls,
              callStatements,
              callArgumentCounts,
              /* statementCount= */ 4,
              statements,
              /* directCount= */ 1,
              directs,
              /* loopCount= */ 1,
              loops,
              loopWindows,
              instructionStarts,
              callWindows
            );
            if (plan.valid) {
              valid = 1;
            } else {
              long row = 0;
              while (row < 768) limit 768 {
                long expectedWindow = 0;
                if (row == 0) { expectedWindow = 88; }
                assert(callWindows[row] == expectedWindow);
                if (row < 256) {
                  long expectedStart = 0;
                  if (row == 0) { expectedStart = 77; }
                  assert(instructionStarts[row] == expectedStart);
                }
                row += 1;
              }
            }
            instructionCount = plan.instructionCount;
            length = plan.length;
            lateInstruction = instructionStarts[0];
            earlyInstruction = instructionStarts[1];
            lateCodeStart = callWindows[0];
            earlyCodeStart = callWindows[1];
            lateLength = callWindows[512];
            earlyLength = callWindows[513];
            drop(callWindows);
            drop(instructionStarts);
            drop(loopWindows);
            drop(loops);
            drop(directs);
            drop(statements);
            drop(callArgumentCounts);
            drop(callStatements);
            drop(calls);
            drop(rows);
          }
        }
        """.formatted(change).replace("NESTED_BLOCK", nested ? "1" : "0")
            .replace("ARITY", Integer.toString(arity)));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.source_call_instruction_products");
  }
}
