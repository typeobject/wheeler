//! Bind a statement's primary operand to a slot, a literal or a packed call window.

module wheeler.compiler.operands;

import wheeler.compiler.assertion_resolution;
import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.assignment_call_resolution;
import wheeler.compiler.boolean_tokens;
import wheeler.compiler.borrowed_intrinsic_resolution;
import wheeler.compiler.call_argument_sources;
import wheeler.compiler.call_forms;
import wheeler.compiler.class_constants;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_return_operands;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.early_utf8_call_resolution;
import wheeler.compiler.expression_operands;
import wheeler.compiler.local_resolution;
import wheeler.compiler.loop_forms;
import wheeler.compiler.loop_kinds;
import wheeler.compiler.mutation_resolution;
import wheeler.compiler.named_comparison_kinds;
import wheeler.compiler.named_literal_comparison_kinds;
import wheeler.compiler.named_local_conditional_kinds;
import wheeler.compiler.named_local_conditional_values;
import wheeler.compiler.named_long_operations;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.named_return_comparison_operands;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.operand_resolution_opcode;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.owned_storage_operands;
import wheeler.compiler.owned_utf8_copy_loops;
import wheeler.compiler.owned_utf8_copy_resolution;
import wheeler.compiler.resolved_local_assignments;
import wheeler.compiler.resolved_local_loop_forms;
import wheeler.compiler.resolved_local_loop_kinds;
import wheeler.compiler.resolved_local_loop_operands;
import wheeler.compiler.resolved_local_updates;
import wheeler.compiler.return_expressions;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.three_argument_calls;
import wheeler.compiler.tokens;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.void_call_kinds;
import wheeler.compiler.void_call_resolution;
import wheeler.compiler.void_call_source_kinds;
import wheeler.compiler.wide_local_call_resolution;
import wheeler.compiler.wide_local_calls;
import wheeler.compiler.wide_return_resolution;

