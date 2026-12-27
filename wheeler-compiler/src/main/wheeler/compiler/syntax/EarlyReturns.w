//! Measure the guard and the single return inside it in token order.

module wheeler.compiler.early_return_forms;

import wheeler.compiler.class_constants;
import wheeler.compiler.early_return_kinds;
import wheeler.compiler.early_return_result_kinds;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.tokens;

classical class EarlyReturnForms {
  // A helper guard and a forwarded return both call a named helper
  // with one local. The caller checks the delimiter after the call.
  private long callWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long first
  ) {
    if (kinds[first] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    if (kinds[first + 2] != 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, first + 3, PUNCTUATION_CLOSE_PAREN)) {
      return 4;
    }

    return -1;
  }

  private long comparisonWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long first
  ) {
    if (kinds[first] != 1) {
      return -1;
    }

    long right = first + 2;
    if (
      punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_LESS_THAN) == false
    ) {
      if (
        punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_ASSIGN) == false
      ) {
        return -1;
      }

      if (punctuationAt(source, kinds, starts, right, PUNCTUATION_ASSIGN) == false) {
        return -1;
      }

      right += 1;
    }

    // A name on this side resolves to a signed class constant. Return
    // expressions have a different rule and may read prior locals.
    if (kinds[right] == 1) {
      if (classConstantHasType(source, starts, lengths, right, true) == false) {
        return -1;
      }
    }

    long width = namedOrSignedWidth(source, kinds, starts, lengths, right);
    if (width < 1) {
      return -1;
    }

    return right + width - first;
  }

  private long computedOperator(long kind) {
    if (comparisonGuardResultAddition(kind)) {
      return PUNCTUATION_PLUS;
    }

    if (comparisonGuardResultRemainder(kind)) {
      return PUNCTUATION_PERCENT;
    }

    if (comparisonGuardResultDivision(kind)) {
      return PUNCTUATION_SLASH;
    }

    return PUNCTUATION_MINUS;
  }

  private long resultWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long guard,
    long first,
    long kind
  ) {
    if (kind == STATEMENT_IF_HELPER_CALL_RETURN_HELPER_CALL_NAMED) {
      return callWidth(source, kinds, starts, first);
    }

    if (helperGuardResultSigned(kind)) {
      return namedOrSignedWidth(source, kinds, starts, lengths, first);
    }

    if (comparisonGuardResultSigned(kind) == false) {
      return scalarOperandWidth(source, kinds, starts, lengths, first, false, false);
    }

    if (comparisonGuardResultComputed(kind) == false) {
      return namedOrSignedWidth(source, kinds, starts, lengths, first);
    }

    // The opcode carries one local index for both the comparison and
    // the computation. Verify that both occurrences name that local.
    if (sameTokenText(source, starts, lengths, guard, first) == false) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, first + 1, computedOperator(kind)) == false
    ) {
      return -1;
    }

    long right = namedOrSignedWidth(source, kinds, starts, lengths, first + 2);
    if (right < 1) {
      return -1;
    }

    return 2 + right;
  }

  /// The classifier selects the guard form. Measure it before locating
  /// the return so a negative comparison moves the whole body with it.
  public long earlyReturnWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (earlyReturnStatement(kind) == false) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, head + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    long guard = head + 2;
    long width = 0;
    if (helperGuard(kind)) {
      width = callWidth(source, kinds, starts, guard);
    } else {
      width = comparisonWidth(source, kinds, starts, lengths, guard);
    }

    if (width < 1) {
      return -1;
    }

    long close = guard + width;
    if (
      punctuationAt(source, kinds, starts, close, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, close + 1, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, close + 2) != TOKEN_RETURN) {
      return -1;
    }

    long first = close + 3;
    long result = resultWidth(source, kinds, starts, lengths, guard, first, kind);
    if (result < 1) {
      return -1;
    }

    long end = first + result;
    if (punctuationAt(source, kinds, starts, end, PUNCTUATION_SEMICOLON) == false) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, end + 1, PUNCTUATION_CLOSE_BRACE)) {
      return end + 2 - head;
    }

    return -1;
  }
}
