//! Writes the temporary types measured for each scalar statement.

module wheeler.compiler.statement_local_types;

import wheeler.compiler.borrowed_intrinsic_codegen;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_comparison_forms;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.local_type_encoding;
import wheeler.compiler.named_comparison_kinds;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.owned_utf8_copy_loops;
import wheeler.compiler.resolved_boolean_literal_assertions;
import wheeler.compiler.resolved_boolean_literal_comparisons;
import wheeler.compiler.resolved_early_result_kinds;
import wheeler.compiler.resolved_literal_comparison_kinds;
import wheeler.compiler.resolved_local_assignments;
import wheeler.compiler.resolved_local_conditional_kinds;
import wheeler.compiler.resolved_local_copy_kinds;
import wheeler.compiler.resolved_local_equality_kinds;
import wheeler.compiler.resolved_local_inequality_kinds;
import wheeler.compiler.resolved_local_less_than_kinds;
import wheeler.compiler.resolved_local_literal_comparisons;
import wheeler.compiler.resolved_local_loop_kinds;
import wheeler.compiler.resolved_local_pair_assertions;
import wheeler.compiler.resolved_local_result_kinds;
import wheeler.compiler.resolved_local_returns;
import wheeler.compiler.resolved_return_call_kinds;
import wheeler.compiler.signed_ordering_kinds;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.type_codes;

