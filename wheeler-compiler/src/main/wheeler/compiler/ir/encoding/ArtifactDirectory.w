//! Shares the WHEELBC header, section windows and function descriptors.

module wheeler.compiler.artifact_directory;

import wheeler.compiler.encoding;
import wheeler.core.encoding.binary;

classical class ArtifactDirectory {
  /// A directory always follows the fixed header.
  public const long HEADER_BYTES = 40;
  /// Each directory row contains the kind, flags, extent and alignment.
  public const long DIRECTORY_BYTES = 32;
  /// Function descriptors contain ten unsigned four-byte fields.
  public const long DESCRIPTOR_BYTES = 40;
  /// The bootstrap linker assigns IDs to at most this many distinct names.
  public const long MAX_ARTIFACT_NAMES = 16384;
  private const long MAX_SECTIONS = 64;
  private const long MAGIC_LOW = 0x45454857;
  private const long MAGIC_HIGH = 0x0043424c;

  /// A missing optional section has start -1. A present empty section has length zero.
  public record Section(long start, long length) {}

  /// Function IDs and names are checked separately by the consumer.
  public record Descriptor(
    long flags,
    long forward,
    long forwardBytes,
    long inverse,
    long inverseBytes,
    long parameters,
    long locals,
    long firstType
  ) {}

  /// The caller checks the complete descriptor table before reading any row.
  public Descriptor readDescriptor(borrow byteview artifact, long start) {
    return new Descriptor(
      readUnsigned(artifact, start + 8, 4),
      readUnsigned(artifact, start + 12, 4),
      readUnsigned(artifact, start + 16, 4),
      readUnsigned(artifact, start + 20, 4),
      readUnsigned(artifact, start + 24, 4),
      readUnsigned(artifact, start + 28, 4),
      readUnsigned(artifact, start + 32, 4),
      readUnsigned(artifact, start + 36, 4)
    );
  }

  /// Subtract the start before adding a length from an untrusted artifact.
  public boolean artifactRange(long start, long length, long end) {
    if (start < 0) {
      return false;
    }

    if (length < 0) {
      return false;
    }

    if (end < start) {
      return false;
    }

    return !(end - start < length);
  }

  /// Writes the complete format 1.0 header and returns the first directory offset.
  public long writeArtifactHeader(borrow mut bytes output, long length, long count) {
    assert(0 < count);
    assert(count < MAX_SECTIONS + 1);
    assert(artifactRange(HEADER_BYTES, count * DIRECTORY_BYTES, length));
    assert(length < bufferLength(output) + 1);

    long cursor = writeUnsignedLittleEndian(output, 0, MAGIC_LOW, 4);
    cursor = writeUnsignedLittleEndian(output, cursor, MAGIC_HIGH, 4);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, /* width= */ 4);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, /* width= */ 4);
    cursor = writeUnsignedLittleEndian(output, cursor, length, 8);
    cursor = writeUnsignedLittleEndian(output, cursor, count, 4);
    cursor = writeUnsignedLittleEndian(output, cursor, DIRECTORY_BYTES, 4);
    return writeUnsignedLittleEndian(output, cursor, HEADER_BYTES, 8);
  }

  /// Checks format 1.0 framing. Each consumer selects its own section profile.
  public boolean validHeader(borrow byteview artifact, long length) {
    if (length < HEADER_BYTES) {
      return false;
    }

    if (bufferLength(artifact) < length) {
      return false;
    }

    // The magic is WHEELBC followed by a zero byte. Read both version
    // fields as one little-endian word and reject all reserved flags.
    if (readUnsigned(artifact, 0, 4) != MAGIC_LOW) {
      return false;
    }

    if (readUnsigned(artifact, 4, 4) != MAGIC_HIGH) {
      return false;
    }

    if (readUnsigned(artifact, 8, 4) != 1) {
      return false;
    }

    if (readUnsigned(artifact, 12, 4) != 0) {
      return false;
    }

    if (readSigned(artifact, 16) != length) {
      return false;
    }

    if (readUnsigned(artifact, 28, 4) != DIRECTORY_BYTES) {
      return false;
    }

    return readSigned(artifact, 32) == HEADER_BYTES;
  }

  /// Every required section has flag one, alignment eight and no reserved bits.
  public boolean validSectionHeader(borrow byteview artifact, long row, long kind) {
    if (readUnsigned(artifact, row, 4) != kind) {
      return false;
    }

    if (readUnsigned(artifact, row + 4, 4) != 1) {
      return false;
    }

    return readSigned(artifact, row + 24) == 8;
  }

  /// Reads a row in a directory whose extent the caller already checked.
  public Section sectionAt(borrow byteview artifact, long index) {
    long start = HEADER_BYTES + index * DIRECTORY_BYTES;
    return new Section(readSigned(artifact, start + 8), readSigned(artifact, start + 16));
  }

  /// A name ID identifies one spelling only if the directory is strictly
  /// sorted. The previous payload ends at this row's length field.
  public long artifactNameEnd(borrow byteview artifact, long cursor, long end, long previous) {
    if (end - cursor < 4) {
      return -1;
    }

    long length = readUnsigned(artifact, cursor, 4);
    long start = cursor + 4;
    if (length < 1) {
      return -1;
    }

    if (4096 < length) {
      return -1;
    }

    if (end - start < length) {
      return -1;
    }

    long offset = 0;
    while (offset < length) limit 4096 {
      long value = artifact[start + offset];
      if (value == 0) {
        return -1;
      }

      if (127 < value) {
        return -1;
      }

      offset += 1;
    }

    if (-1 < previous) {
      if (
        compareAsciiRanges(artifact, previous, cursor - previous, start, length) != -1
      ) {
        return -1;
      }
    }

    return start + length;
  }

  /// Publishes only the active prefix of each validated product column.
  /// The widest table has ten columns and the longest has 4,096 rows.
  public void publishArtifactColumns(
    words source,
    borrow mut words target,
    long stride,
    long count
  ) {
    long size = bufferLength(source);
    assert(bufferLength(target) == size);
    assert(0 < stride);
    assert(stride < 4097);
    assert(-1 < count);
    assert(count < stride + 1);
    assert(size % stride == 0);
    assert(size / stride < 11);

    long column = 0;
    while (column < size) limit 10 {
      long row = 0;
      while (row < count) limit 4096 {
        set(target, column + row, source[column + row]);
        row += 1;
      }

      column += stride;
    }

    drop(source);
  }

  /// Checks the complete structural directory, even after finding the requested
  /// section. The verifier also checks the final section set, padding and payloads.
  public Section artifactSection(
    borrow byteview artifact,
    long length,
    long minimumSections,
    long wanted
  ) {
    assert(validHeader(artifact, length));
    long count = readUnsigned(artifact, 24, 4);
    assert(0 < minimumSections);
    assert(minimumSections < count + 1);
    assert(count < MAX_SECTIONS + 1);
    long end = HEADER_BYTES + count * DIRECTORY_BYTES;
    assert(end < length + 1);

    Section selected = new Section(-1, 0);
    long previous = 0;
    long index = 0;
    while (index < count) limit MAX_SECTIONS {
      long row = HEADER_BYTES + index * DIRECTORY_BYTES;
      long kind = readUnsigned(artifact, row, 4);
      assert(previous < kind);
      assert(validSectionHeader(artifact, row, kind));

      Section current = sectionAt(artifact, index);
      assert(artifactRange(current.start, current.length, length));
      assert(current.start % 8 == 0);
      assert(end < current.start + 1);
      if (kind == wanted) {
        selected = current;
      }

      end = current.start + current.length;
      previous = kind;
      index += 1;
    }

    if (wanted != 10) {
      assert(-1 < selected.start);
    }

    return selected;
  }
}
