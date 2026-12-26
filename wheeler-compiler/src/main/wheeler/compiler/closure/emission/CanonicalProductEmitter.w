//! Emits and publishes one canonical container from final counted semantic products.

module wheeler.compiler.closure.canonical_product_emitter;

import wheeler.compiler.closure.compiled_function_names;
import wheeler.compiler.closure.linked_aggregate_sections;
import wheeler.compiler.closure.linked_container;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.linked_proof_section;
import wheeler.compiler.closure.linked_string_section;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.verifier;

classical class CanonicalProductEmitter {
  /// Reports the unaligned section archive extent and canonical section count.
  public record CanonicalProductSections(long length, long sectionCount) {}

  // All sections except proofs use consecutive type IDs. Keep their
  // unaligned archive coordinates separate from the final file layout.
  private CanonicalProductSections directory(
    borrow mut words types,
    borrow mut words starts,
    borrow mut words lengths,
    long strings,
    long aggregates,
    long variants,
    long functions,
    long code,
    long proofs
  ) {
    set(lengths, 0, 24);
    set(lengths, 1, strings);
    set(lengths, 2, aggregates);
    set(lengths, 3, variants);
    set(lengths, 4, functions);
    set(lengths, 5, code);

    long count = 6;
    if (0 < proofs) {
      set(lengths, 6, proofs);
      count = 7;
    }

    long index = 0;
    long cursor = 0;
    while (index < count) limit 7 {
      long kind = index + 1;
      if (index == 6) {
        kind = 10;
      }

      set(types, index, kind);
      set(starts, index, cursor);
      cursor += lengths[index];
      index += 1;
    }

    return new CanonicalProductSections(cursor, count);
  }

  private void copyCode(borrow byteview code, long length, borrow mut bytes archive, long start) {
    assert(length < bufferLength(archive) - start + 1);
    long index = 0;
    while (index < length) limit MAX_LINKED_CODE_BYTES {
      setByte(archive, start + index, code[index]);
      index += 1;
    }
  }

  /// Writes final sections into a private archive. The caller can release
  /// the source artifacts after copying their last string, type, and code ranges.
  public CanonicalProductSections emitCanonicalProductSections(
    ModuleManifestProduct rootManifest,
    long rootModule,
    long rootStringBase,
    long rootStringCount,
    borrow byteview stringArchive,
    long stringArchiveBytes,
    long closureStringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words finalStringRows,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    long globalCount,
    borrow mut words globalRows,
    long aggregateCount,
    long caseCount,
    borrow mut words moduleStringBases,
    borrow mut words aggregateRows,
    borrow mut words caseRows,
    borrow mut words memberRows,
    borrow mut words finalDescriptorRows,
    long functionCount,
    borrow mut words closureFunctionRows,
    borrow mut words closureFunctionNameRows,
    borrow mut words finalFunctionNameIds,
    long linkedTypeCount,
    borrow mut words linkedTypes,
    borrow byteview linkedCode,
    long linkedCodeBytes,
    long proofCount,
    borrow mut words proofRows,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes sectionArchive
  ) {
    assert(-1 < linkedCodeBytes);
    assert(linkedCodeBytes < MAX_LINKED_CODE_BYTES + 1);
    assert(linkedCodeBytes < bufferLength(linkedCode) + 1);
    assert(23 < bufferLength(sectionArchive));

    long cursor = 24;
    long stringBytes = emitLinkedStringSectionAt(
      stringArchive,
      stringArchiveBytes,
      closureStringCount,
      stringStarts,
      stringLengths,
      finalStringRows,
      sectionArchive,
      cursor
    );
    cursor += stringBytes;

    resolveLinkedFunctionNameIds(
      functionCount,
      closureStringCount,
      closureFunctionNameRows,
      finalStringRows,
      finalFunctionNameIds
    );

    long manifestBytes = emitLinkedManifestSection(
      rootManifest,
      rootModule,
      rootStringBase,
      rootStringCount,
      closureStringCount,
      finalStringRows,
      moduleFirstFunctions,
      moduleFunctionCounts,
      sectionArchive,
      /* outputStart= */ 0
    );
    assert(manifestBytes == 24);

    long typeBytes = emitLinkedTypeSection(
      globalCount,
      globalRows,
      aggregateCount,
      closureStringCount,
      moduleStringBases,
      finalStringRows,
      aggregateRows,
      memberRows,
      finalDescriptorRows,
      sectionArchive,
      cursor
    );
    cursor += typeBytes;

    long variantBytes = emitLinkedVariantSection(
      aggregateCount,
      caseCount,
      closureStringCount,
      moduleStringBases,
      finalStringRows,
      aggregateRows,
      caseRows,
      memberRows,
      finalDescriptorRows,
      sectionArchive,
      cursor
    );
    cursor += variantBytes;

    long functionBytes = emitLinkedFunctionSectionAt(
      functionCount,
      closureFunctionRows,
      closureStringCount,
      finalFunctionNameIds,
      linkedTypeCount,
      linkedTypes,
      linkedCodeBytes,
      sectionArchive,
      cursor
    );
    cursor += functionBytes;

    copyCode(linkedCode, linkedCodeBytes, sectionArchive, cursor);
    cursor += linkedCodeBytes;

    long proofBytes = 0;
    if (0 < proofCount) {
      proofBytes = emitLinkedProofSection(
        proofCount,
        functionCount,
        closureStringCount,
        proofRows,
        finalStringRows,
        sectionArchive,
        cursor
      );
    }

    return directory(
      sectionTypes,
      sectionStarts,
      sectionLengths,
      stringBytes,
      typeBytes,
      variantBytes,
      functionBytes,
      linkedCodeBytes,
      proofBytes
    );
  }

  /// Both publication paths verify the same private bytes. The identity
  /// publisher hashes these bytes before changing either caller buffer.
  public bytes stageCanonicalProduct(
    borrow byteview sectionArchive,
    CanonicalProductSections sections,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut region staging,
    long length
  ) {
    bytes artifact = allocateBytes(staging, length);
    long emitted = emitCanonicalContainer(
      sectionArchive,
      sections.length,
      sections.sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      artifact
    );
    assert(emitted == length);
    assert(verifyLinkedArtifact(artifact, length) == 1);
    return artifact;
  }

  /// Assembles and semantically verifies private bytes before changing caller output.
  public long publishCanonicalProductContainer(
    borrow byteview sectionArchive,
    CanonicalProductSections sections,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes output
  ) {
    long artifactBytes = canonicalContainerLength(
      sectionArchive,
      sections.length,
      sections.sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths
    );
    assert(artifactBytes < bufferLength(output) + 1);

    region staging = new region(/* bytes= */ CANONICAL_CONTAINER_BYTE_LIMIT, /* allocations= */ 1);
    bytes stagedArtifact = stageCanonicalProduct(
      sectionArchive,
      sections,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      staging,
      artifactBytes
    );

    long outputByte = 0;
    while (outputByte < artifactBytes) limit CANONICAL_CONTAINER_BYTE_LIMIT {
      setByte(output, outputByte, stagedArtifact[outputByte]);
      outputByte += 1;
    }

    drop(stagedArtifact);
    drop(staging);
    return artifactBytes;
  }
}