classical class StatementLocalTypes {
  private const long MAX_STATEMENT_LOCALS = 16;

  private long repeatType(borrow mut bytes output, long cursor, long type, long count) {
    long local = 0;
    while (local < count) limit MAX_STATEMENT_LOCALS {
      cursor = writeLocalType(output, cursor, type);
      local += 1;
    }

    return cursor;
  }

  private long writeStorageTypes(borrow mut bytes output, long cursor, long opcode) {
    if (opcode == STATEMENT_LOCAL_BYTES_ALLOCATE_NAMED) {
      cursor = writeLocalType(output, cursor, TYPE_REGION_BORROW);
      cursor = writeSignedLocalType(output, cursor);
      return writeLocalType(output, cursor, TYPE_BYTES);
    }

    if (opcode == STATEMENT_DROP_OWNED_NAMED) {
      return writeLocalType(output, cursor, TYPE_BYTES);
    }

    if (opcode == STATEMENT_DROP_MOVED_OWNED) {
      return cursor;
    }

    if (opcode == STATEMENT_RETURN_FREEZE_UTF8_NAMED) {
      cursor = writeLocalType(output, cursor, TYPE_BYTES);
      return writeLocalType(output, cursor, TYPE_UTF8);
    }

    if (opcode == STATEMENT_RETURN_FREEZE_MOVED_UTF8) {
      return writeLocalType(output, cursor, TYPE_UTF8);
    }

    if (ownedUtf8CopyLoop(opcode)) {
      // The prelude moves the owner once. The loop guard precedes the
      // destination index and the borrowed source of the scalar read.
      cursor = writeLocalType(output, cursor, TYPE_BYTES);
      cursor = repeatType(output, cursor, TYPE_SIGNED, 4);
      cursor = writeBooleanLocalType(output, cursor);
      cursor = writeSignedLocalType(output, cursor);
      cursor = writeLocalType(output, cursor, TYPE_UTF8_BORROW);
      return repeatType(output, cursor, TYPE_SIGNED, 3);
    }

    return writeBorrowedIntrinsicTypes(output, cursor, opcode, 0, TYPE_SIGNED, TYPE_SIGNED);
  }

  // A comparison starts with two operands. All following slots hold Boolean
  // values, including the XOR mask and the final copy in a declaration.
  private long comparisonType(long opcode) {
    if (returnComparisonStatement(opcode)) {
      if (returnComparisonSigned(opcode)) {
        return TYPE_SIGNED;
      }

      return TYPE_BOOLEAN;
    }

    if (opcode == STATEMENT_ASSERT_LITERAL_EQ) {
      return TYPE_SIGNED;
    }

    if (opcode == STATEMENT_ASSERT_GLOBAL_CONSTANT) {
      return TYPE_SIGNED;
    }

    if (signedOrderingStatement(opcode)) {
      return TYPE_SIGNED;
    }

    if (resolvedLocalLongAssertion(opcode)) {
      return TYPE_SIGNED;
    }

    if (resolvedLocalPairAssertion(opcode)) {
      if (resolvedLocalPairAssertionSigned(opcode)) {
        return TYPE_SIGNED;
      }

      return TYPE_BOOLEAN;
    }

    if (resolvedLocalLiteralAssignmentConditional(opcode)) {
      if (resolvedLocalLiteralAssignmentBoolean(opcode)) {
        return TYPE_BOOLEAN;
      }

      return TYPE_SIGNED;
    }

    if (resolvedLocalEquality(opcode)) {
      if (resolvedLocalEqualitySigned(opcode)) {
        return TYPE_SIGNED;
      }

      return TYPE_BOOLEAN;
    }

    if (resolvedLocalInequality(opcode)) {
      if (resolvedLocalInequalitySigned(opcode)) {
        return TYPE_SIGNED;
      }

      return TYPE_BOOLEAN;
    }

    if (resolvedLocalLongLessThan(opcode)) {
      return TYPE_SIGNED;
    }

    if (resolvedLocalLiteralComparison(opcode)) {
      return TYPE_SIGNED;
    }

    return -1;
  }

  private long writePredicate(borrow mut bytes output, long cursor) {
    cursor = repeatType(output, cursor, TYPE_SIGNED, 2);
    return writeBooleanLocalType(output, cursor);
  }

  private long writeGuardTypes(borrow mut bytes output, long cursor, long opcode, long count) {
    if (resolvedEarlyHelperForwardingReturn(opcode)) {
      cursor = writePredicate(output, cursor);
      return writePredicate(output, cursor);
    }

    if (resolvedEarlyComputedReturn(opcode)) {
      cursor = writePredicate(output, cursor);
      return repeatType(output, cursor, TYPE_SIGNED, 3);
    }

    boolean early = resolvedEarlyHelperReturn(opcode);
    if (resolvedEarlyComparisonReturn(opcode)) {
      early = true;
    }

    if (early) {
      cursor = writePredicate(output, cursor);
      if (resolvedEarlySignedReturn(opcode)) {
        return writeSignedLocalType(output, cursor);
      }

      return writeBooleanLocalType(output, cursor);
    }

    if (resolvedLocalWhile(opcode)) {
      cursor = repeatType(output, cursor, TYPE_SIGNED, 4);
      cursor = writeBooleanLocalType(output, cursor);
      return writeSignedLocalType(output, cursor);
    }

    if (resolvedLiteralComparisonConditional(opcode)) {
      cursor = writePredicate(output, cursor);
      return repeatType(output, cursor, TYPE_SIGNED, count - 3);
    }

    if (resolvedLocalConditional(opcode)) {
      long predicate = 1;
      if (resolvedLocalConditionalNegated(opcode)) {
        predicate = 3;
      }

      cursor = repeatType(output, cursor, TYPE_BOOLEAN, predicate);
      return repeatType(output, cursor, TYPE_SIGNED, count - predicate);
    }

    return -1;
  }

  private boolean booleanLocals(long opcode) {
    if (resolvedLocalAssignment(opcode)) {
      return resolvedLocalAssignmentBoolean(opcode);
    }

    if (resolvedLocalReturn(opcode)) {
      return resolvedSignedLocalReturn(opcode) == false;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_CALL_NAMED) {
      return true;
    }

    if (oneArgumentBooleanCall(opcode)) {
      return true;
    }

    if (twoArgumentBooleanCall(opcode)) {
      return true;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN) {
      return true;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      return true;
    }

    if (resolvedBooleanLiteralAssertion(opcode)) {
      return true;
    }

    if (resolvedBooleanLiteralComparison(opcode)) {
      return true;
    }

    if (resolvedLocalBooleanCopy(opcode)) {
      return true;
    }

    if (resolvedLocalBooleanNot(opcode)) {
      return true;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN) {
      return true;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_NOT) {
      return true;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN) {
      return true;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN_NOT) {
      return true;
    }

    return opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN;
  }

  /// Uses the measured frame width for each repeated run of scalar types.
  public long writeStatementLocalTypes(borrow mut bytes output, long cursor, long opcode) {
    long storage = writeStorageTypes(output, cursor, opcode);
    if (-1 < storage) {
      return storage;
    }

    long count = statementLocalCount(opcode);
    long guard = writeGuardTypes(output, cursor, opcode, count);
    if (-1 < guard) {
      return guard;
    }

    long sourceType = comparisonType(opcode);
    if (-1 < sourceType) {
      cursor = repeatType(output, cursor, sourceType, 2);
      return repeatType(output, cursor, TYPE_BOOLEAN, count - 2);
    }

    // Untyped forwarding has one Boolean result. A declaration from a
    // signed-argument predicate also copies that result to the declared local.
    if (-1 < returnHelperCallArity(opcode)) {
      cursor = repeatType(output, cursor, TYPE_SIGNED, count - 1);
      return writeBooleanLocalType(output, cursor);
    }

    boolean predicate = oneArgumentBooleanSignedCall(opcode);
    if (twoArgumentBooleanSignedCall(opcode)) {
      predicate = true;
    }

    if (predicate) {
      cursor = repeatType(output, cursor, TYPE_SIGNED, count - 2);
      return repeatType(output, cursor, TYPE_BOOLEAN, 2);
    }

    if (booleanLocals(opcode)) {
      return repeatType(output, cursor, TYPE_BOOLEAN, count);
    }

    return repeatType(output, cursor, TYPE_SIGNED, count);
  }
}
