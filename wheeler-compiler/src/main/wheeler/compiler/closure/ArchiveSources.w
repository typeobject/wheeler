//! Indexes validated source entries in one canonical package archive.

module wheeler.compiler.closure.archive_sources;

import wheeler.core.encoding.binary;
import wheeler.crypto.sha256;

classical class ArchiveSources {
  private const long ARCHIVE_DIGEST_BYTES = 32;
  private const long ARCHIVE_HASH_ARENA_BYTES = 600000;
  private const long ARCHIVE_INDEX_ARENA_BYTES = 32840;
  private const long ENTRY_COUNT_LIMIT = 1025;
  private const long ENTRY_HEADER_BYTES = 12;
  private const long MAX_ARCHIVE_BYTES = 16777216;
  private const long MAX_ARCHIVE_ENTRIES = 1024;
  private const long MAX_MANIFEST_BYTES = 262144;
  private const long MAX_PATH_BYTES = 4096;

  /// Carries immutable bounds for one validated archive source index.
  public record ArchiveSourceIndex(
    long manifestStart,
    long manifestLength,
    long entryCount,
    long payloadLength
  ) {}

  /// Defines the closed archive-index result cases.
  public variant ArchiveSourceIndexResult {
    case Value(ArchiveSourceIndex index);
    case Error(long offset);
  }

  private boolean archiveMagicValid(borrow byteview source) {
    if (source[0] == 87) {
      if (source[1] == 80) {
        if (source[2] == 75) {
          if (source[3] == 71) {
            if (source[4] == 0) {
              if (source[5] == 0) {
                if (source[6] == 0) {
                  return source[7] == 1;
                }
              }
            }
          }
        }
      }
    }

    return false;
  }

  private boolean digestMatches(
    borrow byteview source,
    long sourceStart,
    long sourceLength,
    long digestStart,
    borrow mut bytes digest,
    borrow mut region arena
  ) {
    hashSha256Range(source, sourceStart, sourceLength, digest, arena);
    long cursor = 0;
    while (cursor < ARCHIVE_DIGEST_BYTES) limit ARCHIVE_DIGEST_BYTES {
      if (digest[cursor] == source[digestStart + cursor]) {} else {
        return false;
      }

      cursor += 1;
    }

    return true;
  }

  private boolean pathCharacter(long value) {
    if (44 < value) {
      if (value < 58) {
        return value != 47;
      }
    }

    if (64 < value) {
      if (value < 91) {
        return true;
      }
    }

    if (96 < value) {
      if (value < 123) {
        return true;
      }
    }

    return value == 95;
  }

  private boolean canonicalPath(borrow byteview source, long start, long length) {
    if (0 < length) {} else {
      return false;
    }

    if (length < MAX_PATH_BYTES + 1) {} else {
      return false;
    }

    long segmentLength = 0;
    boolean segmentDots = true;
    long cursor = 0;
    while (cursor < length) limit MAX_PATH_BYTES {
      long value = source[start + cursor];
      if (value == 47) {
        if (0 < segmentLength) {} else {
          return false;
        }

        if (segmentDots) {
          if (segmentLength < 3) {
            return false;
          }
        }

        segmentLength = 0;
        segmentDots = true;
      } else {
        if (pathCharacter(value)) {} else {
          return false;
        }

        if (value == 46) {} else {
          segmentDots = false;
        }

        segmentLength += 1;
      }

      cursor += 1;
    }

    if (0 < segmentLength) {} else {
      return false;
    }

    if (segmentDots) {
      return 2 < segmentLength;
    }

    return true;
  }

  private boolean columnsValid(
    borrow mut words pathStarts,
    borrow mut words pathLengths,
    borrow mut words dataStarts,
    borrow mut words dataLengths
  ) {
    if (bufferLength(pathStarts) == MAX_ARCHIVE_ENTRIES) {} else {
      return false;
    }

    if (bufferLength(pathLengths) == MAX_ARCHIVE_ENTRIES) {} else {
      return false;
    }

    if (bufferLength(dataStarts) == MAX_ARCHIVE_ENTRIES) {} else {
      return false;
    }

    return bufferLength(dataLengths) == MAX_ARCHIVE_ENTRIES;
  }

  // The package header stores the length as an unsigned 64-bit value.
  // Reject the high word before reading the low word into a signed local.
  private long dataLengthError(borrow byteview source, long offset) {
    long index = 8;
    while (4 < index) limit 4 {
      index -= 1;
      if (source[offset + index] != 0) {
        return offset + index;
      }
    }

    return -1;
  }

  private long indexEntries(
    borrow byteview source,
    ArchiveSourceIndex index,
    borrow mut bytes digest,
    borrow mut region arena,
    borrow mut words pathStarts,
    borrow mut words pathLengths,
    borrow mut words dataStarts,
    borrow mut words dataLengths
  ) {
    long end = index.payloadLength;
    if (digestMatches(source, 0, end, end, digest, arena) == false) {
      return end;
    }

    long cursor = index.manifestStart + index.manifestLength;
    long entry = 0;
    while (entry < index.entryCount) limit MAX_ARCHIVE_ENTRIES {
      if (end - ENTRY_HEADER_BYTES < cursor) {
        return cursor;
      }

      long pathLength = readUnsigned(source, cursor, 4);
      if (pathLength == 0) {
        return cursor;
      }

      if (MAX_PATH_BYTES < pathLength) {
        return cursor;
      }

      long error = dataLengthError(source, cursor + 4);
      if (-1 < error) {
        return error;
      }

      long dataLength = readUnsigned(source, cursor + 4, 4);
      if (MAX_ARCHIVE_BYTES < dataLength) {
        return cursor + 4;
      }

      // Check both ranges before examining the first path byte. Strict
      // ordering makes each path unique across the entire archive.
      long pathStart = cursor + ENTRY_HEADER_BYTES;
      long dataStart = pathStart + pathLength + ARCHIVE_DIGEST_BYTES;
      if (end - dataLength < dataStart) {
        return cursor;
      }

      if (canonicalPath(source, pathStart, pathLength) == false) {
        return pathStart;
      }

      if (0 < entry) {
        long order = compareAsciiRanges(
          source,
          pathStarts[entry - 1],
          pathLengths[entry - 1],
          pathStart,
          pathLength
        );
        if (-1 < order) {
          return pathStart;
        }
      }

      long identity = pathStart + pathLength;
      if (
        digestMatches(source, dataStart, dataLength, identity, digest, arena) == false
      ) {
        return identity;
      }

      set(pathStarts, entry, pathStart);
      set(pathLengths, entry, pathLength);
      set(dataStarts, entry, dataStart);
      set(dataLengths, entry, dataLength);
      cursor = dataStart + dataLength;
      entry += 1;
    }

    if (cursor != end) {
      return cursor;
    }

    return -1;
  }

  /// Validates one archive completely before publishing exact source-entry offsets.
  public ArchiveSourceIndexResult indexArchiveSources(
    borrow byteview source,
    borrow mut words pathStarts,
    borrow mut words pathLengths,
    borrow mut words dataStarts,
    borrow mut words dataLengths
  ) {
    long fileLength = bufferLength(source);
    if (63 < fileLength) {} else {
      return new ArchiveSourceIndexResult.Error(0);
    }

    if (fileLength < MAX_ARCHIVE_BYTES + 1) {} else {
      return new ArchiveSourceIndexResult.Error(MAX_ARCHIVE_BYTES);
    }

    if (columnsValid(pathStarts, pathLengths, dataStarts, dataLengths)) {} else {
      return new ArchiveSourceIndexResult.Error(0);
    }

    if (archiveMagicValid(source)) {} else {
      return new ArchiveSourceIndexResult.Error(0);
    }

    long manifestLength = readUnsigned(source, 8, 4);
    long entryCount = readUnsigned(source, 12, 4);
    if (0 < manifestLength) {} else {
      return new ArchiveSourceIndexResult.Error(8);
    }

    if (manifestLength < MAX_MANIFEST_BYTES + 1) {} else {
      return new ArchiveSourceIndexResult.Error(8);
    }

    if (0 < entryCount) {} else {
      return new ArchiveSourceIndexResult.Error(12);
    }

    if (entryCount < ENTRY_COUNT_LIMIT) {} else {
      return new ArchiveSourceIndexResult.Error(12);
    }

    long payloadLength = fileLength - ARCHIVE_DIGEST_BYTES;
    long cursor = 16 + manifestLength;
    if (cursor < payloadLength) {} else {
      return new ArchiveSourceIndexResult.Error(16);
    }

    region indexArena = new region(/* bytes= */ ARCHIVE_INDEX_ARENA_BYTES, /* allocations= */ 4);
    words scratchPathStarts = allocate(indexArena, MAX_ARCHIVE_ENTRIES);
    words scratchPathLengths = allocate(indexArena, MAX_ARCHIVE_ENTRIES);
    words scratchDataStarts = allocate(indexArena, MAX_ARCHIVE_ENTRIES);
    words scratchDataLengths = allocate(indexArena, MAX_ARCHIVE_ENTRIES);
    region hashArena = new region(/* bytes= */ ARCHIVE_HASH_ARENA_BYTES, /* allocations= */ 1540);
    bytes digest = allocateBytes(hashArena, ARCHIVE_DIGEST_BYTES);
    ArchiveSourceIndex index = new ArchiveSourceIndex(
      16,
      manifestLength,
      entryCount,
      payloadLength
    );
    long errorOffset = indexEntries(
      source,
      index,
      digest,
      hashArena,
      scratchPathStarts,
      scratchPathLengths,
      scratchDataStarts,
      scratchDataLengths
    );
    if (errorOffset < 0) {
      long publish = 0;
      while (publish < entryCount) limit MAX_ARCHIVE_ENTRIES {
        set(pathStarts, publish, scratchPathStarts[publish]);
        set(pathLengths, publish, scratchPathLengths[publish]);
        set(dataStarts, publish, scratchDataStarts[publish]);
        set(dataLengths, publish, scratchDataLengths[publish]);
        publish += 1;
      }
    }

    drop(digest);
    drop(hashArena);
    drop(scratchDataLengths);
    drop(scratchDataStarts);
    drop(scratchPathLengths);
    drop(scratchPathStarts);
    drop(indexArena);

    if (errorOffset < 0) {
      return new ArchiveSourceIndexResult.Value(index);
    }

    return new ArchiveSourceIndexResult.Error(errorOffset);
  }
}