classical class Operands {
  private long constantValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    boolean signed
  ) {
    ConstantResolution constant = resolveClassConstant(source, starts, lengths, token, signed);
    if (constant.valid) {
      return constant.value;
    }

    return -1;
  }

  private long booleanValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (sourceTokenCode(source, starts, lengths, token) == TOKEN_TRUE) {
      return 1;
    }

    return 0;
  }

  private long signedValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (loopOperandNamed(source, starts, token)) {
      return constantValue(source, starts, lengths, token, true);
    }

    return parsedSignedNumber(source, starts, lengths, token);
  }

  // The source form distinguishes a name from a literal. Resolution can
  // substitute a constant and can select a signed argument for a Boolean
  // result. Only the resolved argument type tells us which constant to read.
  private long firstArgument(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (packedWideLocalCall(opcode)) {
      return resolveWideLocalFirstSources(
        source,
        starts,
        lengths,
        prior,
        count,
        head,
        opcode
      );
    }

    if (wideLocalCallStatement(opcode)) {
      return resolvePriorScalarDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        threeArgumentFirstToken(head)
      );
    }

    boolean named = oneArgumentCallNamed(kind);
    boolean local = oneArgumentCallNamed(opcode);
    boolean signed = oneArgumentBooleanCall(opcode) == false;
    if (twoArgumentCallStatement(kind)) {
      named = twoArgumentCallFirstNamed(kind);
      local = twoArgumentCallFirstNamed(opcode);
      signed = twoArgumentBooleanCall(opcode) == false;
    }

    long token = head + 5;
    if (local) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, token, signed);
    }

    if (named) {
      return constantValue(source, starts, lengths, token, signed);
    }

    return statementOperand(source, starts, lengths, head);
  }

  // Local copies and returns encode the slot in the opcode. Their
  // operand is zero unless resolution selected a constant instead.
  private long scalarValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (kind == STATEMENT_LOCAL_LONG_NAMED) {
      if (opcode == STATEMENT_LOCAL_LONG) {
        return constantValue(source, starts, lengths, head + 3, true);
      }

      return 0;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NAMED) {
      if (opcode == STATEMENT_LOCAL_BOOLEAN) {
        return constantValue(source, starts, lengths, head + 3, false);
      }

      return 0;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NOT_NAMED) {
      if (opcode == STATEMENT_LOCAL_BOOLEAN_NOT) {
        return constantValue(source, starts, lengths, head + 4, false);
      }

      return 0;
    }

    if (kind == STATEMENT_RETURN_LOCAL_NAMED) {
      if (opcode == STATEMENT_RETURN_LONG) {
        return constantValue(source, starts, lengths, head + 1, true);
      }

      if (opcode == STATEMENT_RETURN_BOOLEAN) {
        return constantValue(source, starts, lengths, head + 1, false);
      }

      return 0;
    }

    if (returnComparisonStatement(opcode)) {
      return resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        head + 1,
        returnComparisonSigned(opcode)
      );
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 2, false);
    }

    if (opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 2, false);
    }

    return statementOperand(source, starts, lengths, head);
  }

  private long storeValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    boolean update = namedGlobalUpdate(opcode);
    if (resolvedLocalUpdateNamed(opcode)) {
      update = true;
    }

    if (update) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 3, true);
    }

    if (resolvedLocalAssignmentNamed(opcode)) {
      return resolvePriorDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        head + 2,
        resolvedLocalAssignmentBoolean(opcode) == false
      );
    }

    if (resolvedLocalAssignmentBoolean(opcode)) {
      return booleanValue(source, starts, lengths, head + 2);
    }

    if (opcode == STATEMENT_ASSIGN_LOCAL_NAMED) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 2, true);
    }

    if (namedLocalConditionalValue(opcode)) {
      long token = statementOperandToken(source, starts, lengths, head);
      return resolvePriorDeclaration(source, starts, lengths, prior, count, token, true);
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
        return assertion.operand;
      }

      return -1;
    }

    return scalarValue(source, starts, lengths, head, prior, count, kind, opcode);
  }

  private long controlValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (namedLiteralComparisonConditional(kind)) {
      long token = literalComparisonConditionalOperandToken(source, starts, head, kind);
      return signedValue(source, starts, lengths, token);
    }

    if (kind == STATEMENT_ASSERT_EQ) {
      return signedValue(source, starts, lengths, head + 5);
    }

    if (ownedUtf8CopyLoop(opcode)) {
      return resolveOwnedUtf8CopyOperand(source, starts, lengths, head, prior, count);
    }

    if (resolvedLocalWhile(opcode)) {
      long right = whileConditionValueToken(source, starts, head);
      long form = resolvedLocalWhileForm(opcode);
      if (localWhileConditionBit(form) == STATEMENT_LOCAL_WHILE_CONDITION_NAMED) {
        return resolvePriorDeclaration(source, starts, lengths, prior, count, right, true);
      }

      return signedValue(source, starts, lengths, right);
    }

    return storeValue(source, starts, lengths, head, prior, count, kind, opcode);
  }

  // An operand can itself be minus one. Use each resolver's validity
  // flag to distinguish failure from a signed immediate.
  private long expressionValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    EarlyReturnOperand early = resolveEarlyReturnOperand(source, starts, lengths, head, opcode);
    if (early.applies) {
      if (early.valid) {
        return early.value;
      }

      return -1;
    }

    MutationOperand mutation = resolveMutationOperand(
      source,
      starts,
      lengths,
      head,
      kind,
      opcode
    );
    if (mutation.applies) {
      if (mutation.valid) {
        return mutation.value;
      }

      return -1;
    }

    ExpressionOperand expression = resolveExpressionOperand(
      source,
      starts,
      lengths,
      head,
      kind,
      opcode,
      prior,
      count
    );
    if (expression.applies) {
      if (expression.valid) {
        return expression.value;
      }

      return -1;
    }

    ReturnExpressionResolution result = resolveReturnExpression(
      source,
      starts,
      lengths,
      head,
      prior,
      count,
      kind
    );
    if (result.applies) {
      if (result.primaryOperand) {
        if (result.valid) {
          return result.rightOperand;
        }

        return -1;
      }
    }

    return controlValue(source, starts, lengths, head, prior, count, kind, opcode);
  }

  private long callValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (assignmentCallStatement(opcode)) {
      return resolveAssignmentCallFirstSources(
        source,
        starts,
        lengths,
        prior,
        count,
        head,
        opcode
      );
    }

    if (earlyUtf8Call(opcode)) {
      return resolveEarlyUtf8CallOperand(source, starts, lengths, head, prior, count);
    }

    if (kind == STATEMENT_RETURN_HELPER_CALL_NAMED) {
      if (wideReturnCall(opcode)) {
        return resolveWideReturnFirstSources(source, starts, lengths, prior, count, head);
      }

      return 0;
    }

    if (scalarResultCallStatement(kind)) {
      return firstArgument(source, starts, lengths, head, prior, count, kind, opcode);
    }

    if (3 < voidCallArity(opcode)) {
      return resolveVoidCallFirstSources(source, starts, lengths, prior, count, head, opcode);
    }

    if (kind == STATEMENT_CALL_VOID_ZERO_NAMED) {
      return 0;
    }

    boolean argument = kind == STATEMENT_CALL_VOID_ONE_NAMED;
    if (kind == STATEMENT_CALL_VOID_TWO_NAMED) {
      argument = true;
    }

    if (kind == STATEMENT_CALL_VOID_THREE_NAMED) {
      argument = true;
    }

    if (argument) {
      return resolvePriorScalarDeclaration(source, starts, lengths, prior, count, head + 2);
    }

    return expressionValue(source, starts, lengths, head, prior, count, kind, opcode);
  }

  /// Resolve storage from the source before consulting the typed opcode.
  /// An owned byte write can advance the owner without changing its name.
  public long sequenceStatementOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count
  ) {
    long kind = statementOpcode(source, starts, lengths, head);
    if (localLiteralAssignmentConditional(kind)) {
      long target = localLiteralAssignmentTargetToken(source, starts, head, kind);
      return resolvePriorDeclaration(source, starts, lengths, prior, count, target, false);
    }

    if (ownedStorageStatement(kind)) {
      return ownedStorageOperand(source, starts, lengths, prior, count, head, kind);
    }

    BorrowedIntrinsicOperand intrinsic = resolveBorrowedIntrinsicOperand(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (intrinsic.applies) {
      return intrinsic.value;
    }

    long opcode = operandResolutionOpcode(source, starts, lengths, head, prior, count);
    if (opcode < 0) {
      return -1;
    }

    return callValue(source, starts, lengths, head, prior, count, kind, opcode);
  }

  /// Decode the immediate carried by a validated statement.
  public long statementOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head
  ) {
    long opcode = statementOpcode(source, starts, lengths, head);
    long token = statementOperandToken(source, starts, lengths, head);
    boolean literal = opcode == STATEMENT_LOCAL_BOOLEAN;
    if (opcode == STATEMENT_LOCAL_BOOLEAN_CALL_ARGUMENT_NAMED) {
      literal = true;
    }

    if (twoArgumentBooleanCall(opcode)) {
      literal = true;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN) {
      literal = true;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_NOT) {
      literal = true;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN) {
      literal = true;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN_NOT) {
      literal = true;
    }

    if (literal) {
      return booleanValue(source, starts, lengths, token);
    }

    if (opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN) {
      return -1;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_CALL_NAMED) {
      return 0;
    }

    if (opcode == STATEMENT_LOCAL_CALL_NAMED) {
      return 0;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_NAMED) {
      return 0;
    }

    if (returnLocalPairStatement(opcode)) {
      return 0;
    }

    return parsedSignedNumber(source, starts, lengths, token);
  }

  /// Locate the first token of an immediate. Its sign belongs to the value.
  public long statementOperandToken(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head
  ) {
    long opcode = statementOpcode(source, starts, lengths, head);
    if (opcode == STATEMENT_ASSIGN) {
      return head + 2;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN) {
      return head + 1;
    }

    if (opcode == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      return head + 2;
    }

    if (opcode == STATEMENT_RETURN_LONG) {
      return head + 1;
    }

    if (oneArgumentCallStatement(opcode)) {
      return head + 5;
    }

    if (wideLocalCallStatement(opcode)) {
      return wideLocalCallArgumentToken(head, 0);
    }

    if (twoArgumentCallStatement(opcode)) {
      return twoArgumentFirstToken(head);
    }

    if (opcode == STATEMENT_RETURN_LOCAL_NAMED) {
      return head + 1;
    }

    if (returnLocalBinaryStatement(opcode)) {
      return head + 3;
    }

    if (opcode == STATEMENT_ASSERT_EQ) {
      return head + 5;
    }

    if (opcode == STATEMENT_ASSERT_LITERAL_EQ) {
      return head + 2;
    }

    if (opcode == STATEMENT_LOCAL_LONG_EQ_LITERAL_NAMED) {
      return head + 6;
    }

    if (opcode == STATEMENT_LOCAL_LONG_NE_LITERAL_NAMED) {
      return head + 6;
    }

    if (opcode == STATEMENT_LOCAL_LONG_LT_LITERAL_NAMED) {
      return head + 5;
    }

    if (opcode == STATEMENT_ASSERT_NAMED_LONG) {
      return head + 5;
    }

    if (namedLiteralComparisonConditional(opcode)) {
      return literalComparisonConditionalOperandToken(source, starts, head, opcode);
    }

    if (namedLocalConditional(opcode)) {
      long token = head + 8;
      if (namedLocalConditionalNegated(opcode)) {
        token += 1;
      }

      if (namedLocalConditionalAssignment(opcode)) {
        token -= 1;
      }

      return token;
    }

    if (namedLongBinary(opcode)) {
      return head + 5;
    }

    if (opcode == STATEMENT_LOCAL_BOOLEAN_NOT) {
      return head + 4;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN) {
      return head + 2;
    }

    if (opcode == STATEMENT_ASSERT_BOOLEAN_NOT) {
      return head + 3;
    }

    if (opcode == STATEMENT_ASSERT_LOCAL_BOOLEAN) {
      return head + 2;
    }

    return head + 3;
  }
}
