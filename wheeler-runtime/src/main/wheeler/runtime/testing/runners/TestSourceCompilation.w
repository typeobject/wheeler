//! Compiles the selected entry and its dependencies in separate source windows.

module wheeler.runtime.testing.runners.test_source_compilation;

import wheeler.compiler.driver;
import wheeler.runtime.testing.runners.test_entry_projection;
import wheeler.runtime.testing.runners.test_source_lowering;
import wheeler.runtime.testing.runners.test_source_plan;

classical class TestSourceCompilation {
  private const long MAX_COMPILED_SOURCES = 8;
  private const long MAX_PLAN_BYTES = 40960;
  private const long RANGE_BYTES = 2 * MAX_COMPILED_SOURCES * 8;
  private const long LOWERING_BYTES = RANGE_BYTES + MAX_LOWERED_ENTRY_BYTES + MAX_TEST_SOURCE_BYTES
    + MAX_PLAN_BYTES;
  private const long TEST_ARTIFACT_BYTES = 32768;

  /// Check the physical sources before replacing a selected test header.
  /// Removing a peer must never hide an oversized input.
  public boolean validCompilableSourcePlan(borrow byteview input, long start, long length) {
    long count = validatedSourceCount(input, start, length);
    if (count == 0) {
      return false;
    }

    if (MAX_COMPILED_SOURCES < count) {
      return false;
    }

    long row = 0;
    while (row < count) limit MAX_COMPILED_SOURCES {
      if (MAX_TEST_SOURCE_BYTES < validatedSourceLength(input, start, length, row)) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  // A plan can start inside the runner input or at byte zero of a private
  // copy. Use the same validated offsets for both loans.
  private void sourceRanges(
    borrow byteview input,
    long start,
    long length,
    long base,
    borrow mut words offsets,
    borrow mut words sizes
  ) {
    long row = 0;
    while (row < bufferLength(offsets)) limit MAX_COMPILED_SOURCES {
      long position = validatedSourceStart(input, start, length, row);
      set(offsets, row, base + position - start);
      set(sizes, row, validatedSourceLength(input, start, length, row));
      row += 1;
    }
  }

  private long compile(
    borrow byteview input,
    long root,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut bytes artifact
  ) {
    assert(bufferLength(artifact) == TEST_ARTIFACT_BYTES);
    Compilation result = compileSourceSet(input, root, offsets, sizes, artifact);
    assert(0 < result.length);
    assert(result.length < TEST_ARTIFACT_BYTES + 1);
    return result.length;
  }

  /// Only the selected root needs a new entry. Keep the other modules at
  /// their physical offsets and let the compiler bind each direct import.
  public long compileValidatedTest(
    borrow byteview input,
    long start,
    long length,
    long rootOrdinal,
    borrow byteview selectedName,
    long selectedNameStart,
    long selectedNameLength,
    long caseKind,
    long caseValue,
    borrow mut bytes artifact
  ) {
    assert(validCompilableSourcePlan(input, start, length));
    long count = validatedSourceCount(input, start, length);
    assert(-1 < rootOrdinal);
    assert(rootOrdinal < count);
    region arena = new region(/* bytes= */ LOWERING_BYTES, /* allocations= */ 5);
    words ranges = allocate(arena, ENTRY_PROJECTION_ROWS);
    EntryProjection projection = materializeTestEntryProjection(
      input,
      start,
      length,
      rootOrdinal,
      selectedName,
      selectedNameStart,
      selectedNameLength,
      ranges
    );

    long sourceLength = validatedSourceLength(input, start, length, rootOrdinal);
    long sourceStart = validatedSourceStart(input, start, length, rootOrdinal);
    long size = selectedEntrySourceLength(sourceLength, projection, caseKind, caseValue);
    assert(size < MAX_LOWERED_ENTRY_BYTES + 1);
    bytes entry = allocateBytes(arena, size);
    copySelectedEntrySource(
      input,
      sourceStart,
      sourceLength,
      projection,
      ranges,
      caseKind,
      caseValue,
      entry
    );
    drop(ranges);

    long entryLength = fitSelectedEntry(entry);
    words offsets = allocate(arena, count);
    words sizes = allocate(arena, count);
    long result = 0;
    if (count == 1) {
      set(sizes, 0, entryLength);
      result = compile(entry, rootOrdinal, offsets, sizes, artifact);
    } else {
      bytes sources = allocateBytes(arena, length + entryLength);
      sourceRanges(input, start, length, 0, offsets, sizes);
      long cursor = 0;
      while (cursor < length) limit MAX_PLAN_BYTES {
        setByte(sources, cursor, input[start + cursor]);
        cursor += 1;
      }

      set(offsets, rootOrdinal, length);
      set(sizes, rootOrdinal, entryLength);
      long offset = 0;
      while (offset < entryLength) limit MAX_TEST_SOURCE_BYTES {
        setByte(sources, length + offset, entry[offset]);
        offset += 1;
      }

      result = compile(sources, rootOrdinal, offsets, sizes, artifact);
      drop(sources);
    }

    drop(sizes);
    drop(offsets);
    drop(entry);
    drop(arena);
    return result;
  }

  /// An ordinary entry can use the original plan without a private copy.
  public long compileValidatedSourcePlan(
    borrow byteview input,
    long start,
    long length,
    long rootOrdinal,
    borrow mut bytes artifact
  ) {
    assert(validCompilableSourcePlan(input, start, length));
    long count = validatedSourceCount(input, start, length);
    region arena = new region(/* bytes= */ RANGE_BYTES, /* allocations= */ 2);
    words offsets = allocate(arena, count);
    words sizes = allocate(arena, count);
    sourceRanges(input, start, length, start, offsets, sizes);
    long result = compile(input, rootOrdinal, offsets, sizes, artifact);
    drop(sizes);
    drop(offsets);
    drop(arena);
    return result;
  }
}
