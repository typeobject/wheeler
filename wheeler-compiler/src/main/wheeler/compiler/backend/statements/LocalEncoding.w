//! Encodes scalar local statements and the final global update forms.

module wheeler.compiler.local_statement_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.named_long_operations;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_boolean_literal_comparisons;
import wheeler.compiler.resolved_local_copy_kinds;
import wheeler.compiler.resolved_local_equality_kinds;
import wheeler.compiler.resolved_local_inequality_kinds;
import wheeler.compiler.resolved_local_less_than_kinds;
import wheeler.compiler.resolved_local_literal_comparison_sources;
import wheeler.compiler.resolved_local_literal_comparisons;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;

classical class LocalStatementEncoding {
  private long localGlobalUpdateOpcode(long opcode) {
    if (opcode == STATEMENT_UPDATE_ADD_LOCAL_NAMED) {
      return OPCODE_LOCAL_ADD;
    }

    if (opcode == STATEMENT_UPDATE_SUB_LOCAL_NAMED) {
      return OPCODE_LOCAL_SUB;
    }

    if (opcode == STATEMENT_UPDATE_XOR_LOCAL_NAMED) {
      return OPCODE_LOCAL_XOR;
    }

    if (opcode == STATEMENT_ASSIGN) {
      return OPCODE_LOCAL_STORE_GLOBAL;
    }

    return opcode;
  }

  // Each declaration copies the expression result to a separate local. Later
  // assignments can change that local without changing the expression slots.
  private long writeDeclaration(
    borrow mut bytes output,
    long cursor,
    long base,
    long source,
    long rightOpcode,
    long right,
    long operation,
    boolean negated
  ) {
    cursor = writeScalarPair(
      output,
      cursor,
      base,
      OPCODE_LOCAL_MOVE,
      source,
      rightOpcode,
      right,
      operation
    );
    long result = base + 2;
    if (negated) {
      cursor = writeNegation(output, cursor, result);
      result += 2;
    }

    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, result + 1, result);
  }

  private long writeComparison(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long base
  ) {
    if (resolvedLocalLiteralComparison(opcode)) {
      boolean negated = resolvedLocalLiteralInequality(opcode);
      long operation = OPCODE_LOCAL_LT;
      if (resolvedLocalLiteralEquality(opcode)) {
        operation = OPCODE_LOCAL_EQ;
      }

      if (negated) {
        operation = OPCODE_LOCAL_EQ;
      }

      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedLocalLiteralComparisonSource(opcode),
        OPCODE_LOCAL_CONST,
        operand,
        operation,
        negated
      );
    }

    if (resolvedBooleanLiteralComparison(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedBooleanLiteralComparisonSource(opcode),
        OPCODE_LOCAL_CONST,
        operand,
        OPCODE_LOCAL_EQ,
        resolvedBooleanLiteralInequality(opcode)
      );
    }

    if (resolvedLocalEquality(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedLocalEqualitySource(opcode),
        OPCODE_LOCAL_MOVE,
        operand,
        OPCODE_LOCAL_EQ,
        false
      );
    }

    if (resolvedLocalInequality(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedLocalInequalitySource(opcode),
        OPCODE_LOCAL_MOVE,
        operand,
        OPCODE_LOCAL_EQ,
        true
      );
    }

    if (resolvedLocalLongLessThan(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        opcode - STATEMENT_LOCAL_LONG_LT_BASE,
        OPCODE_LOCAL_MOVE,
        operand,
        OPCODE_LOCAL_LT,
        false
      );
    }

    return -1;
  }

  private long writeCopy(
    borrow mut bytes output,
    long cursor,
    long base,
    long load,
    long source,
    boolean negated
  ) {
    cursor = writeBinary(output, cursor, load, base, source);
    if (negated) {
      cursor = writeNegation(output, cursor, base);
      base += 2;
    }

    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, base);
  }

  private long writeLocalValue(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long base
  ) {
    if (resolvedLocalBooleanCopy(opcode)) {
      return writeCopy(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        opcode - STATEMENT_LOCAL_BOOLEAN_COPY_BASE,
        false
      );
    }

    if (resolvedLocalBooleanNot(opcode)) {
      return writeCopy(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        opcode - STATEMENT_LOCAL_BOOLEAN_NOT_BASE,
        true
      );
    }

    if (resolvedLocalLongCopy(opcode)) {
      return writeCopy(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        opcode - STATEMENT_LOCAL_LONG_COPY_BASE,
        false
      );
    }

    if (resolvedLocalLongPair(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedLocalLongPairSource(opcode),
        OPCODE_LOCAL_MOVE,
        operand,
        resultPreludeOperation(opcode),
        false
      );
    }

    if (resolvedLocalLongBinary(opcode)) {
      return writeDeclaration(
        output,
        cursor,
        base,
        resolvedLocalLongBinarySource(opcode),
        OPCODE_LOCAL_CONST,
        operand,
        resultPreludeOperation(opcode),
        false
      );
    }

    if (opcode == STATEMENT_LOCAL_LONG) {
      return writeCopy(output, cursor, base, OPCODE_LOCAL_CONST, operand, false);
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN) {
      return writeCopy(output, cursor, base, OPCODE_LOCAL_CONST, operand, false);
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_NOT) {
      return writeCopy(output, cursor, base, OPCODE_LOCAL_CONST, operand, true);
    }

    return -1;
  }

  /// Writes a scalar declaration, assertion or global update.
  public long writeRemainingStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long localBase
  ) {
    long comparison = writeComparison(output, cursor, opcode, operand, localBase);
    if (-1 < comparison) {
      return comparison;
    }

    long declaration = writeLocalValue(output, cursor, opcode, operand, localBase);
    if (-1 < declaration) {
      return declaration;
    }

    if (resolvedLocalLongAssertion(opcode)) {
      return writeScalarAssertion(
        output,
        cursor,
        localBase,
        OPCODE_LOCAL_MOVE,
        opcode - STATEMENT_ASSERT_LOCAL_LONG_BASE,
        OPCODE_LOCAL_CONST,
        operand,
        OPCODE_LOCAL_EQ
      );
    }

    if (opcode == STATEMENT_ASSIGN_LOCAL_NAMED) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase, operand);
      return writeScalarStore(
        output,
        cursor,
        /* global= */ 0,
        localBase,
        OPCODE_LOCAL_STORE_GLOBAL
      );
    }

    cursor = writeBinary(
      output,
      cursor,
      scalarLoad(namedGlobalUpdate(opcode)),
      localBase,
      operand
    );
    if (opcode == STATEMENT_ASSERT_BOOLEAN) {
      return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, localBase);
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN_NOT) {
      cursor = writeNegation(output, cursor, localBase);
      return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, localBase + 2);
    }

    return writeScalarStore(
      output,
      cursor,
      /* global= */ 0,
      localBase,
      localGlobalUpdateOpcode(opcode)
    );
  }
}
