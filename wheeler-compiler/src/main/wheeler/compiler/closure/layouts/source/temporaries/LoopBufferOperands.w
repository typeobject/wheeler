//! Packs the logical owner and index of a loop buffer access.

module wheeler.compiler.closure.loop_buffer_operands;

import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.keyword_tokens;

classical class LoopBufferOperands {
  private const long LOCALS = 256;
  private const long PAIR = LOCALS * LOCALS;

  /// The owner type selects the operation. Each local occupies one byte.
  /// One bit above the pair records whether the owner needs a reborrow.
  public record LoopBufferOperand(long operand, long sourceType, boolean valid) {}

  private LoopBufferOperand invalid() {
    return new LoopBufferOperand(0, -1, false);
  }

  /// A store extends the same owner/index pair as a read. Resolve it
  /// once before deciding whether the value is a local or another read.
  public LoopBufferOperand resolveLoopBufferReadOperand(
    borrow utf8 source,
    long owner,
    long sourceLocal,
    long indexLocal,
    long valueCount,
    borrow mut words valueRows,
    long tokenCount,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths
  ) {
    if (sourceLocal < 0) {
      return invalid();
    }

    if (LOCALS - 1 < sourceLocal) {
      return invalid();
    }

    if (indexLocal < 0) {
      return invalid();
    }

    if (LOCALS - 1 < indexLocal) {
      return invalid();
    }

    long type = loopBodyValueType(
      source,
      owner,
      sourceLocal,
      valueCount,
      valueRows,
      tokenCount,
      tokenStarts,
      tokenLengths
    );
    if (type != TOKEN_WORDS) {
      if (type != TOKEN_BYTES) {
        if (type != TOKEN_BYTEVIEW) {
          return invalid();
        }
      }
    }

    if (
      signedLoopBodyLocal(
        source,
        owner,
        indexLocal,
        valueCount,
        valueRows,
        tokenCount,
        tokenStarts,
        tokenLengths
      ) == false
    ) {
      return invalid();
    }

    long operand = sourceLocal * LOCALS + indexLocal;
    if (
      borrowedLoopBodyLocal(
        source,
        owner,
        sourceLocal,
        valueCount,
        valueRows,
        tokenCount,
        tokenStarts,
        tokenLengths
      )
    ) {
      operand += PAIR;
    }

    return new LoopBufferOperand(operand, type, true);
  }

  /// Keep both borrow flags above the four local bytes. A summed read
  /// inserts its base immediately before the final index byte.
  public long packLoopCopy(LoopBufferOperand write, LoopBufferOperand read, long base) {
    long flags = 2 * (read.operand / PAIR) + write.operand / PAIR;
    long tuple = (flags * PAIR + write.operand % PAIR) * PAIR + read.operand % PAIR;
    if (base < 0) {
      return tuple;
    }

    return(tuple / LOCALS * LOCALS + base) * LOCALS + tuple % LOCALS;
  }
}
