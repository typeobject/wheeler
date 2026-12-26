package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for source-independent resolved loop operands and limits. */
final class NativeCompilerResolvedLoopProductsExampleTest {
  private static final String SOURCE = """
      classical class Example {
        private const long SECOND_LIMIT = 3;

        private void nested(long start) {
          long cursor = start;
          while (cursor < 2) limit 2 {
            cursor += 1;
          }
          while (0 < cursor) limit SECOND_LIMIT {
            cursor -= 1;
          }
        }
      }
      """.strip();

  @Test
  void resolvesParameterLocalLiteralReversedConditionsAndNamedLimits() throws Exception {
    VirtualMachine machine = new VirtualMachine(
        program(SOURCE, Mutation.NONE),
        SOURCE.getBytes(StandardCharsets.UTF_8),
        1);

    var initial = machine.snapshot();
    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(2, machine.global("conditionCount"));
    assertEquals(2, machine.global("loopCount"));
    assertEquals(1, machine.global("firstLeftKind"));
    assertEquals(2, machine.global("firstLeftOperand"));
    assertEquals(0, machine.global("firstRightKind"));
    assertEquals(2, machine.global("firstRightOperand"));
    assertEquals(1, machine.global("firstType"));
    assertEquals(0, machine.global("secondLeftKind"));
    assertEquals(0, machine.global("secondLeftOperand"));
    assertEquals(1, machine.global("secondRightKind"));
    assertEquals(2, machine.global("secondRightOperand"));
    assertEquals(2, machine.global("firstLimit"));
    assertEquals(3, machine.global("secondLimit"));
    assertEquals(1, machine.global("firstBodyCount"));
    assertEquals(1, machine.global("secondBodyCount"));
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  @Test
  void resolvesPackedNamesWithoutDeclarationsOrUniqueTextOccurrences() throws Exception {
    String source = "// café 𝄞 SECOND_LIMIT SECOND_LIMIT\n"
        + SOURCE.replace("private const long SECOND_LIMIT = 3;", "// imported value");
    VirtualMachine machine = new VirtualMachine(
        program(source, Mutation.NONE), source.getBytes(StandardCharsets.UTF_8), 1);
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("secondLimit"));
  }

  @Test
  void rejectsAUseBeforeDefinitionAndLeavesCallerRowsUntouched() throws Exception {
    String invalid = SOURCE.replace("long cursor = start;\n    while", "while");
    VirtualMachine machine = new VirtualMachine(
        program(invalid, Mutation.NONE),
        invalid.getBytes(StandardCharsets.UTF_8),
        1);

    machine.run();

    assertUnpublished(machine);
  }

  @Test
  void rejectsAnAmbiguousValueProductWithoutPublishingRows() throws Exception {
    VirtualMachine machine = new VirtualMachine(
        program(SOURCE, Mutation.DUPLICATE_VALUE),
        SOURCE.getBytes(StandardCharsets.UTF_8),
        1);

    machine.run();

    assertUnpublished(machine);
  }

  @Test
  void checksTheWholeConditionBeforePublishingEitherLoop() throws Exception {
    for (Mutation mutation : new Mutation[] {
        Mutation.WIDE_OPERAND, Mutation.INDIRECT_OPERAND, Mutation.CROSSED_CONDITION,
        Mutation.WRONG_ORDER, Mutation.BAD_FRAME, Mutation.FUTURE_DEFINITION
    }) {
      VirtualMachine machine = new VirtualMachine(
          program(SOURCE, mutation), SOURCE.getBytes(StandardCharsets.UTF_8), 1);
      machine.run();
      assertUnpublished(machine);
    }
  }

  @Test
  void acceptsTheLastLocalAndTheLargestNamedLimit() throws Exception {
    VirtualMachine machine = new VirtualMachine(
        program(SOURCE, Mutation.EXACT), SOURCE.getBytes(StandardCharsets.UTF_8), 1);
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(255, machine.global("secondRightOperand"));
    assertEquals(16_777_216, machine.global("secondLimit"));
  }

