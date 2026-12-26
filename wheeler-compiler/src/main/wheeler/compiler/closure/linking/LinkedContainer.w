//! Assembles validated canonical sections into one aligned bytecode container.

module wheeler.compiler.closure.linked_container;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.encoding;
import wheeler.core.encoding.binary;

classical class LinkedContainer {
  private const long DIRECTORY_ROWS = 64;
  /// Bounds the complete aligned container, independently of backing-buffer capacity.
  public const long CANONICAL_CONTAINER_BYTE_LIMIT = 16777216;
  private const long MAX_SECTIONS = 10;

  private boolean allowedSectionType(long type) {
    if (0 < type) {
      if (type < 9) {
        return true;
      }
    }

    if (type == 10) {
      return true;
    }

    return type == 13;
  }

  private void validateSectionInputs(
    borrow byteview sections,
    long sectionBytes,
    long sectionCount,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths
  ) {
    assert(-1 < sectionBytes);
    assert(sectionBytes < bufferLength(sections) + 1);
    assert(5 < sectionCount);
    assert(sectionCount < MAX_SECTIONS + 1);
    assert(bufferLength(sectionTypes) == DIRECTORY_ROWS);
    assert(bufferLength(sectionStarts) == DIRECTORY_ROWS);
    assert(bufferLength(sectionLengths) == DIRECTORY_ROWS);
    long previousType = 0;
    long section = 0;
    while (section < sectionCount) limit MAX_SECTIONS {
      long type = sectionTypes[section];
      long start = sectionStarts[section];
      long length = sectionLengths[section];
      assert(previousType < type);
      assert(allowedSectionType(type));
      if (section < 6) {
        assert(type == section + 1);
      }

      assert(-1 < start);
      assert(-1 < length);
      assert(start < sectionBytes + 1);
      assert(length < sectionBytes - start + 1);
      if (type == 1) {
        assert(length == 24);
      }

      if (type == 2) {
        assert(3 < length);
      }

      if (type == 3) {
        assert(15 < length);
      }

      if (type == 4) {
        assert(3 < length);
      }

      if (type == 5) {
        assert(3 < length);
      }

      previousType = type;
      section += 1;
    }
  }

  /// Verifies canonical header, directory, alignment, and zero padding.
  public void verifyCanonicalContainer(
    borrow byteview artifact,
    long artifactLength,
    long expectedSectionCount,
    borrow mut words expectedTypes,
    borrow mut words expectedLengths
  ) {
    assert(validHeader(artifact, artifactLength));
    assert(5 < expectedSectionCount);
    assert(expectedSectionCount < MAX_SECTIONS + 1);
    assert(readUnsigned(artifact, 24, 4) == expectedSectionCount);
    assert(bufferLength(expectedTypes) == DIRECTORY_ROWS);
    assert(bufferLength(expectedLengths) == DIRECTORY_ROWS);

    long previousEnd = HEADER_BYTES + expectedSectionCount * DIRECTORY_BYTES;
    assert(previousEnd < artifactLength + 1);
    assert(artifactLength < CANONICAL_CONTAINER_BYTE_LIMIT + 1);
    long section = 0;
    while (section < expectedSectionCount) limit MAX_SECTIONS {
      long directory = HEADER_BYTES + section * DIRECTORY_BYTES;
      assert(validSectionHeader(artifact, directory, expectedTypes[section]));
      Section payload = sectionAt(artifact, section);
      assert(payload.length == expectedLengths[section]);
      assert(payload.start == align8(previousEnd));
      assert(artifactRange(payload.start, payload.length, artifactLength));

      long padding = previousEnd;
      while (padding < payload.start) limit 7 {
        assert(artifact[padding] == 0);
        padding += 1;
      }

      previousEnd = payload.start + payload.length;
      section += 1;
    }

    long finalLength = align8(previousEnd);
    assert(finalLength == artifactLength);
    long finalPadding = previousEnd;
    while (finalPadding < finalLength) limit 7 {
      assert(artifact[finalPadding] == 0);
      finalPadding += 1;
    }
  }

  /// Measures the aligned container after validating every section and complete byte extent.
  public long canonicalContainerLength(
    borrow byteview sections,
    long sectionBytes,
    long sectionCount,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths
  ) {
    validateSectionInputs(
      sections,
      sectionBytes,
      sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths
    );

    long cursor = HEADER_BYTES + sectionCount * DIRECTORY_BYTES;
    long section = 0;
    while (section < sectionCount) limit MAX_SECTIONS {
      cursor = align8(cursor);
      assert(sectionLengths[section] < CANONICAL_CONTAINER_BYTE_LIMIT - cursor + 1);
      cursor += sectionLengths[section];
      section += 1;
    }

    long artifactLength = align8(cursor);
    assert(artifactLength < CANONICAL_CONTAINER_BYTE_LIMIT + 1);
    return artifactLength;
  }

  /// Copies all sections only after validating every source range and final extent.
  public long emitCanonicalContainer(
    borrow byteview sections,
    long sectionBytes,
    long sectionCount,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes output
  ) {
    long artifactLength = canonicalContainerLength(
      sections,
      sectionBytes,
      sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths
    );
    assert(artifactLength < bufferLength(output) + 1);

    long outputByte = 0;
    while (outputByte < artifactLength) limit CANONICAL_CONTAINER_BYTE_LIMIT {
      setByte(output, outputByte, 0);
      outputByte += 1;
    }

    long directory = writeArtifactHeader(output, artifactLength, sectionCount);
    long cursor = directory + sectionCount * DIRECTORY_BYTES;
    long section = 0;
    while (section < sectionCount) limit MAX_SECTIONS {
      cursor = align8(cursor);
      directory = writeDirectoryEntry(
        output,
        directory,
        sectionTypes[section],
        cursor,
        sectionLengths[section]
      );

      long sectionByte = 0;
      while (sectionByte < sectionLengths[section]) limit CANONICAL_CONTAINER_BYTE_LIMIT {
        setByte(output, cursor + sectionByte, sections[sectionStarts[section] + sectionByte]);
        sectionByte += 1;
      }

      cursor += sectionLengths[section];
      section += 1;
    }

    verifyCanonicalContainer(
      output,
      artifactLength,
      sectionCount,
      sectionTypes,
      sectionLengths
    );
    return artifactLength;
  }
}
