//! Joins source names, declaration types and local slots within one callable.

module wheeler.compiler.closure.loop_body_values;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.tokens;

classical class LoopBodyValues {
  private const long MAX_LOCALS = 256;
  private const long NAME = LOOP_VALUE_COUNT_LIMIT;
  private const long LENGTH = 2 * NAME;
  private const long LOCAL = 3 * NAME;
  private const long ORDINAL = 4 * NAME;
  private const long START = 5 * NAME;
  private const long SIZE = 6 * NAME;

  /// Local zero is a valid parameter. Report lookup failure separately.
  public record LoopBodyValue(long local, boolean valid) {}

  /// The scope stays fixed while the statement binds each operand. Only
  /// the declaration itself can look past the initializer to its new name.
  public record LoopScope(long owner, long ordinal, long values, long tokens) {}

  /// Returns the next statement in strict source order.
  public long nextLoopBodyStatement(
    long priorStart,
    long statementCount,
    borrow mut words statementRows,
    long statementStartRow
  ) {
    long selected = statementCount;
    long selectedStart = 16777217;
    long candidate = 0;
    while (candidate < statementCount) limit 4096 {
      long candidateStart = statementRows[statementStartRow + candidate];
      if (priorStart < candidateStart) {
        if (candidateStart < selectedStart) {
          selected = candidate;
          selectedStart = candidateStart;
        }
      }

      candidate += 1;
    }

    return selected;
  }

  /// Returns the lowest statement block owned by one callable.
  public long loopBodyRootBlockForOwner(
    long owner,
    long statementCount,
    borrow mut words statementRows
  ) {
    long root = 4096;
    long statement = 0;
    while (statement < statementCount) limit 4096 {
      if (statementRows[statement] == owner) {
        long block = statementRows[4096 + statement];
        if (block < root) {
          root = block;
        }
      }

      statement += 1;
    }

    return root;
  }

  /// Returns the unique token at one exact source start.
  public long tokenAtStart(long start, long tokenCount, borrow mut words tokenStarts) {
    long selected = -1;
    long token = 0;
    while (token < tokenCount) limit MAX_COMPILER_TOKENS {
      if (tokenStarts[token] == start) {
        if (-1 < selected) {
          return -1;
        }

        selected = token;
      }

      token += 1;
    }

    return selected;
  }

  /// Loop leaves follow the header, so ordinal zero already covers the
  /// parameters. A call's width includes its own result. Count only the
  /// names that precede the call or the result reserves that width twice.
  public long localBaseAtOrdinal(
    long owner,
    long ordinal,
    long valueCount,
    borrow mut words valueRows
  ) {
    long localBase = 0;
    long value = 0;
    while (value < valueCount) limit LOOP_VALUE_COUNT_LIMIT {
      if (valueRows[value] == owner) {
        if (valueRows[ORDINAL + value] < ordinal) {
          long slot = valueRows[LOCAL + value];
          if (slot < 0) {
            return MAX_LOCALS + 1;
          }

          if (MAX_LOCALS - 1 < slot) {
            return MAX_LOCALS + 1;
          }

          long local = slot + 1;
          if (localBase < local) {
            localBase = local;
          }
        }
      }

      value += 1;
    }

    return localBase;
  }

  private boolean sameName(borrow utf8 source, long left, long right, long length) {
    if (length < 1) {
      return false;
    }

    if (256 < length) {
      return false;
    }

    if (left < 0) {
      return false;
    }

    if (right < 0) {
      return false;
    }

    long last = bufferLength(source) - length;
    if (last < left) {
      return false;
    }

    if (last < right) {
      return false;
    }

    long offset = 0;
    while (offset < length) limit 256 {
      if (utf8Scalar(source, left + offset) != utf8Scalar(source, right + offset)) {
        return false;
      }

      offset += 1;
    }

    return true;
  }

  // Parameter rows cover the name alone. Declaration rows cover the
  // initializer too. The destination may bind at its own spelling, but
  // another mention in that initializer cannot read the new value.
  private boolean visible(borrow mut words rows, long row, long ordinal, long start) {
    long definition = rows[ORDINAL + row];
    if (definition < 0) {
      return false;
    }

    if (ordinal < definition) {
      return false;
    }

    if (rows[NAME + row] == start) {
      return true;
    }

    long first = rows[START + row];
    long size = rows[SIZE + row];
    if (first < 0) {
      return false;
    }

    if (size < 0) {
      return false;
    }

    return first < start - size + 1;
  }

  /// Bind one visible spelling. Two candidates in the same callable
  /// cannot silently select a different slot when rows change order.
  public LoopBodyValue resolveLoopBodyValue(
    borrow utf8 source,
    long start,
    long length,
    long owner,
    long ordinal,
    long valueCount,
    borrow mut words valueRows
  ) {
    long selected = -1;
    long row = 0;
    while (row < valueCount) limit LOOP_VALUE_COUNT_LIMIT {
      if (valueRows[row] == owner) {
        if (valueRows[LENGTH + row] == length) {
          if (visible(valueRows, row, ordinal, start)) {
            if (sameName(source, start, valueRows[NAME + row], length)) {
              if (-1 < selected) {
                return new LoopBodyValue(0, false);
              }

              selected = row;
            }
          }
        }
      }

      row += 1;
    }

    if (selected < 0) {
      return new LoopBodyValue(0, false);
    }

    long local = valueRows[LOCAL + selected];
    if (local < 0) {
      return new LoopBodyValue(0, false);
    }

    return new LoopBodyValue(local, local < MAX_LOCALS);
  }

  /// Return a slot for an operand token, or minus one on a failed join.
  public long loopLocalAt(
    LoopScope scope,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (token < 0) {
      return -1;
    }

    if (scope.tokens - 1 < token) {
      return -1;
    }

    LoopBodyValue value = resolveLoopBodyValue(
      source,
      starts[token],
      lengths[token],
      scope.owner,
      scope.ordinal,
      scope.values,
      values
    );
    if (value.valid == false) {
      return -1;
    }

    return value.local;
  }

  /// Type lookup and physical placement must agree on the same row.
  public long loopValueRow(long owner, long local, long count, borrow mut words values) {
    long selected = -1;
    long row = 0;
    while (row < count) limit LOOP_VALUE_COUNT_LIMIT {
      if (values[row] == owner) {
        if (values[LOCAL + row] == local) {
          if (-1 < selected) {
            return -1;
          }

          selected = row;
        }
      }

      row += 1;
    }

    return selected;
  }

  private long nameToken(
    long owner,
    long local,
    long count,
    borrow mut words values,
    long tokens,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long row = loopValueRow(owner, local, count, values);
    if (row < 0) {
      return -1;
    }

    long token = tokenAtStart(values[NAME + row], tokens, starts);
    if (token < 1) {
      return -1;
    }

    if (lengths[token] != values[LENGTH + row]) {
      return -1;
    }

    return token;
  }

  /// Reports whether one word code names a supported buffer write intrinsic.
  public boolean loopBufferSetToken(long wordCode) {
    if (wordCode == TOKEN_SET) {
      return true;
    }

    return wordCode == TOKEN_SET_BYTE;
  }

  /// A mutable borrow has one extra token before the type.
  public boolean borrowedLoopBodyLocal(
    borrow utf8 source,
    long owner,
    long local,
    long valueCount,
    borrow mut words valueRows,
    long tokenCount,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths
  ) {
    long token = nameToken(
      owner,
      local,
      valueCount,
      valueRows,
      tokenCount,
      tokenStarts,
      tokenLengths
    );
    if (1 < token) {
      if (
        sourceTokenCode(source, tokenStarts, tokenLengths, token - 2) == TOKEN_BORROW
      ) {
        return true;
      }
    }

    if (2 < token) {
      return sourceTokenCode(source, tokenStarts, tokenLengths, token - 3) == TOKEN_BORROW;
    }

    return false;
  }

  /// Returns the source type word code for one unique callable local.
  public long loopBodyValueType(
    borrow utf8 source,
    long owner,
    long local,
    long valueCount,
    borrow mut words valueRows,
    long tokenCount,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths
  ) {
    long token = nameToken(
      owner,
      local,
      valueCount,
      valueRows,
      tokenCount,
      tokenStarts,
      tokenLengths
    );
    if (token < 1) {
      return -1;
    }

    // An immutable bytes parameter has the same operations as byteview.
    // Normalize the spelling here so roots, loops and calls all reject
    // writes through that loan. A mutable loan has mut before the type.
    long type = sourceTokenCode(source, tokenStarts, tokenLengths, token - 1);
    if (type == TOKEN_BYTES) {
      if (1 < token) {
        if (
          sourceTokenCode(source, tokenStarts, tokenLengths, token - 2) == TOKEN_BORROW
        ) {
          return TOKEN_BYTEVIEW;
        }
      }
    }

    return type;
  }

  /// Buffer indices and stored scalar values require signed locals.
  public boolean signedLoopBodyLocal(
    borrow utf8 source,
    long owner,
    long local,
    long valueCount,
    borrow mut words valueRows,
    long tokenCount,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths
  ) {
    return loopBodyValueType(
      source,
      owner,
      local,
      valueCount,
      valueRows,
      tokenCount,
      tokenStarts,
      tokenLengths
    ) == TOKEN_LONG;
  }
}
