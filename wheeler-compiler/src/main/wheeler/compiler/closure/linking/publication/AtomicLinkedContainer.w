//! Publishes a verified linked container and identity under one copy boundary.

module wheeler.compiler.closure.atomic_linked_container;

import wheeler.compiler.closure.canonical_product_emitter;
import wheeler.compiler.closure.linked_container;
import wheeler.crypto.sha256;

classical class AtomicLinkedContainer {
  private const long IDENTITY_BYTES = 32;
  private const long SECTION_ROWS = 64;

  /// Reports one completely staged canonical container.
  public record AtomicLinkedContainerPlan(long length, long sectionCount) {}

  /// Assembles, verifies, hashes, and publishes all linked bytes atomically.
  public AtomicLinkedContainerPlan publishAtomicLinkedContainer(
    borrow byteview sections,
    long sectionBytes,
    long sectionCount,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    assert(bufferLength(sectionTypes) == SECTION_ROWS);
    assert(bufferLength(sectionStarts) == SECTION_ROWS);
    assert(bufferLength(sectionLengths) == SECTION_ROWS);
    assert(0 < bufferLength(output));
    assert(bufferLength(output) < CANONICAL_CONTAINER_BYTE_LIMIT + 1);
    assert(bufferLength(identity) == IDENTITY_BYTES);

    long length = canonicalContainerLength(
      sections,
      sectionBytes,
      sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths
    );
    assert(length < bufferLength(output) + 1);

    region containerArena = new region(
      /* bytes= */ CANONICAL_CONTAINER_BYTE_LIMIT,
      /* allocations= */ 1
    );
    CanonicalProductSections plan = new CanonicalProductSections(sectionBytes, sectionCount);
    bytes stagedContainer = stageCanonicalProduct(
      sections,
      plan,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      containerArena,
      length
    );

    region hashArena = new region(/* bytes= */ 1200, /* allocations= */ 3);
    region identityArena = new region(/* bytes= */ IDENTITY_BYTES, /* allocations= */ 1);
    bytes stagedIdentity = allocateBytes(identityArena, IDENTITY_BYTES);
    hashSha256Range(stagedContainer, /* start= */ 0, length, stagedIdentity, hashArena);

    // No caller byte changes until the complete artifact and digest agree.
    long containerByte = 0;
    while (containerByte < length) limit CANONICAL_CONTAINER_BYTE_LIMIT {
      setByte(output, containerByte, stagedContainer[containerByte]);
      containerByte += 1;
    }

    long identityByte = 0;
    while (identityByte < IDENTITY_BYTES) limit IDENTITY_BYTES {
      setByte(identity, identityByte, stagedIdentity[identityByte]);
      identityByte += 1;
    }

    drop(stagedIdentity);
    drop(identityArena);
    drop(hashArena);
    drop(stagedContainer);
    drop(containerArena);
    return new AtomicLinkedContainerPlan(length, sectionCount);
  }
}
