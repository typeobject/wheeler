//! Measure one classified statement before resolving names to frame slots.

module wheeler.compiler.statements;

import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.assignment_call_syntax;
import wheeler.compiler.boolean_declaration_kinds;
import wheeler.compiler.boolean_declaration_widths;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_return_forms;
import wheeler.compiler.early_return_kinds;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.helper_value_kinds;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.loop_forms;
import wheeler.compiler.named_literal_comparison_kinds;
import wheeler.compiler.named_local_assignment_kinds;
import wheeler.compiler.named_local_conditional_kinds;
import wheeler.compiler.named_local_update_kinds;
import wheeler.compiler.named_long_operations;
import wheeler.compiler.signed_ordering_syntax;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.structure;
import wheeler.compiler.tokens;

classical class Statements {
  // Assignment and compound update have the same spelling for local and
  // global targets. Resolution later chooses the destination and type.
  private long storeWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (kinds[head] != 1) {
      return -1;
    }

    long assign = head + 1;
    boolean named = kind == STATEMENT_ASSIGN_LOCAL_NAMED;
    if (localUpdateSourceStatement(kind)) {
      assign += 1;
      named = namedGlobalUpdate(kind);
    } else {
      if (localAssignmentSourceStatement(kind) == false) {
        return -1;
      }
    }

    if (punctuationAt(source, kinds, starts, assign, PUNCTUATION_ASSIGN) == false) {
      return -1;
    }

    long width = scalarOperandWidth(source, kinds, starts, lengths, assign + 1, named, true);
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, assign + 1 + width);
  }

  private long declarationWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (kinds[head + 1] != 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, head + 2, PUNCTUATION_ASSIGN) == false) {
      return -1;
    }

    long last = head + 3;
    boolean named = kind == STATEMENT_LOCAL_LONG_NAMED;
    if (named == false) {
      if (kind != STATEMENT_LOCAL_LONG) {
        if (kinds[last] != 1) {
          return -1;
        }

        named = namedLongPair(kind);
        last += 2;
      }
    }

    long width = scalarOperandWidth(source, kinds, starts, lengths, last, named, true);
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, last + width);
  }

  // Both signs in `assert(-1 == -2)` contribute to the statement width.
  // A global assertion may compare its left side with a named constant.
  private long equalityWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    long left = scalarOperandWidth(
      source,
      kinds,
      starts,
      lengths,
      head + 2,
      kind != STATEMENT_ASSERT_LITERAL_EQ,
      true
    );
    if (left < 1) {
      return -1;
    }

    long operator = head + 2 + left;
    if (punctuationAt(source, kinds, starts, operator, PUNCTUATION_ASSIGN) == false) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, operator + 1, PUNCTUATION_ASSIGN) == false
    ) {
      return -1;
    }

    long last = operator + 2;
    boolean named = kind == STATEMENT_ASSERT_LOCAL_PAIR_NAMED;
    if (kind == STATEMENT_ASSERT_EQ) {
      named = kinds[last] == 1;
    }

    long right = scalarOperandWidth(source, kinds, starts, lengths, last, named, true);
    if (right < 1) {
      return -1;
    }

    return closedStatementWidth(source, kinds, starts, head, last + right);
  }

  private long assertionWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (kind == STATEMENT_ASSERT_SIGNED_LT) {
      SignedOrderingFront front = signedOrderingFront(
        source,
        kinds,
        starts,
        lengths,
        head,
        MAX_COMPILER_TOKENS
      );
      if (front.valid) {
        return front.nextToken - head;
      }

      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, head + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    long first = head + 2;
    boolean named = kind == STATEMENT_ASSERT_LOCAL_BOOLEAN;
    if (kind == STATEMENT_ASSERT_BOOLEAN_NOT) {
      if (punctuationAt(source, kinds, starts, first, PUNCTUATION_BANG) == false) {
        return -1;
      }

      first += 1;
    } else {
      if (named == false) {
        if (kind != STATEMENT_ASSERT_BOOLEAN) {
          return equalityWidth(source, kinds, starts, lengths, head, kind);
        }
      }
    }

    if (
      scalarOperandWidth(source, kinds, starts, lengths, first, named, false) != 1
    ) {
      return -1;
    }

    return closedStatementWidth(source, kinds, starts, head, first + 1);
  }

  private long guardWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (kind == STATEMENT_IF_EQ_RETURN_UTF8_CALL_NAMED) {
      return earlyUtf8CallWidth(source, kinds, starts, lengths, head);
    }

    if (earlyReturnStatement(kind)) {
      return earlyReturnWidth(source, kinds, starts, lengths, head, kind);
    }

    if (localLiteralAssignmentConditional(kind)) {
      return localLiteralAssignmentConditionalWidth(
        source,
        kinds,
        starts,
        lengths,
        head,
        kind
      );
    }

    if (namedLiteralComparisonConditional(kind)) {
      return literalComparisonConditionalWidth(source, kinds, starts, lengths, head, kind);
    }

    if (namedLocalConditional(kind)) {
      return conditionalStatementWidth(source, kinds, starts, lengths, head, kind);
    }

    return -1;
  }

  /// Classify once. The width pass checks punctuation and literal ranges
  /// before the operand pass reads any value at the selected coordinates.
  public long statementWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head
  ) {
    long kind = statementOpcode(source, starts, lengths, head);
    if (kind < 0) {
      return -1;
    }

    long word = sourceTokenCode(source, starts, lengths, head);
    if (word == TOKEN_ASSERT) {
      return assertionWidth(source, kinds, starts, lengths, head, kind);
    }

    if (word == TOKEN_IF) {
      return guardWidth(source, kinds, starts, lengths, head, kind);
    }

    if (kind == STATEMENT_WHILE_LOCAL_LT_UPDATE_NAMED) {
      return whileStatementWidth(source, kinds, starts, lengths, head);
    }

    if (assignmentCallSourceStatement(kind)) {
      return assignmentCallWidth(source, kinds, starts, head, kind);
    }

    if (helperValueStatement(kind)) {
      return helperValueStatementWidth(source, kinds, starts, lengths, head, kind);
    }

    if (booleanDeclarationStatement(kind)) {
      return booleanDeclarationWidth(source, kinds, starts, lengths, head, kind);
    }

    if (word == TOKEN_LONG) {
      return declarationWidth(source, kinds, starts, lengths, head, kind);
    }

    return storeWidth(source, kinds, starts, lengths, head, kind);
  }
}
