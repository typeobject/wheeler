//! Encodes guards, loops, storage operations and assertions.

module wheeler.compiler.structured_statement_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.conditionals;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.literal_comparison_operations;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.loop_codegen;
import wheeler.compiler.mutation_codegen;
import wheeler.compiler.opcodes;
import wheeler.compiler.owned_storage_codegen;
import wheeler.compiler.owned_utf8_copy_codegen;
import wheeler.compiler.owned_utf8_copy_loops;
import wheeler.compiler.resolved_boolean_literal_assertions;
import wheeler.compiler.resolved_literal_comparison_kinds;
import wheeler.compiler.resolved_local_conditional_kinds;
import wheeler.compiler.resolved_local_conditional_operands;
import wheeler.compiler.resolved_local_conditional_sources;
import wheeler.compiler.resolved_local_loop_kinds;
import wheeler.compiler.resolved_local_pair_assertions;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.signed_ordering_encoding;
import wheeler.compiler.signed_ordering_kinds;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;

classical class StructuredStatementEncoding {
  private long writeAssertion(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondary,
    long base
  ) {
    if (opcode == STATEMENT_ASSERT_LITERAL_EQ) {
      return writeScalarAssertion(
        output,
        cursor,
        base,
        OPCODE_LOCAL_CONST,
        operand,
        OPCODE_LOCAL_CONST,
        secondary,
        OPCODE_LOCAL_EQ
      );
    }

    if (opcode == STATEMENT_ASSERT_GLOBAL_CONSTANT) {
      return writeScalarAssertion(
        output,
        cursor,
        base,
        OPCODE_LOCAL_LOAD_GLOBAL,
        0,
        OPCODE_LOCAL_CONST,
        operand,
        OPCODE_LOCAL_EQ
      );
    }

    if (resolvedBooleanLiteralAssertion(opcode)) {
      return writeScalarAssertion(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        resolvedBooleanLiteralAssertionSource(opcode),
        OPCODE_LOCAL_CONST,
        operand,
        OPCODE_LOCAL_EQ
      );
    }

    if (resolvedLocalPairAssertion(opcode)) {
      return writeScalarAssertion(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        resolvedLocalPairAssertionSource(opcode),
        OPCODE_LOCAL_MOVE,
        operand,
        OPCODE_LOCAL_EQ
      );
    }

    if (signedOrderingStatement(opcode)) {
      return writeSignedOrderingAssertion(output, cursor, opcode, operand, secondary, base);
    }

    if (opcode == STATEMENT_ASSERT_EQ) {
      return writeBinary(output, cursor, OPCODE_EXPECT_EQ, 0, operand);
    }

    if (opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, operand);
      return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, base);
    }

    return -1;
  }

  private long comparisonOpcode(boolean less) {
    if (less) {
      return OPCODE_LOCAL_LT;
    }

    return OPCODE_LOCAL_EQ;
  }

  private long updateOpcode(boolean assignment, boolean subtract, boolean xor) {
    if (assignment) {
      return OPCODE_LOCAL_STORE_GLOBAL;
    }

    if (subtract) {
      return OPCODE_LOCAL_SUB;
    }

    if (xor) {
      return OPCODE_LOCAL_XOR;
    }

    return OPCODE_LOCAL_ADD;
  }

  private long writeLocalAssignment(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long destination,
    long literal,
    long base,
    long target
  ) {
    // Preserve source order for both local < literal and literal < local.
    long source = resolvedLocalLiteralAssignmentSource(opcode);
    long comparison = comparisonOpcode(resolvedLocalLiteralAssignmentLessThan(opcode));
    if (resolvedLocalLiteralAssignmentReversed(opcode)) {
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_CONST,
        literal,
        OPCODE_LOCAL_MOVE,
        source,
        comparison
      );
    } else {
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        source,
        OPCODE_LOCAL_CONST,
        literal,
        comparison
      );
    }

    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, base + 2, target);
    cursor = writeBinary(
      output,
      cursor,
      OPCODE_LOCAL_CONST,
      base + 3,
      resolvedLocalLiteralAssignmentValue(opcode)
    );
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, destination, base + 3);
    return writeUnary(output, cursor, OPCODE_JUMP, target);
  }

  private long writeGuardedStore(
    borrow mut bytes output,
    long cursor,
    long guard,
    long target,
    long load,
    long value,
    long operation
  ) {
    // The first free temporary follows the final predicate. Negated and
    // comparison guards leave the same layout from that point onward.
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, guard, target);
    cursor = writeBinary(output, cursor, load, guard + 1, value);
    cursor = writeScalarStore(output, cursor, /* global= */ 0, guard + 1, operation);
    return writeUnary(output, cursor, OPCODE_JUMP, target);
  }

  private long writeConditional(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondary,
    long base,
    long instructionBase
  ) {
    if (resolvedLocalLiteralAssignmentConditional(opcode)) {
      return writeLocalAssignment(
        output,
        cursor,
        opcode,
        operand,
        secondary,
        base,
        instructionBase + statementInstructionCount(opcode)
      );
    }

    if (resolvedLiteralComparisonConditional(opcode)) {
      long operation = updateOpcode(
        literalComparisonConditionalAssignment(opcode),
        literalComparisonConditionalSubtract(opcode),
        literalComparisonConditionalXor(opcode)
      );
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        resolvedLiteralComparisonConditionalSource(opcode),
        OPCODE_LOCAL_CONST,
        secondary,
        comparisonOpcode(literalComparisonConditionalLessThan(opcode))
      );
      return writeGuardedStore(
        output,
        cursor,
        base + 2,
        instructionBase + statementInstructionCount(opcode),
        OPCODE_LOCAL_CONST,
        operand,
        operation
      );
    }

    if (resolvedLocalConditional(opcode)) {
      long update = updateOpcode(
        resolvedLocalConditionalAssignment(opcode),
        resolvedLocalConditionalSubtract(opcode),
        resolvedLocalConditionalXor(opcode)
      );
      cursor = writeBinary(
        output,
        cursor,
        OPCODE_LOCAL_MOVE,
        base,
        resolvedLocalConditionalSource(opcode)
      );
      if (resolvedLocalConditionalNegated(opcode)) {
        cursor = writeNegation(output, cursor, base);
        base += 2;
      }

      return writeGuardedStore(
        output,
        cursor,
        base,
        instructionBase + statementInstructionCount(opcode),
        scalarLoad(resolvedLocalConditionalValue(opcode)),
        operand,
        update
      );
    }

    return -1;
  }

  /// Returns minus one when a scalar statement writer owns the opcode.
  public long writeStructuredStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long instructionBase
  ) {
    if (ownedUtf8CopyLoop(opcode)) {
      return writeOwnedUtf8CopyLoop(
        output,
        cursor,
        opcode,
        operand,
        secondaryOperand,
        localBase,
        instructionBase
      );
    }

    if (resolvedLocalWhile(opcode)) {
      return writeLocalWhile(
        output,
        cursor,
        opcode,
        operand,
        secondaryOperand,
        localBase,
        instructionBase
      );
    }

    long storage = writeOwnedStorageStatement(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase
    );
    if (-1 < storage) {
      return storage;
    }

    long mutation = writeMutationStatement(output, cursor, opcode, operand, localBase);
    if (-1 < mutation) {
      return mutation;
    }

    long assertion = writeAssertion(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase
    );
    if (-1 < assertion) {
      return assertion;
    }

    return writeConditional(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase,
      instructionBase
    );
  }
}
