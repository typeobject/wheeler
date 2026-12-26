//! Recognizes a UTF-8 copy with one cursor for the load, store and update.

module wheeler.compiler.owned_utf8_copy_loops;

import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class OwnedUtf8CopyLoops {
  /// Names resolved owner-copy loops by their carried cursor local.
  public const long STATEMENT_OWNED_UTF8_COPY_LOOP_BASE = 393216;
  private const long COPY_LOOP_LOCAL_COUNT = 256;
  /// Packs one owner and source local into the primary operand.
  public const long COPY_LOOP_SOURCE_SCALE = 256;
  /// Packs one condition local and literal limit into the secondary operand.
  public const long COPY_LOOP_LIMIT_SCALE = 65536;
  private const long COPY_LOOP_TOKEN_WIDTH = 29;
  /// Counts the owner plus ten scalar and borrowed temporaries.
  public const long COPY_LOOP_FRAME_WIDTH = 11;
  private const long COPY_LOOP_CODE_LENGTH = 408;
  private const long COPY_LOOP_INSTRUCTION_COUNT = 16;

  /// Checks whether one opcode carries an owned UTF-8 copy-loop cursor.
  public boolean ownedUtf8CopyLoop(long opcode) {
    if (opcode < STATEMENT_OWNED_UTF8_COPY_LOOP_BASE) {
      return false;
    }

    return opcode < STATEMENT_OWNED_UTF8_COPY_LOOP_BASE + COPY_LOOP_LOCAL_COUNT;
  }

  /// Returns the cursor local carried by one resolved copy loop.
  public long ownedUtf8CopyCursor(long opcode) {
    return opcode - STATEMENT_OWNED_UTF8_COPY_LOOP_BASE;
  }

  /// Returns the token naming the copied owner.
  public long ownedUtf8CopyOwnerToken(long statementStart) {
    return statementStart + 11;
  }

  /// Returns the token naming the immutable UTF-8 source.
  public long ownedUtf8CopySourceToken(long statementStart) {
    return statementStart + 17;
  }

  /// Returns the token naming the loop condition's right local.
  public long ownedUtf8CopyLengthToken(long statementStart) {
    return statementStart + 4;
  }

  /// Returns the token naming the loop limit constant.
  public long ownedUtf8CopyLimitToken(long statementStart) {
    return statementStart + 7;
  }

  /// Returns the token naming the loop cursor.
  public long ownedUtf8CopyCursorToken(long statementStart) {
    return statementStart + 2;
  }

  /// Only this intrinsic pair can lower to the copy operation.
  public boolean ownedUtf8CopyLoopCandidate(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long statementStart
  ) {
    if (
      sourceTokenCode(source, tokenStarts, tokenLengths, statementStart + 9) == TOKEN_SET_BYTE
    ) {
      return sourceTokenCode(source, tokenStarts, tokenLengths, statementStart + 15)
        == TOKEN_UTF8_SCALAR;
    }

    return false;
  }

  /// Returns the canonical local frame width for one resolved copy loop.
  public long ownedUtf8CopyLocalCount(long opcode) {
    if (ownedUtf8CopyLoop(opcode)) {
      return COPY_LOOP_FRAME_WIDTH;
    }

    return -1;
  }

  /// Returns the canonical code width for one resolved copy loop.
  public long ownedUtf8CopyCodeLength(long opcode) {
    if (ownedUtf8CopyLoop(opcode)) {
      return COPY_LOOP_CODE_LENGTH;
    }

    return -1;
  }

  /// Returns the canonical instruction count for one resolved copy loop.
  public long ownedUtf8CopyInstructionCount(long opcode) {
    if (ownedUtf8CopyLoop(opcode)) {
      return COPY_LOOP_INSTRUCTION_COUNT;
    }

    return -1;
  }

  /// Both scalar and copy loops end with a unit update to the condition
  /// local. Only the scalar form can subtract or xor instead of advancing.
  public boolean unitLoopTail(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long cursor,
    long update,
    boolean copy
  ) {
    if (kinds[update] != 1) {
      return false;
    }

    if (sameTokenText(source, starts, lengths, cursor, update) == false) {
      return false;
    }

    if (punctuationAt(source, kinds, starts, update + 1, PUNCTUATION_PLUS) == false) {
      if (copy) {
        return false;
      }

      if (
        punctuationAt(source, kinds, starts, update + 1, PUNCTUATION_MINUS) == false
      ) {
        if (
          punctuationAt(source, kinds, starts, update + 1, PUNCTUATION_CARET) == false
        ) {
          return false;
        }
      }
    }

    if (
      punctuationAt(source, kinds, starts, update + 2, PUNCTUATION_ASSIGN) == false
    ) {
      return false;
    }

    if (lengths[update + 3] != 1) {
      return false;
    }

    if (utf8Scalar(source, starts[update + 3]) != SCALAR_DIGIT_ONE) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, update + 4, PUNCTUATION_SEMICOLON) == false
    ) {
      return false;
    }

    return punctuationAt(source, kinds, starts, update + 5, PUNCTUATION_CLOSE_BRACE);
  }

  // Both calls start with `(buffer, cursor`. Checking the cursor against
  // the guard here rules out a copy between two unrelated positions.
  private boolean indexedCall(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long cursor,
    long buffer
  ) {
    if (
      punctuationAt(source, kinds, starts, buffer - 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return false;
    }

    if (kinds[buffer] != 1) {
      return false;
    }

    if (punctuationAt(source, kinds, starts, buffer + 1, PUNCTUATION_COMMA) == false) {
      return false;
    }

    if (kinds[buffer + 2] != 1) {
      return false;
    }

    return sameTokenText(source, starts, lengths, cursor, buffer + 2);
  }

  private boolean copyBody(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long start,
    long cursor
  ) {
    long owner = ownedUtf8CopyOwnerToken(start);
    if (indexedCall(source, kinds, starts, lengths, cursor, owner) == false) {
      return false;
    }

    if (punctuationAt(source, kinds, starts, owner + 3, PUNCTUATION_COMMA) == false) {
      return false;
    }

    long input = ownedUtf8CopySourceToken(start);
    if (indexedCall(source, kinds, starts, lengths, cursor, input) == false) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, input + 3, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, input + 4, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, input + 5, PUNCTUATION_SEMICOLON) == false
    ) {
      return false;
    }

    return unitLoopTail(source, kinds, starts, lengths, cursor, input + 6, true);
  }

  /// Recognize the named limit and exact copy body before choosing its frame.
  public long ownedUtf8CopyLoopWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long start
  ) {
    if (ownedUtf8CopyLoopCandidate(source, starts, lengths, start) == false) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, start + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    long cursor = ownedUtf8CopyCursorToken(start);
    if (kinds[cursor] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_LESS_THAN) == false
    ) {
      return -1;
    }

    if (kinds[ownedUtf8CopyLengthToken(start)] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, start + 5, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, start + 6) != TOKEN_LIMIT) {
      return -1;
    }

    if (kinds[ownedUtf8CopyLimitToken(start)] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, start + 8, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return -1;
    }

    if (copyBody(source, kinds, starts, lengths, start, cursor)) {
      return COPY_LOOP_TOKEN_WIDTH;
    }

    return -1;
  }
}
