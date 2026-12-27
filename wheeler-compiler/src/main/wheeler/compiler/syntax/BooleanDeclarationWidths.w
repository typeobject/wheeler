//! Measure a Boolean declaration from its name through the final operand.

module wheeler.compiler.boolean_declaration_widths;

import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.tokens;

classical class BooleanDeclarationWidths {
  private long comparisonOperator(long kind) {
    if (kind == STATEMENT_LOCAL_LONG_LT_NAMED) {
      return PUNCTUATION_LESS_THAN;
    }

    if (kind == STATEMENT_LOCAL_LONG_LT_LITERAL_NAMED) {
      return PUNCTUATION_LESS_THAN;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_EQ_NAMED) {
      return PUNCTUATION_ASSIGN;
    }

    if (kind == STATEMENT_LOCAL_LONG_EQ_LITERAL_NAMED) {
      return PUNCTUATION_ASSIGN;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NE_NAMED) {
      return PUNCTUATION_BANG;
    }

    if (kind == STATEMENT_LOCAL_LONG_NE_LITERAL_NAMED) {
      return PUNCTUATION_BANG;
    }

    return -1;
  }

  private boolean namedOperand(long kind) {
    if (kind == STATEMENT_LOCAL_BOOLEAN_NAMED) {
      return true;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NOT_NAMED) {
      return true;
    }

    if (kind == STATEMENT_LOCAL_LONG_LT_NAMED) {
      return true;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_EQ_NAMED) {
      return true;
    }

    return kind == STATEMENT_LOCAL_BOOLEAN_NE_NAMED;
  }

  // The first operand of a comparison must name a local. Only the
  // right operand may span two tokens when it includes a minus sign.
  private long lastOperand(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long first,
    long kind,
    long operator
  ) {
    if (kind == STATEMENT_LOCAL_BOOLEAN) {
      return first;
    }

    if (kind == STATEMENT_LOCAL_BOOLEAN_NAMED) {
      return first;
    }

    if (operator < 0) {
      if (kind != STATEMENT_LOCAL_BOOLEAN_NOT) {
        if (kind != STATEMENT_LOCAL_BOOLEAN_NOT_NAMED) {
          return -1;
        }
      }

      if (punctuationAt(source, kinds, starts, first, PUNCTUATION_BANG)) {
        return first + 1;
      }

      return -1;
    }

    if (kinds[first] != 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, first + 1, operator) == false) {
      return -1;
    }

    if (operator == PUNCTUATION_LESS_THAN) {
      return first + 2;
    }

    if (punctuationAt(source, kinds, starts, first + 2, PUNCTUATION_ASSIGN)) {
      return first + 3;
    }

    return -1;
  }

  /// Non-call initializers end in a name, a Boolean or a signed literal.
  public long booleanDeclarationWidth(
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

    long operator = comparisonOperator(kind);
    long last = lastOperand(source, kinds, starts, head + 3, kind, operator);
    if (last < 0) {
      return -1;
    }

    long width = scalarOperandWidth(
      source,
      kinds,
      starts,
      lengths,
      last,
      namedOperand(kind),
      0 < operator
    );
    if (width < 1) {
      return -1;
    }

    return terminatedWidth(source, kinds, starts, head, last + width);
  }
}
