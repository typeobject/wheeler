//! Select statement opcodes after binding names to typed frame slots.

module wheeler.compiler.local_statements;

import wheeler.compiler.assertion_resolution;
import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.assignment_call_resolution;
import wheeler.compiler.boolean_tokens;
import wheeler.compiler.borrowed_intrinsic_resolution;
import wheeler.compiler.borrowed_intrinsic_shapes;
import wheeler.compiler.call_forms;
import wheeler.compiler.call_resolution;
import wheeler.compiler.class_constants;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_return_kinds;
import wheeler.compiler.early_statement_resolution;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.early_utf8_call_resolution;
import wheeler.compiler.literal_comparison_operations;
import wheeler.compiler.local_loop_resolution;
import wheeler.compiler.local_resolution;
import wheeler.compiler.loop_forms;
import wheeler.compiler.mutation_resolution;
import wheeler.compiler.named_conditional_bases;
import wheeler.compiler.named_literal_comparison_kinds;
import wheeler.compiler.named_local_assignment_kinds;
import wheeler.compiler.named_local_conditional_kinds;
import wheeler.compiler.named_local_update_kinds;
import wheeler.compiler.named_long_operations;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.owned_storage_operands;
import wheeler.compiler.resolved_local_assignments;
import wheeler.compiler.resolved_local_conditional_kinds;
import wheeler.compiler.resolved_local_equality_kinds;
import wheeler.compiler.resolved_local_inequality_kinds;
import wheeler.compiler.resolved_local_less_than_kinds;
import wheeler.compiler.resolved_local_pair_assertions;
import wheeler.compiler.resolved_local_return_statements;
import wheeler.compiler.resolved_local_updates;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.return_expressions;
import wheeler.compiler.scalar_references;
import wheeler.compiler.scalar_return_call_resolution;
import wheeler.compiler.signed_ordering_kinds;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.void_call_resolution;

