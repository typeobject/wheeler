//! Bind the second operand after selecting the typed statement.

module wheeler.compiler.secondary_operands;

import wheeler.compiler.assertion_resolution;
import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.assignment_call_resolution;
import wheeler.compiler.boolean_tokens;
import wheeler.compiler.borrowed_intrinsic_resolution;
import wheeler.compiler.borrowed_intrinsic_syntax;
import wheeler.compiler.call_argument_sources;
import wheeler.compiler.call_forms;
import wheeler.compiler.class_constants;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_return_kinds;
import wheeler.compiler.early_return_operands;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.early_utf8_call_resolution;
import wheeler.compiler.literal_comparison_operations;
import wheeler.compiler.local_resolution;
import wheeler.compiler.loop_forms;
import wheeler.compiler.named_literal_comparison_kinds;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.operand_resolution_opcode;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.owned_storage_operands;
import wheeler.compiler.owned_utf8_copy_loops;
import wheeler.compiler.owned_utf8_copy_resolution;
import wheeler.compiler.resolved_early_result_kinds;
import wheeler.compiler.resolved_local_loop_forms;
import wheeler.compiler.resolved_local_loop_kinds;
import wheeler.compiler.resolved_local_loop_operands;
import wheeler.compiler.return_expressions;
import wheeler.compiler.source_scalars;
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

