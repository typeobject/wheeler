//! Writes and compares bounded canonical binary fields.

module wheeler.compiler.encoding;

import wheeler.compiler.encoding_widths;

classical class Encoding {
  /// Writes `unsignedLittleEndian` into caller-owned bounded output.
  public long writeUnsignedLittleEndian(
    borrow mut bytes output,
    long offset,
    long value,
    long width
  ) {
    if (value < 0) {
      return -1;
    }

    if (width < 1) {
      return -1;
    }

    if (8 < width) {
      return -1;
    }

    long cursor = 0;
    while (cursor < width) limit 8 {
      setByte(output, offset + cursor, value % 256);
      value = value / 256;
      cursor += 1;
    }

    if (value == 0) {
      return offset + width;
    }

    return -1;
  }

  /// Writes `signedLittleEndian` into caller-owned bounded output.
  public long writeSignedLittleEndian(
    borrow mut bytes output,
    long offset,
    long value,
    long width
  ) {
    if (width < 1) {
      return -1;
    }

    if (8 < width) {
      return -1;
    }

    long cursor = 0;
    while (cursor < width) limit 8 {
      long octet = value % 256;
      if (octet < 0) {
        octet += 256;
      }

      setByte(output, offset + cursor, octet);
      value = (value - octet) / 256;
      cursor += 1;
    }

    if (value == 0) {
      return offset + width;
    }

    if (value == -1) {
      return offset + width;
    }

    return -1;
  }

  /// Appends a full signed word to a product identity. All 64 bits matter,
  /// including the upper bytes of negative row and descriptor sentinels.
  public long writeProductWord(long value, borrow mut bytes output, long cursor) {
    assert(-1 < cursor);
    assert(cursor < bufferLength(output) - 7);
    return writeSignedLittleEndian(output, cursor, value, 8);
  }

  /// Copies one digest or a run of at most 64 direct dependency digests.
  /// Check the row in units of whole digests before computing byte offsets.
  public long writeProductIdentities(
    borrow byteview source,
    long first,
    long count,
    borrow mut bytes output,
    long cursor
  ) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < 65);
    assert(count < bufferLength(source) / 32 - first + 1);
    assert(-1 < cursor);
    long length = count * 32;
    assert(length < bufferLength(output) - cursor + 1);

    long start = first * 32;
    long offset = 0;
    while (offset < length) limit 2048 {
      setByte(output, cursor + offset, source[start + offset]);
      offset += 1;
    }

    return cursor + length;
  }

  private long hexDigit(long scalar) {
    if (47 < scalar) {
      if (scalar < 58) {
        return scalar - 48;
      }
    }

    if (96 < scalar) {
      if (scalar < 103) {
        return scalar - 87;
      }
    }

    return -1;
  }

  /// Scalar, symbol and callable products start with the same two digests.
  /// The package digest is binary. Decode the lowercase source digest only
  /// into private input, since a bad final digit invalidates the whole prefix.
  public long writeProductOwner(
    borrow byteview packages,
    long packageRow,
    borrow byteview manifest,
    long start,
    borrow mut bytes input,
    long cursor
  ) {
    if (start < 0) {
      return -1;
    }

    if (bufferLength(manifest) - 64 < start) {
      return -1;
    }

    assert(cursor < bufferLength(input) - 63);
    cursor = writeProductIdentities(packages, packageRow, 1, input, cursor);
    long i = 0;
    while (i < 32) limit 32 {
      long high = hexDigit(manifest[start + i * 2]);
      long low = hexDigit(manifest[start + i * 2 + 1]);
      if (high < 0) {
        return -1;
      }

      if (low < 0) {
        return -1;
      }

      setByte(input, cursor + i, high * 16 + low);
      i += 1;
    }

    return cursor + 32;
  }

  /// Writes `asciiSlice` into caller-owned bounded output.
  public long writeAsciiSlice(
    borrow mut bytes output,
    long offset,
    borrow utf8 input,
    long start,
    long length
  ) {
    long cursor = 0;
    while (cursor < length) limit 256 {
      long inputCursor = start + cursor;
      if (utf8Width(input, inputCursor) == 1) {
        setByte(output, offset + cursor, utf8Scalar(input, inputCursor));
        cursor += 1;
      } else {
        return -1;
      }
    }

    return offset + length;
  }

  /// Compares `asciiSlices` under canonical byte ordering.
  public long compareAsciiSlices(
    borrow utf8 input,
    long leftStart,
    long leftLength,
    long rightStart,
    long rightLength
  ) {
    long cursor = 0;
    while (cursor < leftLength) limit 256 {
      if (cursor < rightLength) {
        long left = utf8Scalar(input, leftStart + cursor);
        long right = utf8Scalar(input, rightStart + cursor);
        if (left < right) {
          return -1;
        }

        if (right < left) {
          return 1;
        }

        cursor += 1;
      } else {
        return 1;
      }
    }

    if (cursor < rightLength) {
      return -1;
    }

    return 0;
  }

  private long mainScalar(long index) {
    if (index == 0) {
      return 109;
    }

    if (index == 1) {
      return 97;
    }

    if (index == 2) {
      return 105;
    }

    return 110;
  }

  /// Compares `asciiSliceToMain` under canonical byte ordering.
  public long compareAsciiSliceToMain(borrow utf8 input, long start, long length) {
    long cursor = 0;
    while (cursor < length) limit 256 {
      if (cursor < 4) {
        long left = utf8Scalar(input, start + cursor);
        long right = mainScalar(cursor);
        if (left < right) {
          return -1;
        }

        if (right < left) {
          return 1;
        }

        cursor += 1;
      } else {
        return 1;
      }
    }

    if (cursor < 4) {
      return -1;
    }

    return 0;
  }

  /// Writes `instructionHeader` into caller-owned bounded output.
  public long writeInstructionHeader(
    borrow mut bytes output,
    long offset,
    long opcode,
    long operandCount
  ) {
    offset = writeUnsignedLittleEndian(output, offset, opcode, ENCODING_WIDTH_U16);
    offset = writeUnsignedLittleEndian(output, offset, operandCount, ENCODING_WIDTH_U16);
    long byteLength = ENCODING_INSTRUCTION_HEADER_BYTES + operandCount * ENCODING_WIDTH_U64;
    return writeUnsignedLittleEndian(output, offset, byteLength, ENCODING_WIDTH_U32);
  }

  /// Rounds a nonnegative offset up to the next eight-byte boundary.
  public long align8(long value) {
    if (value < 0) {
      return -1;
    }

    long remainder = value % 8;
    if (remainder == 0) {
      return value;
    }

    return value + (8 - remainder);
  }

  /// Writes `directoryEntry` into caller-owned bounded output.
  public long writeDirectoryEntry(
    borrow mut bytes output,
    long cursor,
    long sectionType,
    long sectionOffset,
    long sectionLength
  ) {
    cursor = writeUnsignedLittleEndian(output, cursor, sectionType, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, sectionOffset, ENCODING_WIDTH_U64);
    cursor = writeUnsignedLittleEndian(output, cursor, sectionLength, ENCODING_WIDTH_U64);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 8, ENCODING_WIDTH_U32);
    return writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U32);
  }

  /// Writes `functionDescriptor` into caller-owned bounded output.
  public long writeFunctionDescriptor(
    borrow mut bytes output,
    long cursor,
    long id,
    long name,
    long forwardOffset,
    long forwardLength,
    long flags,
    long inverseOffset,
    long inverseLength,
    long parameterCount,
    long localCount,
    long typeOffset
  ) {
    cursor = writeUnsignedLittleEndian(output, cursor, id, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, name, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, flags, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, forwardOffset, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, forwardLength, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, inverseOffset, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, inverseLength, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, parameterCount, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, localCount, ENCODING_WIDTH_U32);
    return writeUnsignedLittleEndian(output, cursor, typeOffset, ENCODING_WIDTH_U32);
  }
}
