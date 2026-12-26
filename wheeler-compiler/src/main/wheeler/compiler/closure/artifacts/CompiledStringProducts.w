//! Decodes canonical source-local string ranges into one counted closure table.

module wheeler.compiler.closure.compiled_string_products;

import wheeler.compiler.artifact_directory;
import wheeler.core.encoding.binary;

classical class CompiledStringProducts {
  private const long MAX_STRINGS = 16384;
  private const long MAX_NAME = 4096;
  private const long MAX_OFFSET = 9223372036854775807;

  /// Reports one source-local string window and the complete closure count.
  public record CompiledStringPlan(long firstString, long stringCount, long closureStringCount) {}

  private long hexDigit(long digit) {
    if (digit < 10) {
      return digit + 48;
    }

    return digit + 87;
  }

  // The verifier stubs occupy a sorted suffix named ~00 through ~3f. Check
  // the suffix as well as the live rows before discarding any of its names.
  private long sourceNameCount(borrow byteview artifact, Section strings) {
    assert(3 < strings.length);
    long count = readUnsigned(artifact, strings.start, 4);
    assert(0 < count);
    assert(count < MAX_STRINGS + 1);

    long end = strings.start + strings.length;
    long cursor = strings.start + 4;
    long previous = -1;
    long previousLength = 0;
    long stubs = 0;
    long index = 0;
    while (index < count) limit MAX_STRINGS {
      assert(3 < end - cursor);
      long length = readUnsigned(artifact, cursor, 4);
      cursor += 4;
      assert(0 < length);
      assert(length < MAX_NAME + 1);
      assert(length < end - cursor + 1);

      long offset = 0;
      while (offset < length) limit MAX_NAME {
        long value = artifact[cursor + offset];
        assert(0 < value);
        assert(value < 128);
        offset += 1;
      }

      if (-1 < previous) {
        assert(compareAsciiRanges(artifact, previous, previousLength, cursor, length) < 0);
      }

      if (artifact[cursor] == 126) {
        assert(length == 3);
        assert(stubs < 64);
        assert(artifact[cursor + 1] == hexDigit(stubs / 16));
        assert(artifact[cursor + 2] == hexDigit(stubs % 16));
        stubs += 1;
      } else {
        assert(stubs == 0);
      }

      previous = cursor;
      previousLength = length;
      cursor += length;
      index += 1;
    }

    assert(cursor == end);
    assert(stubs < count);
    return count - stubs;
  }

  /// Appends the checked source names. The second walk reads only lengths,
  /// so publication needs no private copy of the two offset columns.
  public CompiledStringPlan appendCompiledStringProducts(
    borrow byteview artifact,
    long artifactLength,
    long artifactBase,
    long artifactRank,
    long closureStringCount,
    borrow mut words stringArtifactRanks,
    borrow mut words stringStarts,
    borrow mut words stringLengths
  ) {
    assert(-1 < artifactBase);
    assert(-1 < artifactRank);
    assert(artifactRank < 512);
    assert(-1 < closureStringCount);
    assert(closureStringCount < MAX_STRINGS + 1);
    assert(bufferLength(stringArtifactRanks) == MAX_STRINGS);
    assert(bufferLength(stringStarts) == MAX_STRINGS);
    assert(bufferLength(stringLengths) == MAX_STRINGS);

    Section strings = artifactSection(artifact, artifactLength, /* minimumSections= */ 1, 2);
    assert(artifactBase < MAX_OFFSET - artifactLength + 1);
    long count = sourceNameCount(artifact, strings);
    assert(count < MAX_STRINGS - closureStringCount + 1);

    long cursor = strings.start + 4;
    long index = 0;
    while (index < count) limit MAX_STRINGS {
      long length = readUnsigned(artifact, cursor, 4);
      cursor += 4;
      long row = closureStringCount + index;
      set(stringArtifactRanks, row, artifactRank);
      set(stringStarts, row, artifactBase + cursor);
      set(stringLengths, row, length);
      cursor += length;
      index += 1;
    }

    return new CompiledStringPlan(closureStringCount, count, closureStringCount + count);
  }
}