classical class LocalStatements {
  // A missing slot must never select the last opcode of the preceding
  // family. Check it before adding the family base.
  private long withSlot(long base, long slot) {
    if (slot < 0) {
      return -1;
    }

    return base + slot;
  }

  private long guardedAssignment(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    boolean flag = localLiteralAssignmentBooleanCondition(source, starts, lengths, head, kind);
    long target = localLiteralAssignmentTargetToken(source, starts, head, kind);
    long condition = localLiteralAssignmentConditionToken(head, kind, target);
    long slot = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      condition,
      flag == false
    );
    if (slot < 0) {
      return -1;
    }

    if (
      resolvePriorDeclaration(source, starts, lengths, prior, count, target, false) < 0
    ) {
      return -1;
    }

    long value = sourceTokenCode(source, starts, lengths, target + 2);
    return resolvedLocalLiteralAssignmentOpcode(
      slot,
      flag,
      localLiteralAssignmentLessThan(kind),
      localLiteralAssignmentReversed(kind),
      value == TOKEN_TRUE
    );
  }

  private boolean signedLiteral(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (loopOperandNamed(source, starts, token)) {
      return classConstantHasType(source, starts, lengths, token, true);
    }

    return true;
  }

  // The comparison and the guarded update each have a separate literal.
  // Check both before encoding the local in the low byte of the opcode.
  private long guardedComparison(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    long right = head + 5;
    if (literalComparisonConditionalLessThan(kind)) {
      right -= 1;
    }

    if (signedLiteral(source, starts, lengths, right) == false) {
      return -1;
    }

    long value = literalComparisonConditionalOperandToken(source, starts, head, kind);
    if (signedLiteral(source, starts, lengths, value) == false) {
      return -1;
    }

    long slot = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 2,
      true
    );
    return withSlot(namedLiteralComparisonConditionalBase(kind), slot);
  }

  // The left operand chooses the comparison type. The right operand
  // chooses between the local and literal columns of that type.
  private long equalityBase(boolean equal, boolean signed, boolean local) {
    if (signed) {
      if (equal) {
        if (local) {
          return STATEMENT_LOCAL_LONG_EQ_BASE;
        }

        return STATEMENT_LOCAL_LONG_EQ_LITERAL_BASE;
      }

      if (local) {
        return STATEMENT_LOCAL_LONG_NE_BASE;
      }

      return STATEMENT_LOCAL_LONG_NE_LITERAL_BASE;
    }

    if (equal) {
      if (local) {
        return STATEMENT_LOCAL_BOOLEAN_EQ_BASE;
      }

      return STATEMENT_LOCAL_BOOLEAN_EQ_LITERAL_BASE;
    }

    if (local) {
      return STATEMENT_LOCAL_BOOLEAN_NE_BASE;
    }

    return STATEMENT_LOCAL_BOOLEAN_NE_LITERAL_BASE;
  }

  private long equality(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    long number = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 3,
      true
    );
    long flag = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 3,
      false
    );
    boolean signed = -1 < number;
    if (signed == (-1 < flag)) {
      return -1;
    }

    ScalarReference right = resolveScalarReference(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 6,
      signed
    );
    if (right.valid == false) {
      return -1;
    }

    long base = equalityBase(kind == STATEMENT_LOCAL_BOOLEAN_EQ_NAMED, signed, right.local);
    if (signed) {
      return base + number;
    }

    return base + flag;
  }

  // Signed arithmetic and ordering put the second name two tokens
  // after the first. A class constant uses the literal form of the op.
  private long signedPair(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    long left = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 3,
      true
    );
    if (left < 0) {
      return -1;
    }

    ScalarReference right = resolveScalarReference(
      source,
      starts,
      lengths,
      prior,
      count,
      head + 5,
      true
    );
    if (right.valid == false) {
      return -1;
    }

    if (kind == STATEMENT_LOCAL_LONG_LT_NAMED) {
      if (right.local) {
        return STATEMENT_LOCAL_LONG_LT_BASE + left;
      }

      return STATEMENT_LOCAL_LONG_LT_LITERAL_BASE + left;
    }

    if (right.local) {
      return namedLongPairBase(kind) + left;
    }

    return namedLongLiteralBase(kind) + left;
  }

  private long literalBase(long kind) {
    if (kind == STATEMENT_LOCAL_LONG_EQ_LITERAL_NAMED) {
      return STATEMENT_LOCAL_LONG_EQ_LITERAL_BASE;
    }

    if (kind == STATEMENT_LOCAL_LONG_NE_LITERAL_NAMED) {
      return STATEMENT_LOCAL_LONG_NE_LITERAL_BASE;
    }

    if (kind == STATEMENT_LOCAL_LONG_LT_LITERAL_NAMED) {
      return STATEMENT_LOCAL_LONG_LT_LITERAL_BASE;
    }

    if (namedLongBinary(kind)) {
      return namedLongLiteralBase(kind);
    }

    return -1;
  }

  private long declaration(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    if (kind == STATEMENT_LOCAL_BOOLEAN_EQ_NAMED) {
      return equality(source, starts, lengths, head, prior, count, kind);
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NE_NAMED) {
      return equality(source, starts, lengths, head, prior, count, kind);
    }

    boolean pair = kind == STATEMENT_LOCAL_LONG_LT_NAMED;
    if (namedLongPair(kind)) {
      pair = true;
    }

    if (pair) {
      return signedPair(source, starts, lengths, head, prior, count, kind);
    }

    long base = literalBase(kind);
    long first = head + 3;
    if (-1 < base) {
      long left = resolvePriorDeclaration(source, starts, lengths, prior, count, first, true);
      return withSlot(base, left);
    }

    // A copy and a negation accept either a local or a class constant.
    // Unrelated statements keep the opcode selected by the syntax pass.
    boolean signed = kind == STATEMENT_LOCAL_LONG_NAMED;
    long literal = STATEMENT_LOCAL_LONG;
    long copy = STATEMENT_LOCAL_LONG_COPY_BASE;
    if (signed == false) {
      if (kind == STATEMENT_LOCAL_BOOLEAN_NOT_NAMED) {
        first += 1;
        copy = STATEMENT_LOCAL_BOOLEAN_NOT_BASE;
        literal = STATEMENT_LOCAL_BOOLEAN_NOT;
      } else {
        if (kind != STATEMENT_LOCAL_BOOLEAN_NAMED) {
          return kind;
        }

        copy = STATEMENT_LOCAL_BOOLEAN_COPY_BASE;
        literal = STATEMENT_LOCAL_BOOLEAN;
      }
    }

    ScalarReference value = resolveScalarReference(
      source,
      starts,
      lengths,
      prior,
      count,
      first,
      signed
    );
    if (value.valid == false) {
      return -1;
    }

    if (value.local) {
      return copy + value.value;
    }

    return literal;
  }

  private long scalarStatement(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    if (kind == STATEMENT_ASSERT_EQ) {
      long right = head + 5;
      if (loopOperandNamed(source, starts, right)) {
        if (classConstantHasType(source, starts, lengths, right, true)) {
          return STATEMENT_ASSERT_GLOBAL_CONSTANT;
        }

        return -1;
      }
    }

    if (kind == STATEMENT_ASSERT_NAMED_LONG) {
      long local = resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        head + 2,
        true
      );
      return withSlot(STATEMENT_ASSERT_LOCAL_LONG_BASE, local);
    }

    ResolvedAssertion assertion = resolveAssertion(
      source,
      starts,
      lengths,
      head,
      prior,
      count,
      kind
    );
    if (assertion.applies) {
      if (assertion.valid) {
        return assertion.opcode;
      }

      return -1;
    }

    if (namedLiteralComparisonConditional(kind)) {
      return guardedComparison(source, starts, lengths, head, prior, count, kind);
    }

    if (namedLocalConditional(kind)) {
      long condition = head + 2;
      if (namedLocalConditionalNegated(kind)) {
        condition += 1;
      }

      long flag = resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        condition,
        false
      );
      return withSlot(namedLocalConditionalBase(kind), flag);
    }

    return declaration(source, starts, lengths, head, prior, count, kind);
  }

  private long resultStatement(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    ResolvedScalarReturnCall call = resolveScalarReturnCall(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (call.applies) {
      return call.opcode;
    }

    ReturnExpressionResolution expression = resolveReturnExpression(
      source,
      starts,
      lengths,
      head,
      prior,
      count,
      kind
    );
    if (expression.applies) {
      if (expression.valid) {
        return expression.opcode;
      }

      return -1;
    }

    if (kind == STATEMENT_RETURN_LOCAL_NAMED) {
      long number = resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        head + 1,
        true
      );
      long flag = resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        head + 1,
        false
      );
      if (-1 < number) {
        if (-1 < flag) {
          return -1;
        }

        return STATEMENT_RETURN_SIGNED_LOCAL_BASE + number;
      }

      if (-1 < flag) {
        return STATEMENT_RETURN_BOOLEAN_LOCAL_BASE + flag;
      }

      return classConstantReturnOpcode(source, starts, lengths, head + 1);
    }

    return scalarStatement(source, starts, lengths, head, prior, count, kind);
  }

  private long callOrStorage(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind
  ) {
    boolean arguments = oneArgumentCallStatement(kind);
    if (wideLocalCallStatement(kind)) {
      arguments = true;
    }

    if (twoArgumentCallStatement(kind)) {
      arguments = true;
    }

    if (arguments) {
      return resolveCallOpcode(source, starts, lengths, head, prior, count, kind);
    }

    ResolvedOwnedStorage storage = resolveOwnedStorageOpcode(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (storage.applies) {
      return storage.opcode;
    }

    ResolvedVoidCall call = resolveVoidCall(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (call.applies) {
      return call.opcode;
    }

    ResolvedBorrowedIntrinsic intrinsic = resolveBorrowedIntrinsic(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (intrinsic.applies) {
      return intrinsic.opcode;
    }

    return resultStatement(source, starts, lengths, head, prior, count, kind);
  }

  /// Classify the source once. Each family either resolves the statement
  /// or passes its original kind to the next family. Slot zero is valid.
  public long sequenceStatementOpcode(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count
  ) {
    long kind = statementOpcode(source, starts, lengths, head);
    if (kind == STATEMENT_IF_EQ_RETURN_UTF8_CALL_NAMED) {
      return resolveEarlyUtf8CallOpcode(source, starts, lengths, head, prior, count);
    }

    if (earlyReturnStatement(kind)) {
      return resolveEarlyStatementOpcode(source, starts, lengths, head, prior, count, kind);
    }

    if (localLiteralAssignmentConditional(kind)) {
      return guardedAssignment(source, starts, lengths, head, prior, count, kind);
    }

    if (kind == STATEMENT_WHILE_LOCAL_LT_UPDATE_NAMED) {
      return resolveLocalWhileOpcode(source, starts, lengths, head, prior, count);
    }

    if (assignmentCallSourceStatement(kind)) {
      return resolveAssignmentCallOpcode(source, starts, lengths, prior, count, head, kind);
    }

    if (localAssignmentSourceStatement(kind)) {
      return resolveAssignmentOpcode(source, starts, lengths, head, prior, count, kind);
    }

    if (localUpdateSourceStatement(kind)) {
      return resolveUpdateOpcode(source, starts, lengths, head, prior, count, kind);
    }

    return callOrStorage(source, starts, lengths, head, prior, count, kind);
  }

  /// Check only operands that name a slot. A negative literal, including
  /// minus one, is a valid value in an immediate operand.
  public boolean sequenceOperandValid(long opcode, long operand) {
    if (opcode < 0) {
      return false;
    }

    if (ownedStorageStatement(opcode)) {
      return -1 < operand;
    }

    if (opcode == STATEMENT_DROP_MOVED_OWNED) {
      return -1 < operand;
    }

    if (-1 < borrowedIntrinsicLocalCount(opcode)) {
      return -1 < operand;
    }

    if (opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN) {
      return -1 < operand;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      return -1 < operand;
    }

    if (oneArgumentCallNamed(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalLongPair(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalEquality(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalInequality(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalLongLessThan(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalPairAssertion(opcode)) {
      return -1 < operand;
    }

    if (signedOrderingStatement(opcode)) {
      return signedOrderingValueValid(signedOrderingLeftKind(opcode), operand);
    }

    if (resolvedLocalConditionalAssignmentValue(opcode)) {
      return -1 < operand;
    }

    if (opcode == STATEMENT_ASSIGN_LOCAL_NAMED) {
      return -1 < operand;
    }

    if (namedGlobalUpdate(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalUpdateNamed(opcode)) {
      return -1 < operand;
    }

    if (resolvedLocalAssignmentNamed(opcode)) {
      return -1 < operand;
    }

    return true;
  }
}
