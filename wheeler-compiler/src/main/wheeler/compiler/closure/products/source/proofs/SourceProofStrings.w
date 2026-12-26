//! Merges source proof names with the sorted names in a verified artifact.

module wheeler.compiler.closure.source_proof_strings;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.encoding;
import wheeler.core.encoding.binary;

classical class SourceProofStrings {
  /// A source-local table holds at most 256 distinct names.
  public const long MAX_SOURCE_PROOF_STRINGS = 256;
  /// The first column maps proof rows to IDs. The second stores their sorted order.
  public const long SOURCE_PROOF_STRING_ROWS = MAX_SOURCE_PROOFS * 2;
  private const long ORDER = MAX_SOURCE_PROOFS;
  private const long WORD_BYTES = 4;
  private const long MAX_NAME_BYTES = SOURCE_PROOF_NAMES / MAX_SOURCE_PROOFS;
  private const long ARTIFACT_BYTES = 32768;

  // Keep proofs in declaration order for the certificate table. Only the
  // string writer needs their names in lexical order. Insert a row at a
  // time so equal declarations fail even if both match an existing name.
  private void orderProofs(
    borrow byteview names,
    long count,
    borrow mut words proofs,
    borrow mut words ids
  ) {
    assert(bufferLength(proofs) == SOURCE_PROOF_ROWS);
    assert(bufferLength(ids) == SOURCE_PROOF_STRING_ROWS);
    assert(-1 < count);
    assert(count < MAX_SOURCE_PROOFS + 1);

    long row = 0;
    while (row < count) limit MAX_SOURCE_PROOFS {
      long start = proofs[row];
      long length = proofs[SOURCE_PROOF_LENGTH_ROW + row];
      assert(0 < length);
      assert(length < MAX_NAME_BYTES + 1);
      assert(artifactRange(start, length, bufferLength(names)));

      long rank = row;
      while (0 < rank) limit MAX_SOURCE_PROOFS {
        long previous = ids[ORDER + rank - 1];
        long comparison = compareSourceStringRanges(
          names,
          proofs[previous],
          proofs[SOURCE_PROOF_LENGTH_ROW + previous],
          names,
          start,
          length
        );
        assert(comparison != 0);
        if (comparison < 0) {
          break;
        }

        set(ids, ORDER + rank, previous);
        rank -= 1;
      }

      set(ids, ORDER + rank, row);
      row += 1;
    }
  }

  private long appendName(
    borrow byteview source,
    long start,
    long length,
    borrow mut bytes output,
    long cursor
  ) {
    assert(artifactRange(cursor, WORD_BYTES + length, bufferLength(output)));
    long first = writeUnsignedLittleEndian(output, cursor, length, WORD_BYTES);
    long offset = 0;
    while (offset < length) limit ARTIFACT_BYTES {
      setByte(output, first + offset, source[start + offset]);
      offset += 1;
    }

    return first + length;
  }

  /// Writes the union into private section storage. The verifier checked
  /// the original string order. Each old name and each proof gets one ID.
  public long mergeSourceProofStrings(
    borrow byteview artifact,
    Section strings,
    borrow byteview names,
    long proofCount,
    borrow mut words proofs,
    borrow mut words oldIds,
    borrow mut words proofIds,
    borrow mut bytes output,
    long start
  ) {
    assert(bufferLength(oldIds) == MAX_SOURCE_PROOF_STRINGS);
    orderProofs(names, proofCount, proofs, proofIds);

    assert(artifactRange(strings.start, strings.length, bufferLength(artifact)));
    assert(WORD_BYTES - 1 < strings.length);
    long count = readUnsigned(artifact, strings.start, WORD_BYTES);
    assert(0 < count);
    assert(count < MAX_SOURCE_PROOF_STRINGS + 1);
    long end = strings.start + strings.length;
    long cursor = strings.start + WORD_BYTES;
    long next = start + WORD_BYTES;
    long rank = 0;
    long id = 0;
    long old = 0;
    while (old < count) limit MAX_SOURCE_PROOF_STRINGS {
      assert(artifactRange(cursor, WORD_BYTES, end));
      long length = readUnsigned(artifact, cursor, WORD_BYTES);
      cursor += WORD_BYTES;
      assert(0 < length);
      assert(artifactRange(cursor, length, end));

      // Emit all earlier proof names. A tie consumes a proof and shares
      // the ID of the old name that we are about to write.
      while (rank < proofCount) limit MAX_SOURCE_PROOFS {
        long proof = proofIds[ORDER + rank];
        long offset = proofs[proof];
        long size = proofs[SOURCE_PROOF_LENGTH_ROW + proof];
        long comparison = compareSourceStringRanges(
          names,
          offset,
          size,
          artifact,
          cursor,
          length
        );
        if (0 < comparison) {
          break;
        }

        set(proofIds, proof, id);
        rank += 1;
        if (comparison == 0) {
          break;
        }

        next = appendName(names, offset, size, output, next);
        id += 1;
      }

      set(oldIds, old, id);
      next = appendName(artifact, cursor, length, output, next);
      cursor += length;
      old += 1;
      id += 1;
    }

    assert(cursor == end);
    assert(id + proofCount - rank < MAX_SOURCE_PROOF_STRINGS + 1);
    while (rank < proofCount) limit MAX_SOURCE_PROOFS {
      long last = proofIds[ORDER + rank];
      set(proofIds, last, id);
      next = appendName(
        names,
        proofs[last],
        proofs[SOURCE_PROOF_LENGTH_ROW + last],
        output,
        next
      );
      rank += 1;
      id += 1;
    }

    assert(writeUnsignedLittleEndian(output, start, id, WORD_BYTES) == start + WORD_BYTES);
    return next - start;
  }
}
