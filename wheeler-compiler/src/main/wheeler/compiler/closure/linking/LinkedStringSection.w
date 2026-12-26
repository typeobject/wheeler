//! Sorts the names used by the final program and assigns their canonical IDs.

module wheeler.compiler.closure.linked_string_section;

classical class LinkedStringSection {
  private const long MAX_STRING_BYTES = 1048576;
  private const long MAX_STRINGS = 16384;
  private const long MAX_NAME = 4096;
  private const long MARK_BYTES = MAX_STRINGS * 8;
  private const long SORT_BYTES = MARK_BYTES * 3;

  // Cache the first sixteen bytes of each name. Nonzero ASCII makes a
  // zero-padded big-endian word sort like the bytes, even for short names.
  private void cachePrefixes(
    borrow byteview archive,
    long archiveBytes,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words heads,
    borrow mut words tails
  ) {
    long row = 0;
    while (row < count) limit MAX_STRINGS {
      long start = starts[row];
      long length = lengths[row];
      assert(-1 < start);
      assert(0 < length);
      assert(length < MAX_NAME + 1);
      assert(start < archiveBytes - length + 1);

      long head = 0;
      long tail = 0;
      long place = 72057594037927936;
      long index = 0;
      while (index < length) limit MAX_NAME {
        long value = archive[start + index];
        assert(0 < value);
        assert(value < 128);

        if (index == 8) {
          place = 72057594037927936;
        }

        if (index < 8) {
          head += value * place;
        } else {
          if (index < 16) {
            tail += value * place;
          }
        }

        place = place / 256;
        index += 1;
      }

      set(heads, row, head);
      set(tails, row, tail);
      row += 1;
    }
  }

  private long compareStrings(
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words heads,
    borrow mut words tails,
    long left,
    long right
  ) {
    if (heads[left] != heads[right]) {
      return heads[left] - heads[right];
    }

    if (tails[left] != tails[right]) {
      return tails[left] - tails[right];
    }

    long shared = lengths[left];
    if (lengths[right] < shared) {
      shared = lengths[right];
    }

    long index = 16;
    while (index < shared) limit MAX_NAME {
      long difference = archive[starts[left] + index] - archive[starts[right] + index];
      if (difference != 0) {
        return difference;
      }

      index += 1;
    }

    return lengths[left] - lengths[right];
  }

  private long minimum(long a, long b) {
    if (a < b) {
      return a;
    }

    return b;
  }

  // Merge adjacent runs of source rows. Dependency order need not bear any
  // relation to name order. Moving each row once per pass also covers a
  // closure whose names arrive in reverse order.
  private void mergeRuns(
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words heads,
    borrow mut words tails,
    long count,
    long width,
    borrow mut words source,
    borrow mut words target
  ) {
    long out = 0;
    while (out < count) limit MAX_STRINGS {
      long left = out;
      long middle = minimum(out + width, count);
      long right = middle;
      long end = minimum(middle + width, count);

      while (out < end) limit MAX_STRINGS {
        boolean takeLeft = right == end;
        if (left < middle) {
          if (right < end) {
            takeLeft = compareStrings(
              archive,
              starts,
              lengths,
              heads,
              tails,
              source[left],
              source[right]
            ) < 1;
          }
        }

        if (takeLeft) {
          set(target, out, source[left]);
          left += 1;
        } else {
          set(target, out, source[right]);
          right += 1;
        }

        out += 1;
      }
    }
  }

  private long assignIds(
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words heads,
    borrow mut words tails,
    long count,
    borrow mut words sorted,
    borrow mut words rows
  ) {
    long used = 0;
    long row = 0;
    while (row < count) limit MAX_STRINGS {
      if (rows[row] != 0) {
        assert(rows[row] == 1);
        set(sorted, used, row);
        used += 1;
      }

      row += 1;
    }

    assert(0 < used);

    // The marks have served their purpose. Reuse their column for the
    // alternate run and finish each pair of passes in the sorted column.
    long width = 1;
    while (width < used) limit 7 {
      mergeRuns(archive, starts, lengths, heads, tails, used, width, sorted, rows);
      mergeRuns(archive, starts, lengths, heads, tails, used, width * 2, rows, sorted);
      width = width * 4;
    }

    row = 0;
    while (row < count) limit MAX_STRINGS {
      set(rows, row, -1);
      row += 1;
    }

    // Compact equal bytes in place. Every reference to a shared name gets
    // the same ID. A source row with no reference keeps the sentinel.
    long unique = 0;
    long index = 0;
    while (index < used) limit MAX_STRINGS {
      long current = sorted[index];
      boolean distinct = true;
      if (0 < unique) {
        distinct = compareStrings(
          archive,
          starts,
          lengths,
          heads,
          tails,
          sorted[unique - 1],
          current
        ) != 0;
      }

      if (distinct) {
        set(sorted, unique, current);
        unique += 1;
      }

      set(rows, current, unique - 1);
      index += 1;
    }

    return unique;
  }

  private void writeUnsigned(long value, borrow mut bytes output, long cursor) {
    long remaining = value;
    long outputByte = 0;
    while (outputByte < 4) limit 4 {
      setByte(output, cursor + outputByte, remaining % 256);
      remaining = remaining / 256;
      outputByte += 1;
    }

    assert(remaining == 0);
  }

  private long writeNames(
    borrow byteview archive,
    long unique,
    borrow mut words sorted,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes output,
    long outputStart
  ) {
    long extent = 4;
    long index = 0;
    while (index < unique) limit MAX_STRINGS {
      extent += 4 + lengths[sorted[index]];
      assert(extent < MAX_STRING_BYTES + 1);
      index += 1;
    }

    assert(extent < bufferLength(output) - outputStart + 1);
    writeUnsigned(unique, output, outputStart);
    long cursor = outputStart + 4;
    index = 0;
    while (index < unique) limit MAX_STRINGS {
      long row = sorted[index];
      long length = lengths[row];
      writeUnsigned(length, output, cursor);
      cursor += 4;

      long offset = 0;
      while (offset < length) limit MAX_NAME {
        setByte(output, cursor + offset, archive[starts[row] + offset]);
        offset += 1;
      }

      cursor += length;
      index += 1;
    }

    return extent;
  }

  /// Consumes one mark per source string. Only marked names enter the file.
  /// All input bytes must be valid, including names omitted from the link.
  public long emitSelectedStringSectionAt(
    borrow byteview archive,
    long archiveBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    words selected,
    borrow mut words finalStringRows,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(-1 < outputStart);
    assert(outputStart < bufferLength(output) + 1);
    assert(-1 < archiveBytes);
    assert(archiveBytes < bufferLength(archive) + 1);
    assert(0 < stringCount);
    assert(stringCount < MAX_STRINGS + 1);
    assert(bufferLength(stringStarts) == MAX_STRINGS);
    assert(bufferLength(stringLengths) == MAX_STRINGS);
    assert(bufferLength(selected) == stringCount);
    assert(bufferLength(finalStringRows) == MAX_STRINGS);

    region staging = new region(/* bytes= */ SORT_BYTES, /* allocations= */ 3);
    words sorted = allocate(staging, stringCount);
    words heads = allocate(staging, stringCount);
    words tails = allocate(staging, stringCount);
    cachePrefixes(
      archive,
      archiveBytes,
      stringCount,
      stringStarts,
      stringLengths,
      heads,
      tails
    );
    long unique = assignIds(
      archive,
      stringStarts,
      stringLengths,
      heads,
      tails,
      stringCount,
      sorted,
      selected
    );
    drop(tails);
    drop(heads);

    long extent = writeNames(
      archive,
      unique,
      sorted,
      stringStarts,
      stringLengths,
      output,
      outputStart
    );
    drop(sorted);
    drop(staging);

    long row = 0;
    while (row < stringCount) limit MAX_STRINGS {
      set(finalStringRows, row, selected[row]);
      row += 1;
    }

    drop(selected);
    return extent;
  }

  /// A standalone string section has no other products to select its names.
  public long emitLinkedStringSectionAt(
    borrow byteview archive,
    long archiveBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words finalStringRows,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(0 < stringCount);
    assert(stringCount < MAX_STRINGS + 1);
    region marks = new region(/* bytes= */ MARK_BYTES, /* allocations= */ 1);
    words selected = allocate(marks, stringCount);
    long row = 0;
    while (row < stringCount) limit MAX_STRINGS {
      set(selected, row, 1);
      row += 1;
    }

    long extent = emitSelectedStringSectionAt(
      archive,
      archiveBytes,
      stringCount,
      stringStarts,
      stringLengths,
      selected,
      finalStringRows,
      output,
      outputStart
    );
    drop(marks);
    return extent;
  }
}