  @Test
  void rejectsInvalidNamedLimitProductsWithoutPublishingRows() throws Exception {
    for (Mutation mutation : new Mutation[] {
        Mutation.MISSING_LIMIT,
        Mutation.WRONG_LIMIT_TYPE,
        Mutation.DUPLICATE_LIMIT,
        Mutation.UNRESOLVED_LIMIT,
        Mutation.EXCESSIVE_LIMIT,
        Mutation.DUPLICATE_WRONG_TYPE,
        Mutation.DUPLICATE_UNRESOLVED,
        Mutation.FOREIGN_OWNER,
        Mutation.NEGATIVE_NAME_START,
        Mutation.EXCESSIVE_NAME_START,
        Mutation.TRUNCATED_NAME,
        Mutation.MISMATCHED_NAME
    }) {
      VirtualMachine machine = new VirtualMachine(
          program(SOURCE, mutation),
          SOURCE.getBytes(StandardCharsets.UTF_8),
          1);

      machine.run();

      assertUnpublished(machine);
    }
  }

  private static void assertUnpublished(VirtualMachine machine) {
    assertEquals(0, machine.global("valid"));
    assertEquals(0, machine.global("conditionCount"));
    assertEquals(0, machine.global("loopCount"));
    assertEquals(91, machine.global("firstLeftOperand"));
    assertEquals(92, machine.global("firstLimit"));
    assertEquals(3840, machine.global("unchangedCells"));
  }