classical class SecondaryOperands {
  private const long LOOP_SOURCE_FORM_COUNT = 2;

  // The source form determines the token position. The resolved opcode
  // tells us whether the name denotes a local or a class constant.
  private long secondArgument(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    long token = twoArgumentSecondToken(source, starts, head);
    boolean signed = twoArgumentBooleanCall(opcode) == false;
    if (twoArgumentCallSecondNamed(opcode)) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, token, signed);
    }

    if (twoArgumentCallSecondNamed(kind)) {
      ConstantResolution constant = resolveClassConstant(
        source,
        starts,
        lengths,
        token,
        signed
      );
      if (constant.valid) {
        return constant.value;
      }

      return -1;
    }

    if (signed) {
      return parsedSignedNumber(source, starts, lengths, token);
    }

    if (sourceTokenCode(source, starts, lengths, token) == TOKEN_TRUE) {
      return 1;
    }

    return 0;
  }

  private long signedOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (loopOperandNamed(source, starts, token)) {
      ConstantResolution constant = resolveClassConstant(source, starts, lengths, token, true);
      if (constant.valid) {
        return constant.value;
      }

      return -1;
    }

    return parsedSignedNumber(source, starts, lengths, token);
  }

  // The guard owns the primary operand. Its result follows the entire
  // comparison, including the sign of a negative literal.
  private long guardResult(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (kind == STATEMENT_IF_HELPER_CALL_RETURN_HELPER_CALL_NAMED) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 11, true);
    }

    boolean addition = resolvedEarlyAdditionReturn(opcode);
    boolean local = resolvedEarlyLocalReturn(opcode);
    if (addition) {
      local = true;
    }

    if (local) {
      long token = earlyComparisonReturnToken(source, starts, head, opcode);
      boolean signed = resolvedEarlySignedReturn(opcode);
      if (addition) {
        signed = true;
      }

      return resolvePriorDeclaration(source, starts, lengths, prior, count, token, signed);
    }

    EarlyReturnOperand result = resolveEarlyReturnSecondaryOperand(
      source,
      starts,
      lengths,
      head,
      opcode
    );
    if (result.valid) {
      return result.value;
    }

    return -1;
  }

  private long controlOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (kind == STATEMENT_ASSERT_SIGNED_LT) {
      ResolvedAssertion assertion = resolveAssertion(
        source,
        starts,
        lengths,
        head,
        prior,
        count,
        kind
      );
      assert(assertion.valid);
      return assertion.secondaryOperand;
    }

    if (localLiteralAssignmentConditional(kind)) {
      long literal = localLiteralAssignmentComparisonToken(head, kind);
      long word = sourceTokenCode(source, starts, lengths, literal);
      if (word == TOKEN_TRUE) {
        return 1;
      }

      if (word == TOKEN_FALSE) {
        return 0;
      }

      return parsedSignedNumber(source, starts, lengths, literal);
    }

    if (earlyReturnStatement(kind)) {
      return guardResult(source, starts, lengths, head, prior, count, kind, opcode);
    }

    if (ownedUtf8CopyLoop(opcode)) {
      return resolveOwnedUtf8CopySecondaryOperand(source, starts, lengths, head, prior, count);
    }

    if (resolvedLocalWhile(opcode)) {
      long limitToken = whileLimitToken(source, starts, head);
      long pair = localWhileLimitPair(resolvedLocalWhileForm(opcode));
      if (pair % LOOP_SOURCE_FORM_COUNT == 1) {
        return resolvePriorDeclaration(
          source,
          starts,
          lengths,
          prior,
          count,
          limitToken,
          true
        );
      }

      return signedOperand(source, starts, lengths, limitToken);
    }

    if (namedLiteralComparisonConditional(opcode)) {
      long comparison = head + 5;
      if (literalComparisonConditionalLessThan(opcode)) {
        comparison -= 1;
      }

      return signedOperand(source, starts, lengths, comparison);
    }

    if (opcode == STATEMENT_ASSERT_LITERAL_EQ) {
      long right = head + 5;
      if (utf8Scalar(source, starts[head + 2]) == PUNCTUATION_MINUS) {
        right += 1;
      }

      return parsedSignedNumber(source, starts, lengths, right);
    }

    return 0;
  }

  private long scalarOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count,
    long kind,
    long opcode
  ) {
    if (returnLocalBinaryStatement(kind)) {
      return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 1, true);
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
      if (expression.primaryOperand == false) {
        if (expression.valid) {
          return expression.rightOperand;
        }

        return -1;
      }

      if (returnLocalPairStatement(kind)) {
        return resolvePriorDeclaration(source, starts, lengths, prior, count, head + 1, true);
      }
    }

    if (wideLocalCallStatement(opcode)) {
      return resolvePriorScalarDeclaration(
        source,
        starts,
        lengths,
        prior,
        count,
        threeArgumentSecondToken(head)
      );
    }

    if (twoArgumentCallStatement(opcode)) {
      return secondArgument(source, starts, lengths, head, prior, count, kind, opcode);
    }

    return controlOperand(source, starts, lengths, head, prior, count, kind, opcode);
  }

  /// Packed calls split arguments across both operands. Handle these
  /// before looking for a single scalar in the second position.
  public long sequenceStatementSecondaryOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    borrow mut words prior,
    long count
  ) {
    long kind = statementOpcode(source, starts, lengths, head);
    if (borrowedIntrinsicSourceStatement(kind)) {
      return intrinsicSecondaryOperand(source, starts, lengths, prior, count, head, kind);
    }

    if (ownedStorageStatement(kind)) {
      return ownedStorageSecondaryOperand(source, starts, lengths, prior, count, head, kind);
    }

    long opcode = operandResolutionOpcode(source, starts, lengths, head, prior, count);
    if (assignmentCallStatement(opcode)) {
      return resolveAssignmentCallLastSources(
        source,
        starts,
        lengths,
        prior,
        count,
        head,
        opcode
      );
    }

    if (wideReturnCall(opcode)) {
      return resolveWideReturnLastSources(
        source,
        starts,
        lengths,
        prior,
        count,
        head,
        opcode
      );
    }

    if (packedWideLocalCall(opcode)) {
      return resolveWideLocalLastSources(source, starts, lengths, prior, count, head, opcode);
    }

    if (3 < voidCallArity(opcode)) {
      return resolveVoidCallLastSources(source, starts, lengths, prior, count, head, opcode);
    }

    if (earlyUtf8Call(opcode)) {
      return resolveEarlyUtf8CallOperand(source, starts, lengths, head, prior, count);
    }

    boolean second = kind == STATEMENT_CALL_VOID_TWO_NAMED;
    if (kind == STATEMENT_CALL_VOID_THREE_NAMED) {
      second = true;
    }

    if (second) {
      return resolvePriorScalarDeclaration(source, starts, lengths, prior, count, head + 4);
    }

    if (kind == STATEMENT_CALL_VOID_ZERO_NAMED) {
      return 0;
    }

    if (kind == STATEMENT_CALL_VOID_ONE_NAMED) {
      return 0;
    }

    return scalarOperand(source, starts, lengths, head, prior, count, kind, opcode);
  }
}
