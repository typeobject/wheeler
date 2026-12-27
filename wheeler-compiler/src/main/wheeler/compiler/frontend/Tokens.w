//! Classifies and decodes bounded source token ranges.

module wheeler.compiler.tokens;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_words;
import wheeler.lexer.scanner;

classical class Tokens {
  /// Returns an exact source-word code, or zero for unknown words and invalid windows.
  public long sourceTokenCode(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    if (token < 0) {
      return 0;
    }

    long lastStartToken = bufferLength(tokenStarts) - 1;
    if (lastStartToken < token) {
      return 0;
    }

    long lastLengthToken = bufferLength(tokenLengths) - 1;
    if (lastLengthToken < token) {
      return 0;
    }

    long start = tokenStarts[token];
    long length = tokenLengths[token];
    long code = sourceWordCode(source, start, length);
    return code;
  }

  /// Checks one token against the exact `rotateRight32` intrinsic name.
  public boolean rotateRight32Token(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    long code = sourceTokenCode(source, tokenStarts, tokenLengths, token);
    return code == TOKEN_ROTATE_RIGHT_32;
  }

  /// Checks one token against an exact punctuation scalar.
  public boolean punctuationAt(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long token,
    long scalar
  ) {
    if (tokenKinds[token] == 3) {
      return utf8Scalar(source, tokenStarts[token]) == scalar;
    }

    return false;
  }

  /// Measure from the statement head through the semicolon. The operand
  /// parser leaves the cursor on the first token it did not consume.
  public long terminatedWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long head,
    long end
  ) {
    if (punctuationAt(source, kinds, starts, end, PUNCTUATION_SEMICOLON)) {
      return end + 1 - head;
    }

    return -1;
  }

  /// Calls and assertions need the closing parenthesis before the terminator.
  public long closedStatementWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long head,
    long end
  ) {
    if (punctuationAt(source, kinds, starts, end, PUNCTUATION_CLOSE_PAREN)) {
      return terminatedWidth(source, kinds, starts, head, end + 1);
    }

    return -1;
  }

  private long groupEnd(long scalar) {
    if (scalar == PUNCTUATION_OPEN_PAREN) {
      return PUNCTUATION_CLOSE_PAREN;
    }

    if (scalar == PUNCTUATION_OPEN_SQUARE) {
      return PUNCTUATION_CLOSE_SQUARE;
    }

    if (scalar == PUNCTUATION_OPEN_BRACE) {
      return PUNCTUATION_CLOSE_BRACE;
    }

    return 0;
  }

  /// Matches scanner-owned delimiters in private scratch. An unmatched
  /// opener points to its parent. When it closes, replace that link with
  /// the matching token. Ordinary tokens point to themselves so callers
  /// can reuse scanner space without clearing it first.
  public boolean pairSourceGroups(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long count,
    borrow mut words pairs
  ) {
    if (count < 0) {
      return false;
    }

    assert(count < MAX_COMPILER_TOKENS + 1);
    assert(count < bufferLength(kinds) + 1);
    assert(count < bufferLength(starts) + 1);
    assert(count < bufferLength(pairs) + 1);

    long top = -1;
    long token = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      set(pairs, token, token);
      if (kinds[token] == 3) {
        long scalar = utf8Scalar(source, starts[token]);
        if (0 < groupEnd(scalar)) {
          set(pairs, token, top);
          top = token;
        } else {
          boolean end = scalar == PUNCTUATION_CLOSE_PAREN;
          if (scalar == PUNCTUATION_CLOSE_SQUARE) {
            end = true;
          }

          if (scalar == PUNCTUATION_CLOSE_BRACE) {
            end = true;
          }

          if (end) {
            if (top < 0) {
              return false;
            }

            if (groupEnd(utf8Scalar(source, starts[top])) != scalar) {
              return false;
            }

            long open = top;
            top = pairs[open];
            set(pairs, open, token);
            set(pairs, token, open);
          }
        }
      }

      token += 1;
    }

    return top == -1;
  }

  /// Checks whether `tokenText` denotes the same canonical value.
  public boolean sameTokenText(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long left,
    long right
  ) {
    if (tokenLengths[left] == tokenLengths[right]) {
      long cursor = 0;
      while (cursor < tokenLengths[left]) limit 256 {
        long leftScalar = utf8Scalar(source, tokenStarts[left] + cursor);
        long rightScalar = utf8Scalar(source, tokenStarts[right] + cursor);
        if (leftScalar < rightScalar) {
          return false;
        }

        if (rightScalar < leftScalar) {
          return false;
        }

        cursor += 1;
      }

      return true;
    }

    return false;
  }

  /// Returns the token width consumed by one signed integer literal.
  public long signedNumberWidth(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long token
  ) {
    if (tokenKinds[token] == 2) {
      return 1;
    }

    if (punctuationAt(source, tokenKinds, tokenStarts, token, PUNCTUATION_MINUS)) {
      if (bufferLength(tokenKinds) == token + 1) {
        return -1;
      }

      if (tokenKinds[token + 1] == 2) {
        return 2;
      }
    }

    return -1;
  }

  private boolean numberTokenWindowValid(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    if (token < 0) {
      return false;
    }

    if (token < bufferLength(tokenStarts)) {} else {
      return false;
    }

    if (token < bufferLength(tokenLengths)) {} else {
      return false;
    }

    long start = tokenStarts[token];
    long length = tokenLengths[token];
    if (start < 0) {
      return false;
    }

    if (length < 1) {
      return false;
    }

    return start < bufferLength(source) - length + 1;
  }

  private NumberValue signedTokenNumber(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    if (numberTokenWindowValid(source, tokenStarts, tokenLengths, token) == false) {
      return new NumberValue(0, false);
    }

    long magnitudeToken = token;
    boolean negative = utf8Scalar(source, tokenStarts[token]) == PUNCTUATION_MINUS;
    if (negative) {
      if (tokenLengths[token] == 1) {} else {
        return new NumberValue(0, false);
      }

      magnitudeToken += 1;
      if (
        numberTokenWindowValid(source, tokenStarts, tokenLengths, magnitudeToken) == false
      ) {
        return new NumberValue(0, false);
      }
    }

    long end = tokenStarts[magnitudeToken] + tokenLengths[magnitudeToken];
    return parseSignedNumber(source, tokenStarts[magnitudeToken], end, negative);
  }

  /// Checks a signed integer in scanner-owned columns without evaluating other tokens.
  public boolean signedNumberValid(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    NumberValue number = signedTokenNumber(source, tokenStarts, tokenLengths, token);
    return number.valid;
  }

  /// Keep the magnitude inside the same token window as its sign. Callers
  /// use this width to find the punctuation following an operand.
  public long checkedSignedWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    long width = signedNumberWidth(source, kinds, starts, token);
    if (width < 1) {
      return -1;
    }

    if (signedNumberValid(source, starts, lengths, token)) {
      return width;
    }

    return -1;
  }

  /// Follow the kind chosen by the syntax pass. A missing name must not
  /// turn a local operand into a literal or move the next delimiter.
  public long scalarOperandWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    boolean named,
    boolean signed
  ) {
    if (named) {
      if (kinds[token] == 1) {
        return 1;
      }

      return -1;
    }

    if (signed) {
      return checkedSignedWidth(source, kinds, starts, lengths, token);
    }

    if (booleanTokenCode(sourceTokenCode(source, starts, lengths, token))) {
      return 1;
    }

    return -1;
  }

  /// A name always occupies one token. Resolution later checks its type.
  public long namedOrSignedWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (kinds[token] == 1) {
      return 1;
    }

    return checkedSignedWidth(source, kinds, starts, lengths, token);
  }

  /// Decodes one signed integer token after canonical syntax validation.
  public long parsedSignedNumber(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    NumberValue number = signedTokenNumber(source, tokenStarts, tokenLengths, token);
    assert(number.valid);
    return number.value;
  }
}
