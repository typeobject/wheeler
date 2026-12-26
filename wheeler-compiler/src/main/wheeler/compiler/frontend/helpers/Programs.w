//! Checks a single helper and its entry against the same result convention.

module wheeler.compiler.helper_programs;

import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.call_argument_sources;
import wheeler.compiler.call_forms;
import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_calls;
import wheeler.compiler.helper_parameter_types;
import wheeler.compiler.helper_signatures;
import wheeler.compiler.ir;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.named_comparison_kinds;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.resolved_local_copy_kinds;
import wheeler.compiler.resolved_local_pair_assertions;
import wheeler.compiler.resolved_local_result_kinds;
import wheeler.compiler.resolved_local_returns;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.sequences;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.wide_local_calls;

classical class HelperPrograms {
  private const long LOGICAL_ASSERTION_LOCALS = 3;
  private const long COMPUTED_PRELUDE_RESULT_OFFSET = 3;
  private const long COMPUTED_PRELUDE_LOCAL_WIDTH = 4;

  /// A valid body owns its statements and the index of any result-slot operation.
  public record CheckedHelper(HelperBody body, boolean valid) {}

  /// The forward calls and their inverses surround the ordinary statements.
  /// A negative statement count marks an invalid entry.
  public record HelperEntry(long count, long calls, long beforeReverse, boolean library) {}

  private boolean signedResultSlotCall(long opcode) {
    if (opcode == STATEMENT_LOCAL_CALL_NAMED) {
      return true;
    }

    if (opcode == STATEMENT_LOCAL_CALL_ARGUMENT_NAMED) {
      return true;
    }

    if (opcode == STATEMENT_LOCAL_CALL_LOCAL_ARGUMENT_NAMED) {
      return true;
    }

    if (wideLocalCallStatement(opcode)) {
      return true;
    }

    return twoArgumentSignedResultCall(opcode);
  }

  private boolean booleanResultStatement(long opcode) {
    if (opcode == STATEMENT_RETURN_BOOLEAN) {
      return true;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      return true;
    }

    if (returnComparisonStatement(opcode)) {
      return true;
    }

    if (resolvedLocalReturn(opcode)) {
      return resolvedSignedLocalReturn(opcode) == false;
    }

    return false;
  }

  private boolean signedResultStatement(long opcode) {
    if (opcode == STATEMENT_RETURN_LONG) {
      return true;
    }

    if (resolvedSignedLocalReturn(opcode)) {
      return true;
    }

    if (returnLocalBinaryStatement(opcode)) {
      return true;
    }

    return returnLocalPairStatement(opcode);
  }

  private boolean ordinaryBodyValid(StatementSequence sequence, long kind) {
    // Only the last statement may return a value. Void helpers have no
    // result, so their entire body goes through the same prelude check.
    long prelude = sequence.count;
    if (HELPER_REVERSIBLE < kind) {
      if (prelude == 0) {
        return false;
      }

      prelude -= 1;
    }

    long index = 0;
    while (index < prelude) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[index];
      if (signedResultStatement(opcode)) {
        return false;
      }

      if (booleanResultStatement(opcode)) {
        return false;
      }

      index += 1;
    }

    if (kind == HELPER_VOID) {
      return true;
    }

    if (kind == HELPER_REVERSIBLE) {
      return reversibleSequenceValid(sequence);
    }

    long result = sequence.opcodes[prelude];
    if (booleanResultHelper(kind)) {
      return booleanResultStatement(result);
    }

    if (kind == HELPER_SIGNED_TWO) {
      if (0 < prelude) {
        return resolvedSignedLocalReturn(result);
      }

      if (returnLocalPairStatement(result)) {
        return true;
      }

      return returnLocalBinaryStatement(result);
    }

    return signedResultStatement(result);
  }

  private boolean parameterSource(long source, long count) {
    if (source < 0) {
      return false;
    }

    return source < count;
  }

  private long computedResult(StatementSequence sequence, long parameterCount) {
    long resultIndex = sequence.count - 1;
    long returnOpcode = sequence.opcodes[resultIndex];
    if (resolvedSignedLocalReturn(returnOpcode) == false) {
      return -1;
    }

    // Each binary declaration consumes four logical locals. Only the last
    // local in each group names a value the final return can select.
    long offset = resolvedLocalReturnSource(returnOpcode) - parameterCount
      - COMPUTED_PRELUDE_RESULT_OFFSET;
    if (offset < 0) {
      return -1;
    }

    if (offset % COMPUTED_PRELUDE_LOCAL_WIDTH == 0) {} else {
      return -1;
    }

    long target = offset / COMPUTED_PRELUDE_LOCAL_WIDTH;
    if (target < resultIndex) {} else {
      return -1;
    }

    long statement = 0;
    while (statement < resultIndex) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[statement];
      long left = -1;
      if (resolvedLocalLongBinary(opcode)) {
        left = resolvedLocalLongBinarySource(opcode);
      }

      if (resolvedLocalLongPair(opcode)) {
        left = resolvedLocalLongPairSource(opcode);
        if (parameterSource(sequence.operands[statement], parameterCount) == false) {
          return -1;
        }
      }

      if (parameterSource(left, parameterCount) == false) {
        return -1;
      }

      statement += 1;
    }

    return target;
  }

  private long resultStatement(StatementSequence sequence, long kind, long parameterCount) {
    if (resultSlotHelper(kind) == false) {
      if (ordinaryBodyValid(sequence, kind)) {
        return 0;
      }

      return -1;
    }

    if (sequence.count == 0) {
      return -1;
    }

    if (1 < sequence.count) {
      return computedResult(sequence, parameterCount);
    }

    long opcode = sequence.opcodes[0];
    if (opcode == STATEMENT_RETURN_LONG) {
      return 0;
    }

    if (resolvedSignedLocalReturn(opcode)) {
      if (parameterSource(resolvedLocalReturnSource(opcode), parameterCount)) {
        return 0;
      }
    }

    if (parameterSource(sequence.secondaryOperands[0], parameterCount)) {
      if (returnLocalBinaryStatement(opcode)) {
        return 0;
      }

      if (returnLocalPairStatement(opcode)) {
        if (parameterSource(sequence.operands[0], parameterCount)) {
          return 0;
        }
      }
    }

    return -1;
  }

  /// Save the resolved helper before the entry reuses its statement table.
  public CheckedHelper checkHelperBody(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    long count,
    long nameToken,
    long kind,
    HelperParameters parameters
  ) {
    prependParameters(parameters, starts, count);
    StatementSequence sequence = parseStatementSequence(
      source,
      tokenStarts,
      tokenLengths,
      starts,
      count
    );
    if (sequence.valid == false) {
      return new CheckedHelper(emptyHelperBody(), false);
    }

    long result = resultStatement(sequence, kind, parameters.count);
    if (result < 0) {
      return new CheckedHelper(emptyHelperBody(), false);
    }

    HelperBody body = new HelperBody(
      new SourceRange(tokenStarts[nameToken], tokenLengths[nameToken]),
      sequence.opcodes,
      sequence.operands,
      sequence.secondaryOperands,
      kind,
      parameters.count,
      parameters.types,
      sequence.count,
      result,
      emptyHelperCallOffsets(),
      emptyHelperCallOffsets(),
      emptyHelperCallIdentities(),
      emptyHelperCallIdentities(),
      0
    );
    return new CheckedHelper(body, true);
  }

  private boolean resultSlotSourceDeclared(
    StatementSequence sequence,
    long statement,
    long source
  ) {
    long prior = 0;
    long logicalBase = 0;
    while (prior < statement) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[prior];
      if (signedResultSlotCall(opcode)) {
        logicalBase += statementLocalCount(opcode);
        if (source == logicalBase - 1) {
          return true;
        }
      } else {
        logicalBase += LOGICAL_ASSERTION_LOCALS;
      }

      prior += 1;
    }

    return false;
  }

  private boolean resultSlotEntryValid(StatementSequence sequence) {
    long statement = 0;
    long callCount = 0;
    while (statement < sequence.count) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[statement];
      if (signedResultSlotCall(opcode)) {
        boolean firstNamed = oneArgumentCallNamed(opcode);
        if (twoArgumentCallFirstNamed(opcode)) {
          firstNamed = true;
        }

        if (firstNamed) {
          if (
            resultSlotSourceDeclared(sequence, statement, sequence.operands[statement]) == false
          ) {
            return false;
          }
        }

        if (twoArgumentCallSecondNamed(opcode)) {
          if (
            resultSlotSourceDeclared(sequence, statement, sequence.secondaryOperands[statement])
              == false
          ) {
            return false;
          }
        }

        if (wideLocalCallStatement(opcode)) {
          long argument = 0;
          long arity = wideLocalCallArity(opcode);
          while (argument < arity) limit MAX_WIDE_LOCAL_CALL_ARGUMENTS {
            long callSource = wideLocalCallSource(
              opcode,
              sequence.operands[statement],
              sequence.secondaryOperands[statement],
              argument
            );
            if (resultSlotSourceDeclared(sequence, statement, callSource) == false) {
              return false;
            }

            argument += 1;
          }
        }

        callCount += 1;
      } else {
        if (resolvedLocalLongAssertion(opcode)) {
          long source = opcode - STATEMENT_ASSERT_LOCAL_LONG_BASE;
          if (resultSlotSourceDeclared(sequence, statement, source) == false) {
            return false;
          }
        } else {
          if (resolvedLocalPairAssertionSigned(opcode) == false) {
            return false;
          }

          long left = resolvedLocalPairAssertionSource(opcode);
          long right = sequence.operands[statement];
          if (resultSlotSourceDeclared(sequence, statement, left) == false) {
            return false;
          }

          if (resultSlotSourceDeclared(sequence, statement, right) == false) {
            return false;
          }
        }
      }

      statement += 1;
    }

    return 0 < callCount;
  }

  private boolean entryCallsMatchHelper(StatementSequence sequence, long helperKind) {
    long statement = 0;
    while (statement < sequence.count) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[statement];
      boolean call = scalarResultCallStatement(opcode);
      if (assignmentCallStatement(opcode)) {
        call = true;
      }

      if (call) {
        if (resolvedResultCallValid(opcode, helperKind) == false) {
          return false;
        }
      }

      statement += 1;
    }

    return true;
  }

  /// Builds one program after both the helper and the entry have passed checks.
  public MinimalProgramResult helperProgram(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    ClassLayout layout,
    HelperBody helper,
    long proofToken,
    HelperEntry entry
  ) {
    if (entry.count < 0) {
      return new MinimalProgramResult.Error(0);
    }

    StatementSequence statements = parseStatementSequence(
      source,
      tokenStarts,
      tokenLengths,
      starts,
      entry.count
    );
    if (statements.valid == false) {
      return new MinimalProgramResult.Error(0);
    }

    if (HELPER_REVERSIBLE < helper.kind) {
      if (entryCallsMatchHelper(statements, helper.kind) == false) {
        return new MinimalProgramResult.Error(0);
      }
    }

    if (resultSlotHelper(helper.kind)) {
      if (resultSlotEntryValid(statements) == false) {
        return new MinimalProgramResult.Error(0);
      }
    }

    SourceRange global = new SourceRange(0, 0);
    if (layout.globalCount == 1) {
      global = new SourceRange(
        tokenStarts[layout.globalNameToken],
        tokenLengths[layout.globalNameToken]
      );
    }

    long proofCount = 0;
    SourceRange proof = new SourceRange(0, 0);
    if (-1 < proofToken) {
      proofCount = 1;
      proof = new SourceRange(tokenStarts[proofToken], tokenLengths[proofToken]);
    }

    MinimalProgram program = new MinimalProgram(
      new SourceRange(tokenStarts[2], tokenLengths[2]),
      global,
      layout.globalCount,
      layout.initialValue,
      statements.count,
      statements.opcodes,
      statements.operands,
      statements.secondaryOperands,
      emptyHelperCallIdentities(),
      emptyHelperCallIdentities(),
      0,
      1,
      new HelperList.More(helper, new HelperList.Empty()),
      proof,
      proofCount,
      entry.calls,
      entry.beforeReverse,
      entry.library
    );
    return new MinimalProgramResult.Value(program);
  }
}
