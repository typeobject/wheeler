//! Parses source type fronts while leaving nominal identity to the binding owner.

module wheeler.compiler.source_type_syntax;

import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_front_windows;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceTypeSyntax {
  private const long MAX_SLOT_DEPTH = 256;
  private const long MAX_SLOT_PROBES = MAX_SLOT_DEPTH + 1;
  private const long MAX_ARRAY_LENGTH = 65535;

  /// Names the base-type token window and the end of one complete type spelling.
  /// A negative baseType denotes a nominal name which still requires binding.
  public record SourceTypeFront(
    long nameStartToken,
    long nameEndToken,
    long nextToken,
    long baseType,
    boolean compound,
    boolean valid
  ) {}

  /// A closed Slot wraps a scalar or fixed scalar array. The closing
  /// angle excludes any sequence suffix on the outer variant.
  public record SlotUse(long scalar, long extent, long depth, long close) {}

  /// The type front has checked each delimiter and the scalar spelling.
  /// A fixed array inside a payload can wrap only the innermost scalar.
  public SlotUse sourceSlotUse(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    SourceTypeFront type
  ) {
    assert(type.valid);
    long depth = (type.nameStartToken - first) / 2;
    assert(0 < depth);
    long close = type.nameEndToken;
    long extent = 0;
    if (utf8Scalar(source, starts[close]) == PUNCTUATION_OPEN_SQUARE) {
      extent = parsedSignedNumber(source, starts, lengths, close + 1);
      close += 3;
    }

    close += depth - 1;
    assert(utf8Scalar(source, starts[close]) == PUNCTUATION_GREATER_THAN);
    return new SlotUse(type.baseType, extent, depth, close);
  }

  private SourceTypeFront invalidTypeFront() {
    return new SourceTypeFront(0, 0, 0, -1, false, false);
  }

  private long namedTypeEnd(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long count,
    long start
  ) {
    if (kinds[start] != 1) {
      return -1;
    }

    long cursor = start + 1;
    while (cursor + 1 < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_DOT) == false) {
        break;
      }

      if (kinds[cursor + 1] != 1) {
        return -1;
      }

      cursor += 2;
    }

    if (cursor + 2 < count) {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COLON)) {
        if (
          punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_COLON) == false
        ) {
          return -1;
        }

        // The scanner splits punctuation. The lexer treats :: as one
        // token, so no trivia can separate the two colons.
        if (starts[cursor + 1] != starts[cursor] + 1) {
          return -1;
        }

        if (kinds[cursor + 2] != 1) {
          return -1;
        }

        return cursor + 3;
      }
    }

    if (cursor != start + 1) {
      return -1;
    }

    return cursor;
  }

  private boolean storageType(long type) {
    if (type == TYPE_REGION) {
      return true;
    }

    if (type == TYPE_WORDS) {
      return true;
    }

    if (type == TYPE_BYTES) {
      return true;
    }

    if (type == TYPE_LONG_MAP) {
      return true;
    }

    if (type == TYPE_UTF8) {
      return true;
    }

    return type == TYPE_BYTE_VIEW;
  }

  // A slice can wrap the outermost Slot. Inside a Slot the payload
  // must have a fixed size. Check that here at the opening bracket.
  private long suffixEnd(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long start,
    long depth
  ) {
    if (start == count) {
      return start;
    }

    if (
      punctuationAt(source, kinds, starts, start, PUNCTUATION_OPEN_SQUARE) == false
    ) {
      return start;
    }

    long cursor = start + 1;
    if (count < cursor + 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_SQUARE)) {
      if (0 < depth) {
        return -1;
      }

      return cursor + 1;
    }

    if (count < cursor + 2) {
      return -1;
    }

    if (kinds[cursor] != 2) {
      return -1;
    }

    if (signedNumberValid(source, starts, lengths, cursor) == false) {
      return -1;
    }

    long length = parsedSignedNumber(source, starts, lengths, cursor);
    if (length < 1) {
      return -1;
    }

    if (MAX_ARRAY_LENGTH < length) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_CLOSE_SQUARE) == false
    ) {
      return -1;
    }

    return cursor + 2;
  }

  /// Parses scanner-owned primitive, nominal, array, slice, and Slot type syntax.
  /// Source syntax bounds do not widen the separate aggregate lowering profile.
  public SourceTypeFront sourceTypeFront(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long start,
    boolean allowVoid
  ) {
    if (sourceFrontWindowValid(kinds, starts, lengths, count, start) == false) {
      return invalidTypeFront();
    }

    long cursor = start;
    long depth = 0;
    boolean slot = false;
    while (cursor + 1 < count) limit MAX_SLOT_PROBES {
      long code = sourceTokenCode(source, starts, lengths, cursor);
      if (code != TOKEN_SLOT) {
        break;
      }

      if (
        punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_LESS_THAN) == false
      ) {
        break;
      }

      if (depth == MAX_SLOT_DEPTH) {
        return invalidTypeFront();
      }

      slot = true;
      depth += 1;
      cursor += 2;
    }

    if (count < cursor + 1) {
      return invalidTypeFront();
    }

    long baseStart = cursor;
    long baseEnd = namedTypeEnd(source, kinds, starts, count, cursor);
    if (baseEnd < 0) {
      return invalidTypeFront();
    }

    long baseType = -1;
    if (baseEnd == baseStart + 1) {
      long baseCode = sourceTokenCode(source, starts, lengths, baseStart);
      baseType = primitiveType(baseCode);
      if (baseCode == TOKEN_VOID) {
        if (allowVoid == false) {
          return invalidTypeFront();
        }

        baseType = 0;
      }
    }

    if (slot) {
      boolean payload = baseType == TYPE_SIGNED;
      if (baseType == TYPE_BOOLEAN) {
        payload = true;
      }

      if (baseType == TYPE_DONE) {
        payload = true;
      }

      if (payload == false) {
        return invalidTypeFront();
      }
    }

    cursor = suffixEnd(source, kinds, starts, lengths, count, baseEnd, depth);
    if (cursor < 0) {
      return invalidTypeFront();
    }

    boolean compound = slot;
    if (baseEnd < cursor) {
      compound = true;
      if (storageType(baseType)) {
        return invalidTypeFront();
      }

      if (baseType == 0) {
        return invalidTypeFront();
      }
    }

    while (0 < depth) limit MAX_SLOT_DEPTH {
      if (count < cursor + 1) {
        return invalidTypeFront();
      }

      if (
        punctuationAt(source, kinds, starts, cursor, PUNCTUATION_GREATER_THAN) == false
      ) {
        return invalidTypeFront();
      }

      depth -= 1;
      cursor = suffixEnd(source, kinds, starts, lengths, count, cursor + 1, depth);
      if (cursor < 0) {
        return invalidTypeFront();
      }
    }

    return new SourceTypeFront(baseStart, baseEnd, cursor, baseType, compound, true);
  }
}
