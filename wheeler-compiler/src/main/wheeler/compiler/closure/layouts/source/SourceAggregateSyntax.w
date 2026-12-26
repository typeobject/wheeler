//! Shares scanner ranges and primitive type codes across nominal declarations and uses.

module wheeler.compiler.closure.source_aggregate_syntax;

import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.type_codes;

classical class SourceAggregateSyntax {
  /// Checks one scanner token for exact punctuation.
  public boolean punctuation(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long token,
    long expected
  ) {
    if (tokenKinds[token] != 3) {
      return false;
    }

    return utf8Scalar(source, tokenStarts[token]) == expected;
  }

  /// Compares two exact UTF-8 source ranges.
  public boolean sameRange(
    borrow utf8 source,
    long leftStart,
    long leftLength,
    long rightStart,
    long rightLength
  ) {
    if (leftLength != rightLength) {
      return false;
    }

    long offset = 0;
    while (offset < leftLength) limit 256 {
      if (
        utf8Scalar(source, leftStart + offset) != utf8Scalar(source, rightStart + offset)
      ) {
        return false;
      }

      offset += utf8Width(source, leftStart + offset);
    }

    return true;
  }

  /// Constructor, variant constructor, field, index and slice are the five source forms.
  public boolean aggregateOperationKind(long kind) {
    if (kind < 1) {
      return false;
    }

    return kind < 6;
  }

  /// Checks a local row window before any caller adds the two coordinates.
  public boolean aggregateWindow(long first, long count, long end) {
    if (first < 0) {
      return false;
    }

    if (count < 0) {
      return false;
    }

    return count < end - first + 1;
  }

  private boolean validName(long start, long length, long end) {
    if (length < 1) {
      return false;
    }

    if (256 < length) {
      return false;
    }

    return aggregateWindow(start, length, end);
  }

  /// A lookup searches one declaration, case or field window. A missing
  /// spelling returns -1. Duplicates and malformed name ranges return -2.
  public long aggregateNameRow(
    borrow utf8 source,
    long start,
    long length,
    borrow mut words rows,
    long names,
    long stride,
    long first,
    long count
  ) {
    assert(0 < stride);
    assert(stride < 257);
    assert(aggregateWindow(names, stride * 2, bufferLength(rows)));
    if (aggregateWindow(first, count, stride) == false) {
      return -2;
    }

    long size = bufferLength(source);
    if (validName(start, length, size) == false) {
      return -2;
    }

    long found = -1;
    long row = first;
    while (row < first + count) limit 256 {
      long candidate = rows[names + row];
      long width = rows[names + stride + row];
      if (validName(candidate, width, size) == false) {
        return -2;
      }

      if (sameRange(source, start, length, candidate, width)) {
        if (-1 < found) {
          return -2;
        }

        found = row;
      }

      row += 1;
    }

    return found;
  }

  /// Finds the closing token paired with one opening token.
  public long closingToken(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long open,
    long tokenCount,
    long opening,
    long closing
  ) {
    long depth = 1;
    long cursor = open + 1;
    while (cursor < tokenCount) limit MAX_COMPILER_TOKENS {
      if (punctuation(source, tokenKinds, tokenStarts, cursor, opening)) {
        depth += 1;
      }

      if (punctuation(source, tokenKinds, tokenStarts, cursor, closing)) {
        depth -= 1;
        if (depth == 0) {
          return cursor;
        }
      }

      cursor += 1;
    }

    return -1;
  }

  /// Maps an admitted primitive word code to its bytecode type.
  public long primitiveType(long code) {
    if (code == TOKEN_LONG) {
      return TYPE_SIGNED;
    }

    if (code == TOKEN_BOOLEAN) {
      return TYPE_BOOLEAN;
    }

    if (code == TOKEN_REGION) {
      return TYPE_REGION;
    }

    if (code == TOKEN_WORDS) {
      return TYPE_WORDS;
    }

    if (code == TOKEN_BYTES) {
      return TYPE_BYTES;
    }

    if (code == TOKEN_LONGMAP) {
      return TYPE_LONG_MAP;
    }

    if (code == TOKEN_UTF8) {
      return TYPE_UTF8;
    }

    if (code == TOKEN_BYTEVIEW) {
      return TYPE_BYTE_VIEW;
    }

    if (code == TOKEN_DONE) {
      return TYPE_DONE;
    }

    return -1;
  }
}
