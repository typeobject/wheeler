//! Resolves direct loop-buffer writes and indexed copies.

module wheeler.compiler.closure.resolved_loop_buffer_products;

import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_buffer_operands;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class ResolvedLoopBufferProducts {
  /// Reports one resolved direct buffer operation.
  public record ResolvedLoopBufferProduct(long opcode, long operand, boolean valid) {}

  private record Window(long owner, long ordinal, long token, long tokens, long values) {}

  private ResolvedLoopBufferProduct invalid() {
    return new ResolvedLoopBufferProduct(0, 0, false);
  }

  // The last operand can be a local, a read or a read with a summed
  // index. Check every separator before looking up any operand name.
  private long closing(
    Window window,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts
  ) {
    long token = window.token;
    if (token < 0) {
      return -1;
    }

    if (window.tokens - 9 < token) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, token + 3, PUNCTUATION_COMMA) == false) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, token + 5, PUNCTUATION_COMMA) == false) {
      return -1;
    }

    long close = token + 7;
    if (punctuationAt(source, kinds, starts, close, PUNCTUATION_OPEN_SQUARE)) {
      close += 2;
      if (window.tokens - 3 < close) {
        return -1;
      }

      if (punctuationAt(source, kinds, starts, close, PUNCTUATION_PLUS)) {
        close += 2;
        if (window.tokens - 3 < close) {
          return -1;
        }
      }

      if (
        punctuationAt(source, kinds, starts, close, PUNCTUATION_CLOSE_SQUARE) == false
      ) {
        return -1;
      }

      close += 1;
    }

    if (
      punctuationAt(source, kinds, starts, close, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, close + 1, PUNCTUATION_SEMICOLON) == false
    ) {
      return -1;
    }

    return close;
  }

  private long localAt(
    Window window,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    LoopBodyValue value = resolveLoopBodyValue(
      source,
      starts[token],
      lengths[token],
      window.owner,
      window.ordinal,
      window.values,
      values
    );
    if (value.valid == false) {
      return -1;
    }

    if (255 < value.local) {
      return -1;
    }

    return value.local;
  }

  private LoopBufferOperand pair(
    Window window,
    long buffer,
    long index,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long target = localAt(window, buffer, source, values, starts, lengths);
    long slot = localAt(window, index, source, values, starts, lengths);
    return resolveLoopBufferReadOperand(
      source,
      window.owner,
      target,
      slot,
      window.values,
      values,
      window.tokens,
      starts,
      lengths
    );
  }

  private long signedAt(
    Window window,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long local = localAt(window, token, source, values, starts, lengths);
    if (local < 0) {
      return -1;
    }

    if (
      signedLoopBodyLocal(
        source,
        window.owner,
        local,
        window.values,
        values,
        window.tokens,
        starts,
        lengths
      ) == false
    ) {
      return -1;
    }

    return local;
  }

  // A byte view may be read into a byte buffer. The summed-index
  // instruction exists only for that copy direction.
  private long copyOpcode(long destination, long source, boolean sum) {
    if (destination == TOKEN_BYTES) {
      if (source == TOKEN_BYTEVIEW) {
        if (sum) {
          return BODY_BYTEVIEW_TO_BYTES_COPY_SUM;
        }

        return BODY_BYTEVIEW_TO_BYTES_COPY;
      }
    }

    if (sum) {
      return -1;
    }

    if (destination != source) {
      return -1;
    }

    if (destination == TOKEN_WORDS) {
      return BODY_WORDS_COPY;
    }

    return BODY_BYTES_COPY;
  }

  /// Resolve the destination before extending its pair with the value.
  public ResolvedLoopBufferProduct resolveLoopBufferProduct(
    borrow utf8 source,
    long owner,
    long ordinal,
    long token,
    long valueCount,
    borrow mut words values,
    long tokenCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    Window window = new Window(owner, ordinal, token, tokenCount, valueCount);
    long close = closing(window, source, kinds, starts);
    if (close < 0) {
      return invalid();
    }

    LoopBufferOperand write = pair(
      window,
      token + 2,
      token + 4,
      source,
      values,
      starts,
      lengths
    );
    if (write.valid == false) {
      return invalid();
    }

    long word = sourceTokenCode(source, starts, lengths, token);
    long opcode = BODY_WORDS_SET;
    if (word == TOKEN_SET_BYTE) {
      if (write.sourceType != TOKEN_BYTES) {
        return invalid();
      }

      opcode = BODY_BYTES_SET;
    } else {
      if (word != TOKEN_SET) {
        return invalid();
      }

      if (write.sourceType != TOKEN_WORDS) {
        return invalid();
      }
    }

    if (close == token + 7) {
      long value = signedAt(window, token + 6, source, values, starts, lengths);
      if (value < 0) {
        return invalid();
      }

      return new ResolvedLoopBufferProduct(opcode, write.operand * 256 + value, true);
    }

    LoopBufferOperand read = pair(
      window,
      token + 6,
      close - 2,
      source,
      values,
      starts,
      lengths
    );
    if (read.valid == false) {
      return invalid();
    }

    boolean sum = close == token + 12;
    opcode = copyOpcode(write.sourceType, read.sourceType, sum);
    if (opcode < 0) {
      return invalid();
    }

    long base = -1;
    if (sum) {
      base = signedAt(window, token + 8, source, values, starts, lengths);
      if (base < 0) {
        return invalid();
      }
    }

    return new ResolvedLoopBufferProduct(opcode, packLoopCopy(write, read, base), true);
  }
}