  private static Program program(String source, Mutation mutation) throws Exception {
    int bodyStart = source.indexOf("{", source.indexOf("nested("));
    int bodyEnd = matchingClose(source, bodyStart) + 1;
    long limitNameStart = switch (mutation) {
      case NEGATIVE_NAME_START -> Long.MIN_VALUE;
      case EXCESSIVE_NAME_START -> Long.MAX_VALUE;
      case TRUNCATED_NAME -> 21;
      default -> 16;
    };
    int symbolType = mutation == Mutation.WRONG_LIMIT_TYPE ? 2 : 1;
    int symbolValue = switch (mutation) {
      case EXACT -> 16_777_216;
      case EXCESSIVE_LIMIT -> 16_777_217;
      default -> 3;
    };
    int symbolResolved = mutation == Mutation.UNRESOLVED_LIMIT ? 0 : 1;
    int symbolCount = switch (mutation) {
      case MISSING_LIMIT -> 0;
      case DUPLICATE_LIMIT, DUPLICATE_WRONG_TYPE, DUPLICATE_UNRESOLVED -> 2;
      default -> 1;
    };
    String valueMutation = mutation == Mutation.DUPLICATE_VALUE
        ? "set(values, 1024, values[1025]);\n"
            + "set(values, 2048, values[2049]);\n"
            + "set(values, 3072, values[3073]);\n"
            + "set(values, 4096, values[4097]);"
        : "";

    // Corrupt the second header after the structural pass. The first
    // condition and all sentinel cells must survive late rejection.
    String headerMutation = switch (mutation) {
      case WIDE_OPERAND -> "set(sourceConditions, 513, 9223372036854775807);";
      case INDIRECT_OPERAND -> "set(sourceConditions, 1025, 7);";
      case CROSSED_CONDITION -> "set(sourceLoops, 769, 0);";
      case WRONG_ORDER -> "set(sourceConditions, 1281, 0);";
      case BAD_FRAME -> "set(values, 3073, 256);";
      case EXACT -> "set(values, 3073, 255);";
      case FUTURE_DEFINITION -> "set(values, 4097, 12);";
      default -> "";
    };

    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.resolved_loop_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_loop_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_statement_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_value_products"));
    sources.put("ResolvedLoopProductsExample.w", """
        module example.resolved_loop_products;

        import wheeler.compiler.closure.resolved_loop_products;
        import wheeler.compiler.closure.source_loop_products;
        import wheeler.compiler.closure.source_statement_products;
        import wheeler.compiler.closure.source_value_products;

        classical class ResolvedLoopProductsExample {
          state long valid = 0;
          state long conditionCount = 0;
          state long loopCount = 0;
          state long firstLeftKind = 0;
          state long firstLeftOperand = 0;
          state long firstRightKind = 0;
          state long firstRightOperand = 0;
          state long firstType = 0;
          state long secondLeftKind = 0;
          state long secondLeftOperand = 0;
          state long secondRightKind = 0;
          state long secondRightOperand = 0;
          state long firstLimit = 0;
          state long secondLimit = 0;
          state long firstBodyCount = 0;
          state long secondBodyCount = 0;
          state long unchangedCells = 0;

          entry void main(borrow utf8 input, borrow mut bytes output) {
            region products = new region(/* bytes= */ 1511968, /* allocations= */ 19);
            bytes symbolNames = allocateBytes(products, 32);
            writeAscii(symbolNames, 16, "%s");
            words bodyStarts = allocate(products, /* length= */ 4096);
            words bodyLengths = allocate(products, /* length= */ 4096);
            words blocks = allocate(products, /* length= */ 6144);
            words sourceStatements = allocate(products, /* length= */ 24576);
            words sourceConditions = allocate(products, /* length= */ 1536);
            words sourceLoops = allocate(products, /* length= */ 2304);
            words values = allocate(products, /* length= */ 7168);
            words localCounts = allocate(products, /* length= */ 64);
            words statementLocals = allocate(products, /* length= */ 8192);
            words structuralStatements = allocate(products, /* length= */ 28672);
            words resolvedConditions = allocate(products, /* length= */ 1536);
            words resolvedLoops = allocate(products, /* length= */ 2304);
            words symbolOwners = allocate(products, /* length= */ 16384);
            words symbolStarts = allocate(products, /* length= */ 16384);
            words symbolLengths = allocate(products, /* length= */ 16384);
            words symbolTypes = allocate(products, /* length= */ 16384);
            words symbolValues = allocate(products, /* length= */ 16384);
            words symbolResolved = allocate(products, /* length= */ 16384);
            set(bodyStarts, 0, %d);
            set(bodyLengths, 0, %d);
            long conditionCell = 0;
            while (conditionCell < 1536) limit 1536 {
              set(resolvedConditions, conditionCell, 91);
              conditionCell += 1;
            }
            long loopCell = 0;
            while (loopCell < 2304) limit 2304 {
              set(resolvedLoops, loopCell, 92);
              loopCell += 1;
            }
            set(symbolOwners, 0, %d);
            long nameStart = %s;
            set(symbolStarts, 0, nameStart);
            set(symbolLengths, 0, 12);
            set(symbolTypes, 0, %d);
            set(symbolValues, 0, %d);
            set(symbolResolved, 0, %d);
            set(symbolOwners, 1, 0);
            set(symbolStarts, 1, nameStart);
            set(symbolLengths, 1, 12);
            set(symbolTypes, 1, %d);
            set(symbolValues, 1, 3);
            set(symbolResolved, 1, %d);
            SourceBlockProductPlan blockPlan = materializeSourceBlockProducts(
              input,
              /* archiveSourceStart= */ 0,
              /* firstCallable= */ 0,
              /* callableCount= */ 1,
              bodyStarts,
              bodyLengths,
              blocks
            );
            assert(blockPlan.valid);
            SourceStatementProductPlan statementPlan = materializeSourceStatementProducts(
              input,
              /* archiveSourceStart= */ 0,
              /* firstCallable= */ 0,
              /* callableCount= */ 1,
              bodyStarts,
              bodyLengths,
              sourceStatements
            );
            assert(statementPlan.valid);
            SourceValueProductPlan valuePlan = materializeSourceValueProducts(
              input,
              symbolNames, /* globalCount= */ 0, /* globalProductStart= */ 0, bodyLengths,
              /* archiveSourceStart= */ 0,
              /* firstCallable= */ 0,
              /* callableCount= */ 1,
              bodyStarts,
              statementPlan.statementCount,
              sourceStatements,
              /* statementStartRow= */ 16384,
              /* statementLengthRow= */ 20480,
              values,
              localCounts,
              statementLocals
            );
            assert(valuePlan.valid);
            %s
            SourceLoopProductPlan loopPlan = materializeSourceLoopProducts(
              input,
              blockPlan.blockCount,
              blocks,
              structuralStatements,
              sourceConditions,
              sourceLoops
            );
            assert(loopPlan.valid);
            %s
            ResolvedLoopProductPlan resolvedPlan = materializeResolvedLoopProducts(
              input,
              symbolNames,
              /* moduleOwner= */ 0,
              loopPlan.loopCount,
              sourceConditions,
              sourceLoops,
              valuePlan.valueCount,
              values,
              /* symbolCount= */ %d,
              symbolOwners,
              symbolStarts,
              symbolLengths,
              symbolTypes,
              symbolValues,
              symbolResolved,
              resolvedConditions,
              resolvedLoops
            );
            if (resolvedPlan.valid) {
              valid = 1;
            }
            conditionCount = resolvedPlan.conditionCount;
            loopCount = resolvedPlan.loopCount;
            firstLeftKind = resolvedConditions[256];
            firstLeftOperand = resolvedConditions[512];
            firstRightKind = resolvedConditions[768];
            firstRightOperand = resolvedConditions[1024];
            firstType = resolvedConditions[1280];
            secondLeftKind = resolvedConditions[257];
            secondLeftOperand = resolvedConditions[513];
            secondRightKind = resolvedConditions[769];
            secondRightOperand = resolvedConditions[1025];
            firstLimit = resolvedLoops[1024];
            secondLimit = resolvedLoops[1025];
            firstBodyCount = resolvedLoops[1792];
            secondBodyCount = resolvedLoops[1793];
            conditionCell = 0;
            while (conditionCell < 1536) limit 1536 {
              if (resolvedConditions[conditionCell] == 91) {
                unchangedCells += 1;
              }
              conditionCell += 1;
            }
            loopCell = 0;
            while (loopCell < 2304) limit 2304 {
              if (resolvedLoops[loopCell] == 92) {
                unchangedCells += 1;
              }
              loopCell += 1;
            }
            setOutputLength(output, 0);
            drop(symbolResolved);
            drop(symbolValues);
            drop(symbolTypes);
            drop(symbolLengths);
            drop(symbolStarts);
            drop(symbolOwners);
            drop(resolvedLoops);
            drop(resolvedConditions);
            drop(structuralStatements);
            drop(statementLocals);
            drop(localCounts);
            drop(values);
            drop(sourceLoops);
            drop(sourceConditions);
            drop(sourceStatements);
            drop(blocks);
            drop(bodyLengths);
            drop(bodyStarts);
            drop(symbolNames);
            drop(products);
          }
        }
        """.formatted(
            mutation == Mutation.MISMATCHED_NAME ? "SECOND_LIMIX" : "SECOND_LIMIT",
            SourceRanges.utf8Offset(source, bodyStart),
            SourceRanges.utf8Length(source, bodyStart, bodyEnd - bodyStart),
            mutation == Mutation.FOREIGN_OWNER ? 1 : 0,
            limitNameStart == Long.MIN_VALUE
                ? "-9223372036854775807 - 1" : Long.toString(limitNameStart),
            symbolType,
            symbolValue,
            symbolResolved,
            mutation == Mutation.DUPLICATE_WRONG_TYPE ? 2 : 1,
            mutation == Mutation.DUPLICATE_UNRESOLVED ? 0 : 1,
            valueMutation,
            headerMutation,
            symbolCount));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.resolved_loop_products");
  }

  private enum Mutation {
    NONE,
    EXACT,
    WIDE_OPERAND,
    INDIRECT_OPERAND,
    CROSSED_CONDITION,
    WRONG_ORDER,
    BAD_FRAME,
    FUTURE_DEFINITION,
    DUPLICATE_VALUE,
    MISSING_LIMIT,
    WRONG_LIMIT_TYPE,
    DUPLICATE_LIMIT,
    UNRESOLVED_LIMIT,
    EXCESSIVE_LIMIT,
    DUPLICATE_WRONG_TYPE,
    DUPLICATE_UNRESOLVED,
    FOREIGN_OWNER,
    NEGATIVE_NAME_START,
    EXCESSIVE_NAME_START,
    TRUNCATED_NAME,
    MISMATCHED_NAME
  }

  private static int matchingClose(String source, int open) {
    int depth = 0;
    for (int cursor = open; cursor < source.length(); cursor++) {
      if (source.charAt(cursor) == '{') {
        depth += 1;
      }
      if (source.charAt(cursor) == '}') {
        depth -= 1;
        if (depth == 0) {
          return cursor;
        }
      }
    }
    throw new IllegalArgumentException("Unbalanced fixture");
  }
}
