//! Checks archive source windows and compares strings in unsigned byte order.

module wheeler.compiler.closure.source_string_ranges;

classical class SourceStringRanges {
  /// Bounds a complete string byte window by source artifact storage.
  public const long MAX_SOURCE_STRING_BYTES = 32768;

  /// Copy the exact source window that both the body and layout passes scan.
  public void copyArchiveSource(borrow byteview archive, long start, borrow mut bytes source) {
    long length = bufferLength(source);
    assert(-1 < start);
    assert(0 < length);
    assert(length < MAX_SOURCE_STRING_BYTES + 1);
    assert(length < bufferLength(archive) - start + 1);

    long offset = 0;
    while (offset < length) limit MAX_SOURCE_STRING_BYTES {
      setByte(source, offset, archive[start + offset]);
      offset += 1;
    }
  }

  /// Compares complete windows from independent borrowed views without copying them.
  /// Callers validate both extents before comparison. No allocation or mutation occurs.
  public long compareSourceStringRanges(
    borrow byteview left,
    long leftStart,
    long leftLength,
    borrow byteview right,
    long rightStart,
    long rightLength
  ) {
    long shared = leftLength;
    if (rightLength < shared) {
      shared = rightLength;
    }

    long offset = 0;
    while (offset < shared) limit MAX_SOURCE_STRING_BYTES {
      long leftByte = left[leftStart + offset];
      long rightByte = right[rightStart + offset];
      if (leftByte < rightByte) {
        return -1;
      }

      if (rightByte < leftByte) {
        return 1;
      }

      offset += 1;
    }

    if (leftLength < rightLength) {
      return -1;
    }

    if (rightLength < leftLength) {
      return 1;
    }

    return 0;
  }
}
