//! Turns the selected test into the program entry and preserves its body.

module wheeler.runtime.testing.runners.test_source_lowering;

import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;
import wheeler.runtime.testing.runners.test_entry_projection;
import wheeler.runtime.testing.runners.test_source_plan;

classical class TestSourceLowering {
  private const long ENTRY_PREFIX_BYTES = 19;
  /// A scalar initializer can grow the private entry after source admission.
  public const long MAX_LOWERED_ENTRY_BYTES = MAX_TEST_SOURCE_BYTES + 280;
  private const long SCAN_BYTES = MAX_LOWERED_ENTRY_BYTES + 3 * MAX_COMPILER_TOKENS * 8;

  // Work with negative values throughout. The smallest signed integer has
  // no positive counterpart, even though its decimal digits fit in 19 bytes.
  private long signedTextLength(long value) {
    long length = 1;
    long remaining = value;
    if (remaining < 0) {
      length += 1;
    } else {
      remaining = 0 - remaining;
    }

    while (remaining < -9) limit 19 {
      remaining = remaining / 10;
      length += 1;
    }

    return length;
  }

  private long writeSignedText(borrow mut bytes output, long cursor, long value) {
    long length = signedTextLength(value);
    long start = cursor;
    long remaining = value;
    if (remaining < 0) {
      setByte(output, cursor, 45);
      cursor += 1;
    } else {
      remaining = 0 - remaining;
    }

    long end = start + length;
    long position = end - 1;
    while (remaining < -9) limit 19 {
      setByte(output, position, 48 - remaining % 10);
      remaining = remaining / 10;
      position -= 1;
    }

    setByte(output, position, 48 - remaining);
    return end;
  }

  private long entryPrefixLength(EntryProjection projection, long caseKind, long caseValue) {
    assert(projection.valid);
    assert(projection.kind == caseKind);

    long length = ENTRY_PREFIX_BYTES;
    if (caseKind == 1) {
      return length;
    }

    // The name, the three bytes of " = ", and the final semicolon are
    // common to both initializers. Only the type and the literal vary.
    length += projection.parameterLength + 4;
    if (caseKind == 2) {
      return length + 5 + signedTextLength(caseValue);
    }

    assert(caseKind == 3);
    if (caseValue == 0) {
      return length + 8 + 5;
    }

    assert(caseValue == 1);
    return length + 8 + 4;
  }

  private long writeEntryPrefix(
    borrow byteview input,
    long sourceStart,
    EntryProjection projection,
    long caseKind,
    long caseValue,
    borrow mut bytes output,
    long start
  ) {
    writeAscii(output, start, "entry void main() {");
    long cursor = start + ENTRY_PREFIX_BYTES;
    if (caseKind == 1) {
      return cursor;
    }

    if (caseKind == 2) {
      writeAscii(output, cursor, "long ");
      cursor += 5;
    } else {
      writeAscii(output, cursor, "boolean ");
      cursor += 8;
    }

    long offset = 0;
    while (offset < projection.parameterLength) limit 255 {
      setByte(output, cursor, input[sourceStart + projection.parameterStart + offset]);
      cursor += 1;
      offset += 1;
    }

    writeAscii(output, cursor, " = ");
    cursor += 3;
    if (caseKind == 2) {
      cursor = writeSignedText(output, cursor, caseValue);
    } else {
      if (caseValue == 0) {
        writeAscii(output, cursor, "false");
        cursor += 5;
      } else {
        writeAscii(output, cursor, "true");
        cursor += 4;
      }
    }

    setByte(output, cursor, 59);
    return cursor + 1;
  }

  /// Only the selected header changes length. Every other entry becomes
  /// spaces, one per source byte, including the bytes of UTF-8 comments.
  public long selectedEntrySourceLength(
    long sourceLength,
    EntryProjection projection,
    long caseKind,
    long caseValue
  ) {
    long prefixLength = entryPrefixLength(projection, caseKind, caseValue);
    return sourceLength + prefixLength - (projection.body - projection.start);
  }

  /// A full source can grow when the runner inserts main and a scalar local.
  /// Keep the original plan for case identity. Only the private entry needs
  /// to fit the compiler's source window after this rewrite.
  public long fitSelectedEntry(borrow mut bytes entry) {
    long length = bufferLength(entry);
    if (length < MAX_TEST_SOURCE_BYTES + 1) {
      return length;
    }

    assert(length < MAX_LOWERED_ENTRY_BYTES + 1);
    region arena = new region(/* bytes= */ SCAN_BYTES, /* allocations= */ 4);
    bytes copy = allocateBytes(arena, length);
    long index = 0;
    while (index < length) limit MAX_LOWERED_ENTRY_BYTES {
      setByte(copy, index, entry[index]);
      index += 1;
    }

    utf8 source = freezeUtf8(copy);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words starts = allocate(arena, MAX_COMPILER_TOKENS);
    words sizes = allocate(arena, MAX_COMPILER_TOKENS);
    long count = scanSemanticTokens(source, kinds, starts, sizes);
    assert(0 < count);

    // Copy complete tokens in place. One space per gap keeps operators
    // and names apart. Quoted spaces and comment markers stay in the token.
    long cursor = 0;
    long previous = 0;
    long token = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      long position = starts[token];
      if (0 < token) {
        if (previous < position) {
          setByte(entry, cursor, 32);
          cursor += 1;
        }
      }

      previous = position + sizes[token];
      while (position < previous) limit MAX_LOWERED_ENTRY_BYTES {
        setByte(entry, cursor, entry[position]);
        cursor += 1;
        position += 1;
      }

      token += 1;
    }

    assert(cursor < MAX_TEST_SOURCE_BYTES + 1);
    drop(sizes);
    drop(starts);
    drop(kinds);
    drop(source);
    drop(arena);
    return cursor;
  }

  /// Use the projection and ranges from one call to materializeTestEntryProjection
  /// on this source. Check the exact output size before copying the first byte.
  public void copySelectedEntrySource(
    borrow byteview input,
    long sourceStart,
    long sourceLength,
    EntryProjection projection,
    borrow mut words ranges,
    long caseKind,
    long caseValue,
    borrow mut bytes output
  ) {
    assert(bufferLength(ranges) == ENTRY_PROJECTION_ROWS);
    assert(-1 < sourceStart);
    assert(0 < sourceLength);
    assert(sourceLength < MAX_TEST_SOURCE_BYTES + 1);
    assert(sourceLength < bufferLength(input) - sourceStart + 1);

    long loweredLength = selectedEntrySourceLength(
      sourceLength,
      projection,
      caseKind,
      caseValue
    );
    assert(bufferLength(output) == loweredLength);

    long inputCursor = 0;
    long outputCursor = 0;
    long row = 0;
    while (row < projection.rangeCount) limit MAX_ENTRY_PROJECTION_RANGES {
      long start = ranges[row];
      long end = ranges[MAX_ENTRY_PROJECTION_RANGES + row];
      while (inputCursor < start) limit MAX_TEST_SOURCE_BYTES {
        setByte(output, outputCursor, input[sourceStart + inputCursor]);
        inputCursor += 1;
        outputCursor += 1;
      }

      if (start == projection.start) {
        outputCursor = writeEntryPrefix(
          input,
          sourceStart,
          projection,
          caseKind,
          caseValue,
          output,
          outputCursor
        );
        inputCursor = projection.body;
      } else {
        long blank = start;
        while (blank < end) limit MAX_TEST_SOURCE_BYTES {
          setByte(output, outputCursor, 32);
          outputCursor += 1;
          blank += 1;
        }

        inputCursor = end;
      }

      row += 1;
    }

    while (inputCursor < sourceLength) limit MAX_TEST_SOURCE_BYTES {
      setByte(output, outputCursor, input[sourceStart + inputCursor]);
      inputCursor += 1;
      outputCursor += 1;
    }

    assert(outputCursor == loweredLength);
  }
}
