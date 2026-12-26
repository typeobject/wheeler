//! Decodes optional proof certificates into counted closure product rows.

module wheeler.compiler.closure.compiled_proof_products;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.core.encoding.binary;

classical class CompiledProofProducts {
  private const long MAX_MODULES = 512;
  private const long MAX_FUNCTIONS = 4096;
  private const long MAX_STRINGS = 16384;

  private void requireProofs(
    borrow byteview source,
    long start,
    long count,
    long strings,
    long functions
  ) {
    long index = 0;
    while (index < count) limit MAX_CLASSICAL_PROOFS {
      long row = start + index * CLASSICAL_PROOF_DESCRIPTOR_BYTES;
      assert(readUnsigned(source, row, PROOF_WORD_BYTES) == index);
      assert(readUnsigned(source, row + PROOF_WORD_BYTES, PROOF_WORD_BYTES) < strings);
      assert(readUnsigned(source, row + 3 * PROOF_WORD_BYTES, PROOF_WORD_BYTES) < functions);

      long rule = readUnsigned(source, row + 2 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long low = readUnsigned(source, row + 4 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long high = readUnsigned(source, row + 5 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      assert(classicalProofArgumentValid(rule, low, high));
      index += 1;
    }
  }

  /// Appends an optional certificate table after validating every local subject.
  public long appendCompiledProofProducts(
    borrow byteview artifact,
    long artifactLength,
    long moduleOwner,
    long moduleStringBase,
    long moduleStringCount,
    long firstFunction,
    long functionCount,
    long closureProofCount,
    borrow mut words proofRows
  ) {
    assert(-1 < moduleOwner);
    assert(moduleOwner < MAX_MODULES);
    assert(-1 < moduleStringBase);
    assert(-1 < moduleStringCount);
    assert(moduleStringCount < MAX_STRINGS - moduleStringBase + 1);
    assert(-1 < firstFunction);
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS - firstFunction + 1);
    assert(-1 < closureProofCount);
    assert(closureProofCount < MAX_CLASSICAL_PROOFS + 1);
    assert(bufferLength(proofRows) == CLASSICAL_PROOF_ROWS);

    Section proofs = artifactSection(artifact, artifactLength, /* minimumSections= */ 6, 10);
    if (proofs.start < 0) {
      return closureProofCount;
    }

    assert(PROOF_WORD_BYTES < proofs.length + 1);
    long count = readUnsigned(artifact, proofs.start, PROOF_WORD_BYTES);
    assert(0 < count);
    assert(count < MAX_CLASSICAL_PROOFS - closureProofCount + 1);
    assert(proofs.length == PROOF_WORD_BYTES + count * CLASSICAL_PROOF_DESCRIPTOR_BYTES);
    long start = proofs.start + PROOF_WORD_BYTES;
    requireProofs(artifact, start, count, moduleStringCount, functionCount);

    // All source words are immutable. Rebase only the string and subject.
    // The split argument words preserve every bit of the certificate.
    long index = 0;
    while (index < count) limit MAX_CLASSICAL_PROOFS {
      long row = start + index * CLASSICAL_PROOF_DESCRIPTOR_BYTES;
      long name = readUnsigned(artifact, row + PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long rule = readUnsigned(artifact, row + 2 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long subject = readUnsigned(artifact, row + 3 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long low = readUnsigned(artifact, row + 4 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);
      long high = readUnsigned(artifact, row + 5 * PROOF_WORD_BYTES, PROOF_WORD_BYTES);

      long target = closureProofCount + index;
      set(proofRows, target, moduleOwner);
      set(proofRows, PROOF_NAME_ROW + target, moduleStringBase + name);
      set(proofRows, PROOF_RULE_ROW + target, rule);
      set(proofRows, PROOF_SUBJECT_ROW + target, firstFunction + subject);
      set(proofRows, PROOF_ARGUMENT_LOW_ROW + target, low);
      set(proofRows, PROOF_ARGUMENT_HIGH_ROW + target, high);
      index += 1;
    }

    return closureProofCount + count;
  }
}
