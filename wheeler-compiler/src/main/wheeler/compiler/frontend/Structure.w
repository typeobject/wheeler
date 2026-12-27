//! Locate the entry body and measure scalar helper statements.

module wheeler.compiler.structure;

import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.borrowed_intrinsic_syntax;
import wheeler.compiler.call_argument_sources;
import wheeler.compiler.call_forms;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.named_boolean_return_kinds;
import wheeler.compiler.named_comparison_kinds;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.named_return_comparison_operands;
import wheeler.compiler.named_signed_return_kinds;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.resolved_return_call_kinds;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.void_call_source_forms;
import wheeler.compiler.void_call_source_kinds;
import wheeler.compiler.void_call_syntax;
import wheeler.compiler.wide_local_calls;

classical class Structure {
  /// Return the first token inside `entry void main() {`.
  public long minimalBodyStart(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long entry
  ) {
    if (sourceTokenCode(source, starts, lengths, entry) != TOKEN_ENTRY) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, entry + 1) != TOKEN_VOID) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, entry + 2) != TOKEN_MAIN) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, entry + 3, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, entry + 4, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, entry + 5, PUNCTUATION_OPEN_BRACE)) {
      return entry + 6;
    }

    return -1;
  }

  // The classifier selects a local or literal right operand. Keep that
  // choice when checking the operator and finding the semicolon.
  private long comparisonWidth(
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

    long operator = PUNCTUATION_ASSIGN;
    if (returnBooleanInequalityStatement(kind)) {
      operator = PUNCTUATION_BANG;
    }

    if (returnSignedInequalityStatement(kind)) {
      operator = PUNCTUATION_BANG;
    }

    if (returnSignedLessThanStatement(kind)) {
      operator = PUNCTUATION_LESS_THAN;
    }

    if (punctuationAt(source, kinds, starts, head + 2, operator) == false) {
      return -1;
    }

    long right = head + 3;
    if (operator != PUNCTUATION_LESS_THAN) {
      if (punctuationAt(source, kinds, starts, right, PUNCTUATION_ASSIGN) == false) {
        return -1;
      }

      right += 1;
    }

    long width = scalarOperandWidth(
      source,
      kinds,
      starts,
      lengths,
      right,
      returnComparisonLocalRight(kind),
      returnComparisonSigned(kind)
    );
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, right + width);
  }

  private long returnedCallWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long head
  ) {
    if (kinds[head + 1] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, head + 2, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    // A returned helper call accepts names only. Every comma commits
    // the parser to another name, including after the last legal slot.
    long cursor = head + 3;
    if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_PAREN)) {
      return terminatedWidth(source, kinds, starts, head, cursor + 1);
    }

    long count = 0;
    while (count < MAX_FORWARDED_SCALAR_ARGUMENTS) limit MAX_FORWARDED_SCALAR_ARGUMENTS {
      if (kinds[cursor] != 1) {
        return -1;
      }

      cursor += 1;
      count += 1;
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COMMA) == false) {
        return closedStatementWidth(source, kinds, starts, head, cursor);
      }

      cursor += 1;
    }

    return -1;
  }

  private long returnedValueWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (returnComparisonStatement(kind)) {
      return comparisonWidth(source, kinds, starts, lengths, head, kind);
    }

    if (kind == STATEMENT_RETURN_HELPER_CALL_NAMED) {
      return returnedCallWidth(source, kinds, starts, head);
    }

    long last = head + 1;
    boolean named = kind == STATEMENT_RETURN_LOCAL_NAMED;
    boolean signed = kind == STATEMENT_RETURN_LONG;
    if (kind == STATEMENT_RETURN_BOOLEAN_NOT_NAMED) {
      if (punctuationAt(source, kinds, starts, last, PUNCTUATION_BANG) == false) {
        return -1;
      }

      named = true;
      last += 1;
    }

    // Check binary returns against the same operator table that chose
    // the statement kind. A pair takes a name in the final position.
    if (named == false) {
      if (signed == false) {
        if (kind != STATEMENT_RETURN_BOOLEAN) {
          return arithmeticWidth(source, kinds, starts, lengths, head, kind);
        }
      }
    }

    long width = scalarOperandWidth(source, kinds, starts, lengths, last, named, signed);
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, last + width);
  }

  private long arithmeticWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    boolean pair = returnLocalPairStatement(kind);
    if (pair == false) {
      if (returnLocalBinaryStatement(kind) == false) {
        return -1;
      }
    }

    if (kinds[head + 1] != 1) {
      return -1;
    }

    if (kinds[head + 2] != 3) {
      return -1;
    }

    long operator = utf8Scalar(source, starts[head + 2]);
    if (arithmeticStatement(operator, pair, true) != kind) {
      return -1;
    }

    long width = scalarOperandWidth(source, kinds, starts, lengths, head + 3, pair, true);
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, head + 3 + width);
  }

  // Both arguments can have a sign. Only look for the comma after
  // consuming the first magnitude, then do the same for the close.
  private long pairWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long kind
  ) {
    boolean signed = twoArgumentBooleanCall(kind) == false;
    long left = scalarOperandWidth(
      source,
      kinds,
      starts,
      lengths,
      first,
      twoArgumentCallFirstNamed(kind),
      signed
    );
    if (left < 1) {
      return -1;
    }

    long comma = first + left;
    if (punctuationAt(source, kinds, starts, comma, PUNCTUATION_COMMA) == false) {
      return -1;
    }

    long right = scalarOperandWidth(
      source,
      kinds,
      starts,
      lengths,
      comma + 1,
      twoArgumentCallSecondNamed(kind),
      signed
    );
    if (right < 1) {
      return -1;
    }

    return left + 1 + right;
  }

  private long localCallWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (wideLocalCallStatement(kind)) {
      return wideLocalCallWidth(source, kinds, starts, head, kind);
    }

    if (kinds[head + 1] != 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, head + 2, PUNCTUATION_ASSIGN) == false) {
      return -1;
    }

    if (kinds[head + 3] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, head + 4, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    long first = head + 5;
    long width = 0;
    if (oneArgumentCallStatement(kind)) {
      width = scalarOperandWidth(
        source,
        kinds,
        starts,
        lengths,
        first,
        oneArgumentCallNamed(kind),
        oneArgumentBooleanCall(kind) == false
      );
    }

    if (twoArgumentCallStatement(kind)) {
      width = pairWidth(source, kinds, starts, lengths, first, kind);
    }

    if (width < 0) {
      return -1;
    }

    return closedStatementWidth(source, kinds, starts, head, first + width);
  }

  /// Storage and call forms have their own punctuation rules. Only
  /// ordinary scalar returns reach the expression width check.
  public long helperValueStatementWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long head,
    long kind
  ) {
    if (ownedStorageStatement(kind)) {
      return ownedStorageStatementWidth(source, kinds, starts, head, kind);
    }

    if (anyVoidCallSourceStatement(kind)) {
      return voidCallStatementWidth(source, kinds, starts, head, kind);
    }

    if (borrowedIntrinsicSourceStatement(kind)) {
      return borrowedIntrinsicStatementWidth(source, kinds, starts, head, kind);
    }

    if (scalarResultCallStatement(kind)) {
      return localCallWidth(source, kinds, starts, lengths, head, kind);
    }

    return returnedValueWidth(source, kinds, starts, lengths, head, kind);
  }
}
