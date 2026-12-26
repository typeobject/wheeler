//! Encodes ordinary returns and the two arms of a guarded return.

module wheeler.compiler.return_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.early_comparison_forms;
import wheeler.compiler.early_return_sources;
import wheeler.compiler.helper_abi;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.named_comparison_kinds;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.named_return_comparison_operands;
import wheeler.compiler.named_signed_return_kinds;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_early_comparison_kinds;
import wheeler.compiler.resolved_early_result_kinds;
import wheeler.compiler.resolved_local_returns;
import wheeler.compiler.return_call_codegen;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;

classical class ReturnCodegen {
  private long writeGuardCall(
    borrow mut bytes output,
    long cursor,
    long base,
    long source,
    long function
  ) {
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, source);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, base);
    return writeQuaternary(
      output,
      cursor,
      OPCODE_CALL_VALUE,
      function,
      base + 1,
      1,
      base + 2
    );
  }

  private long writeHelperGuard(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long value,
    long base,
    long target,
    long function
  ) {
    // A forwarding statement packs the guard and result function IDs into
    // one call row. A literal result leaves the guard ID alone.
    assert(-1 < function);
    boolean forwarded = resolvedEarlyHelperForwardingReturn(opcode);
    long guard = function;
    if (forwarded) {
      guard = function / MAX_SCALAR_HELPERS;
    }

    cursor = writeGuardCall(output, cursor, base, earlyHelperReturnSource(opcode), guard);
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, base + 2, target);

    long result = base + 3;
    if (forwarded) {
      cursor = writeGuardCall(output, cursor, result, value, function % MAX_SCALAR_HELPERS);
      result += 2;
    } else {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, result, value);
    }

    cursor = writeUnary(output, cursor, OPCODE_RETURN_VALUE, result);
    return writeUnary(output, cursor, OPCODE_JUMP, target);
  }

  private long computedOperation(long opcode) {
    if (resolvedEarlyAdditionReturn(opcode)) {
      return OPCODE_LOCAL_ADD;
    }

    if (resolvedEarlyRemainderReturn(opcode)) {
      return OPCODE_LOCAL_MOD;
    }

    if (resolvedEarlyDivisionReturn(opcode)) {
      return OPCODE_LOCAL_DIV;
    }

    return OPCODE_LOCAL_SUB;
  }

  private long writeComparisonGuard(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long value,
    long base,
    long target
  ) {
    long source = earlyComparisonReturnSource(opcode);
    long comparison = OPCODE_LOCAL_EQ;
    if (resolvedEarlyLessReturn(opcode)) {
      comparison = OPCODE_LOCAL_LT;
    }

    cursor = writeScalarPair(
      output,
      cursor,
      base,
      OPCODE_LOCAL_MOVE,
      source,
      OPCODE_LOCAL_CONST,
      operand,
      comparison
    );
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, base + 2, target);

    // A computed return evaluates the source again inside the guarded arm.
    // The guard temporaries stay in the frame and keep their original types.
    long result = base + 3;
    if (resolvedEarlyComputedReturn(opcode)) {
      cursor = writeScalarPair(
        output,
        cursor,
        result,
        OPCODE_LOCAL_MOVE,
        source,
        scalarLoad(resolvedEarlyAdditionReturn(opcode)),
        value,
        computedOperation(opcode)
      );
      result += 2;
    } else {
      cursor = writeBinary(
        output,
        cursor,
        scalarLoad(resolvedEarlyLocalReturn(opcode)),
        result,
        value
      );
    }

    cursor = writeUnary(output, cursor, OPCODE_RETURN_VALUE, result);
    return writeUnary(output, cursor, OPCODE_JUMP, target);
  }

  private long writeExpressionReturn(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondary,
    long base
  ) {
    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, operand);
      cursor = writeNegation(output, cursor, base);
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, base + 2);
    }

    if (returnComparisonStatement(opcode)) {
      long comparison = OPCODE_LOCAL_EQ;
      if (returnSignedLessThanStatement(opcode)) {
        comparison = OPCODE_LOCAL_LT;
      }

      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        operand,
        scalarLoad(returnComparisonLocalRight(opcode)),
        secondary,
        comparison
      );
      long result = base + 2;
      if (returnInequalityStatement(opcode)) {
        cursor = writeNegation(output, cursor, result);
        result += 2;
      }

      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, result);
    }

    // Arithmetic statements keep the right operand in the first column.
    // Comparisons above use source order instead.
    boolean pair = returnLocalPairStatement(opcode);
    boolean arithmetic = pair;
    if (returnLocalBinaryStatement(opcode)) {
      arithmetic = true;
    }

    if (arithmetic) {
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        secondary,
        scalarLoad(pair),
        operand,
        resultBinaryOperation(opcode)
      );
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, base + 2);
    }

    if (resolvedLocalReturn(opcode)) {
      cursor = writeBinary(
        output,
        cursor,
        OPCODE_LOCAL_MOVE,
        base,
        resolvedLocalReturnSource(opcode)
      );
    } else {
      if (opcode != STATEMENT_RETURN_LONG) {
        if (opcode != STATEMENT_RETURN_BOOLEAN) {
          return -1;
        }
      }

      cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, base, operand);
    }

    return writeUnary(output, cursor, OPCODE_RETURN_VALUE, base);
  }

  /// Writes a typed helper return or reports another statement with minus one.
  public long writeReturnStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long instructionBase,
    long callFunction,
    long firstSourceType,
    long secondSourceType,
    long thirdSourceType,
    long fourthSourceType,
    long fifthSourceType,
    long sixthSourceType,
    long seventhSourceType
  ) {
    long call = writeReturnCall(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase,
      callFunction,
      firstSourceType,
      secondSourceType,
      thirdSourceType,
      fourthSourceType,
      fifthSourceType,
      sixthSourceType,
      seventhSourceType
    );
    if (-1 < call) {
      return call;
    }

    // Both jumps in a guarded return target the next statement. Use the
    // same instruction count that advances the enclosing sequence.
    boolean helperGuard = resolvedEarlyHelperForwardingReturn(opcode);
    if (resolvedEarlyHelperReturn(opcode)) {
      helperGuard = true;
    }

    if (helperGuard) {
      return writeHelperGuard(
        output,
        cursor,
        opcode,
        secondaryOperand,
        localBase,
        instructionBase + statementInstructionCount(opcode),
        callFunction
      );
    }

    if (resolvedEarlyComparisonReturn(opcode)) {
      return writeComparisonGuard(
        output,
        cursor,
        opcode,
        operand,
        secondaryOperand,
        localBase,
        instructionBase + statementInstructionCount(opcode)
      );
    }

    return writeExpressionReturn(output, cursor, opcode, operand, secondaryOperand, localBase);
  }
}
