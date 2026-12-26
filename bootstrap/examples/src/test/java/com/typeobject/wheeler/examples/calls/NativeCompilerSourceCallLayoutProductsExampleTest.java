package com.typeobject.wheeler.examples.calls;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.examples.CompilerMachineRunner;
import com.typeobject.wheeler.examples.CompilerSources;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for pre-coordinate source-call layouts. */
final class NativeCompilerSourceCallLayoutProductsExampleTest {
  @Test
  void validatesMeasuredWidthsAgainstTypedCallLayouts() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false, 1, 0, ""), new byte[0]);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("callCount"));
    assertEquals(6, machine.global("localTypeCount"));
    assertEquals(1, machine.global("firstKind"));
    assertEquals(2, machine.global("secondKind"));
    assertEquals(0, machine.global("thirdKind"));
    assertEquals(4, machine.global("firstWidth"));
    assertEquals(2, machine.global("secondWidth"));
    assertEquals(0, machine.global("thirdWidth"));
    assertEquals(3, machine.global("firstOwner"));
  }

  @Test
  void rejectsTypeMismatchBeforeWidthPublication() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(true, 1, 0, ""), new byte[0]);

    machine.run();

    assertEquals(0, machine.global("valid"));
    assertEquals(4, machine.global("firstWidth"));
    assertEquals(91, machine.global("firstKind"));
    assertEquals(92, machine.global("firstCallWidth"));
  }

  @Test
  void validatesWideArgumentsAtTheLastCompleteTargetWindow() throws Exception {
    for (int arity : new int[] {8, 55, 64}) {
      VirtualMachine machine = new VirtualMachine(program(false, arity, 16384 - arity, ""), new byte[0]);
      CompilerMachineRunner.runWithoutRewindHistory(machine);
      assertEquals(1, machine.global("valid"));
      assertEquals(arity * 2 + 4, machine.global("localTypeCount"));
      assertEquals(arity * 2 + 2, machine.global("firstWidth"));
    }
  }

  @Test
  void rejectsExcessArgumentsAndInvalidIndexesBeforeReadingTypes() throws Exception {
    VirtualMachine excess = new VirtualMachine(program(false, 65, 0, ""), new byte[0]);
    CompilerMachineRunner.runWithoutRewindHistory(excess);
    assertEquals(0, excess.global("valid"));
    for (String mutation : new String[] {
        "set(sourceCalls, 512, 63);",
        "set(sourceCalls, 514, 1);",
        "set(sourceCalls, 768, 4096);",
        "set(argumentStarts, 0, -9223372036854775807 - 1);",
        "set(targetParameterStarts, 0, -9223372036854775807 - 1);",
        "set(argumentStarts, 0, 1);",
        "set(argumentStarts, 0, 16321);",
        "set(targetParameterStarts, 0, 16321);",
        "set(targetParameterTypes, 63, 2);"
    }) {
      VirtualMachine machine = new VirtualMachine(program(false, 64, 0, mutation), new byte[0]);
      CompilerMachineRunner.runWithoutRewindHistory(machine);
      assertEquals(0, machine.global("valid"), mutation);
    }
  }

  @Test
  void doesNotInterpretSignatureTypeCodesAsCallDestinationKinds() throws Exception {
    for (int type : new int[] {-1, 3, 4, 5, 6, 7, 8, 9, 10}) {
      VirtualMachine machine = new VirtualMachine(program(false, 1, 0,
          "set(targetResultTypes, 2, " + type + ");"), new byte[0]);
      CompilerMachineRunner.runWithoutRewindHistory(machine);
      assertEquals(0, machine.global("valid"), "signature type " + type);
      assertEquals(91, machine.global("firstKind"));
      assertEquals(92, machine.global("firstCallWidth"));
    }
  }

  private static Program program(boolean mismatch, int arity, int parameterStart, String mutation)
      throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_call_layout_products"));
    sources.put("SourceCallLayoutProductsExample.w", """
        module example.source_call_layout_products;

        import wheeler.compiler.closure.source_call_layout_products;

        classical class SourceCallLayoutProductsExample {
          private const long ARGUMENT_TYPE_ROW = 16384;
          private const long ARGUMENT_WORDS = ARGUMENT_TYPE_ROW * 2;
          private const long ROW_BYTES = 516096 + ARGUMENT_WORDS * 8;
          state long valid = 0;
          state long callCount = 0;
          state long localTypeCount = 0;
          state long firstKind = 0;
          state long secondKind = 0;
          state long thirdKind = 0;
          state long firstWidth = 0;
          state long secondWidth = 0;
          state long thirdWidth = 0;
          state long firstOwner = 0;
          state long firstCallWidth = 0;

          entry void main(borrow utf8 input) {
            assert(bufferLength(input) == 0);
            region rows = new region(/* bytes= */ ROW_BYTES, /* allocations= */ 13);
            words sourceCalls = allocate(rows, /* length= */ 1024);
            words callStatements = allocate(rows, /* length= */ 256);
            words argumentStarts = allocate(rows, /* length= */ 256);
            words argumentCounts = allocate(rows, /* length= */ 256);
            words arguments = allocate(rows, /* length= */ ARGUMENT_WORDS);
            words targetParameterStarts = allocate(rows, /* length= */ 4096);
            words targetParameterCounts = allocate(rows, /* length= */ 4096);
            words targetParameterTypes = allocate(rows, /* length= */ 16384);
            words targetResultTypes = allocate(rows, /* length= */ 4096);
            words statements = allocate(rows, /* length= */ 28672);
            words statementWidths = allocate(rows, /* length= */ 4096);
            words resolvedCalls = allocate(rows, /* length= */ 1024);
            words callWidths = allocate(rows, /* length= */ 256);
            set(sourceCalls, 0, 10);
            set(sourceCalls, 512, ARITY);
            set(sourceCalls, 768, 0);
            set(sourceCalls, 1, 20);
            set(sourceCalls, 769, 1);
            set(sourceCalls, 2, 30);
            set(sourceCalls, 770, 2);
            set(callStatements, 0, 0);
            set(callStatements, 1, 1);
            set(callStatements, 2, 2);
            set(argumentStarts, 0, 0);
            set(argumentCounts, 0, ARITY);
            set(argumentStarts, 1, ARITY);
            set(argumentStarts, 2, ARITY);
            set(targetParameterStarts, 0, PARAMETER_START);
            set(targetParameterCounts, 0, ARITY);
            long argument = 0;
            while (argument < ARITY) limit 65 {
              set(arguments, ARGUMENT_TYPE_ROW + argument, 1);
              set(targetParameterTypes, PARAMETER_START + argument, 1);
              argument += 1;
            }
            set(arguments, ARGUMENT_TYPE_ROW + ARITY - 1, ACTUAL_ARGUMENT_TYPE);
            set(targetResultTypes, 0, 1);
            set(targetResultTypes, 1, 2);
            set(statements, 0, 3);
            set(statements, 1, 4);
            set(statements, 2, 5);
            set(statementWidths, 0, FIRST_WIDTH);
            set(statementWidths, 1, 2);
            set(resolvedCalls, 256, 91);
            set(callWidths, 0, 92);
            MUTATION
            SourceCallLayoutPlan plan = materializeSourceCallLayoutProducts(
              /* callCount= */ 3,
              sourceCalls,
              callStatements,
              argumentStarts,
              argumentCounts,
              arguments,
              /* targetCount= */ 3,
              targetParameterStarts,
              targetParameterCounts,
              targetParameterTypes,
              targetResultTypes,
              statements,
              statementWidths,
              resolvedCalls,
              callWidths
            );
            if (plan.valid) {
              valid = 1;
            } else {
              long row = 0;
              while (row < 4096) limit 4096 {
                long expectedWidth = 0;
                if (row == 0) { expectedWidth = FIRST_WIDTH; }
                if (row == 1) { expectedWidth = 2; }
                assert(statementWidths[row] == expectedWidth);
                if (row < 1024) {
                  long expectedCall = 0;
                  if (row == 256) { expectedCall = 91; }
                  assert(resolvedCalls[row] == expectedCall);
                }
                if (row < 256) {
                  long expectedCallWidth = 0;
                  if (row == 0) { expectedCallWidth = 92; }
                  assert(callWidths[row] == expectedCallWidth);
                }
                row += 1;
              }
            }
            callCount = plan.callCount;
            localTypeCount = plan.localTypeCount;
            firstKind = resolvedCalls[256];
            secondKind = resolvedCalls[257];
            thirdKind = resolvedCalls[258];
            firstWidth = statementWidths[0];
            secondWidth = statementWidths[1];
            thirdWidth = statementWidths[2];
            firstOwner = resolvedCalls[0];
            firstCallWidth = callWidths[0];
            drop(callWidths);
            drop(resolvedCalls);
            drop(statementWidths);
            drop(statements);
            drop(targetResultTypes);
            drop(targetParameterTypes);
            drop(targetParameterCounts);
            drop(targetParameterStarts);
            drop(arguments);
            drop(argumentCounts);
            drop(argumentStarts);
            drop(callStatements);
            drop(sourceCalls);
            drop(rows);
          }
        }
        """.replace("ACTUAL_ARGUMENT_TYPE", mismatch ? "2" : "1")
            .replace("FIRST_WIDTH", Integer.toString(arity * 2 + 2))
            .replace("ARITY", Integer.toString(arity))
            .replace("PARAMETER_START", Integer.toString(parameterStart))
            .replace("MUTATION", mutation));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.source_call_layout_products");
  }
}
