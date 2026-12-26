//! Joins a one-arm guard and its only return to their exact source windows.

module wheeler.compiler.closure.guarded_returns;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class GuardedReturns {
  private const long STATEMENTS = 4096;
  private const long FIRST_CHILD_ROW = 5 * STATEMENTS;

  /// The child row selects its own scope and frame. The token positions
  /// bound the condition and the result independently of comments.
  public record GuardedReturn(long child, long close, long result, long semicolon) {}

  private GuardedReturn invalid() {
    return new GuardedReturn(-1, 0, 0, 0);
  }

  private long onlyChild(long owner, long parent, long count, borrow mut words rows) {
    if (rows[parent] != owner) {
      return -1;
    }

    if (rows[LOOP_STATEMENT_CHILD_COUNT_ROW + parent] != 1) {
      return -1;
    }

    long block = rows[FIRST_CHILD_ROW + parent];
    if (block < 0) {
      return -1;
    }

    long child = -1;
    long row = 0;
    while (row < count) limit STATEMENTS {
      if (rows[row] == owner) {
        if (rows[STATEMENTS + row] == block) {
          if (-1 < child) {
            return -1;
          }

          if (rows[LOOP_STATEMENT_CHILD_COUNT_ROW + row] != 0) {
            return -1;
          }

          child = row;
        }
      }

      row += 1;
    }

    return child;
  }

  /// Check the return token, scalar grammar and semicolon in one scan.
  /// The loop pass must leave precisely these rows for the guard writer.
  public long guardedSemicolon(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long extent
  ) {
    if (token < 0) {
      return -1;
    }

    if (count - 3 < token) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, token) != TOKEN_RETURN) {
      return -1;
    }

    SourceReversibleResultRelation value = sourceReversibleResultRelation(
      source,
      token,
      count,
      kinds,
      starts,
      lengths
    );
    if (value.valid == false) {
      return -1;
    }

    if (starts[value.endToken] + 1 - starts[token] != extent) {
      return -1;
    }

    return value.endToken;
  }

  /// Both ordinary predicates and call predicates use this envelope.
  /// The operand pass must consume every token up to the closing paren.
  public GuardedReturn guardedReturn(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long owner,
    long parent,
    long statementCount,
    borrow mut words rows
  ) {
    if (token < 0) {
      return invalid();
    }

    if (count - 9 < token) {
      return invalid();
    }

    if (starts[token] != rows[LOOP_STATEMENT_START_ROW + parent]) {
      return invalid();
    }

    if (sourceTokenCode(source, starts, lengths, token) != TOKEN_IF) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return invalid();
    }

    long child = onlyChild(owner, parent, statementCount, rows);
    if (child < 0) {
      return invalid();
    }

    long result = tokenAtStart(rows[LOOP_STATEMENT_START_ROW + child], count, starts);
    if (result < token + 5) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, result - 2, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, result - 1, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return invalid();
    }

    long end = guardedSemicolon(
      source,
      result,
      count,
      kinds,
      starts,
      lengths,
      rows[LOOP_STATEMENT_LENGTH_ROW + child]
    );
    if (end < 0) {
      return invalid();
    }

    if (count - 2 < end) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, end + 1, PUNCTUATION_CLOSE_BRACE) == false
    ) {
      return invalid();
    }

    if (
      starts[end + 1] + 1 - starts[token] != rows[LOOP_STATEMENT_LENGTH_ROW + parent]
    ) {
      return invalid();
    }

    return new GuardedReturn(child, result - 2, result + 1, end);
  }

  /// The child follows the predicate in the frame, even when the table
  /// groups the parent's siblings before its body.
  public boolean guardedFrameValid(
    long parent,
    long child,
    long predicateWidth,
    long resultWidth,
    borrow mut words locals,
    borrow mut words physical
  ) {
    if (predicateWidth < 1) {
      return false;
    }

    if (resultWidth < 1) {
      return false;
    }

    if (locals[STATEMENTS + parent] != predicateWidth) {
      return false;
    }

    if (locals[STATEMENTS + child] != resultWidth) {
      return false;
    }

    long base = physical[parent];
    if (base < 0) {
      return false;
    }

    if (256 - base < predicateWidth) {
      return false;
    }

    if (256 - base - predicateWidth < resultWidth) {
      return false;
    }

    return physical[child] == base + predicateWidth;
  }
}
