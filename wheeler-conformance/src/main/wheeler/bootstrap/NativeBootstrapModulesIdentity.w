//! Verifies and identifies a bounded canonical bootstrap module closure.

module wheeler.conformance.bootstrap.modules_identity;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.module_manifest;
import wheeler.crypto.content_identity;

classical class NativeBootstrapModulesIdentity {
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_EXTERNAL_MODULES = 64;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_MANIFEST_BYTES = 262144;
  private const long MODULE_COLUMN_ARENA_BYTES = 124160;

  state long moduleCount = 0;
  state long externalCount = 0;
  state long importCount = 0;
  state long published = 0;

  /// Publishes SHA-256 for up to 512 rooted modules and sixty-four externals.
  ///
  /// - Effects: Mutates fixture state and caller-owned identity output.
  entry void main(borrow byteview source, borrow mut bytes identity) {
    requireMetadata(bufferLength(source) < MAX_MANIFEST_BYTES + 1);
    requireMetadata(31 < bufferLength(identity));
    region arena = new region(/* bytes= */ MODULE_COLUMN_ARENA_BYTES, /* allocations= */ 13);
    bytes expected = allocateBytes(arena, /* length= */ 256);
    words externalStarts = allocate(arena, MAX_EXTERNAL_MODULES);
    words externalLengths = allocate(arena, MAX_EXTERNAL_MODULES);
    words moduleStarts = allocate(arena, MAX_LOCAL_MODULES);
    words moduleLengths = allocate(arena, MAX_LOCAL_MODULES);
    words sourceStarts = allocate(arena, MAX_LOCAL_MODULES);
    words sourceLengths = allocate(arena, MAX_LOCAL_MODULES);
    words identityStarts = allocate(arena, MAX_LOCAL_MODULES);
    words edgeOwners = allocate(arena, MAX_IMPORTS);
    words edgeStarts = allocate(arena, MAX_IMPORTS);
    words edgeLengths = allocate(arena, MAX_IMPORTS);
    words edgeTargets = allocate(arena, MAX_IMPORTS);
    words leafFirstOrder = allocate(arena, MAX_LOCAL_MODULES);

    BootstrapModuleManifestPlan plan = parseBootstrapModuleManifest(
      source,
      expected,
      externalStarts,
      externalLengths,
      moduleStarts,
      moduleLengths,
      sourceStarts,
      sourceLengths,
      identityStarts,
      edgeOwners,
      edgeStarts,
      edgeLengths,
      edgeTargets,
      leafFirstOrder
    );

    // Only the counts survive validation. Release the graph before the
    // identity writer claims space for its digest and three word buffers.
    drop(leafFirstOrder);
    drop(edgeTargets);
    drop(edgeLengths);
    drop(edgeStarts);
    drop(edgeOwners);
    drop(identityStarts);
    drop(sourceLengths);
    drop(sourceStarts);
    drop(moduleLengths);
    drop(moduleStarts);
    drop(externalLengths);
    drop(externalStarts);
    drop(expected);
    drop(arena);

    region hashing = new region(/* bytes= */ 1120, /* allocations= */ 4);
    publishSha256(source, identity, hashing);
    drop(hashing);

    moduleCount = plan.moduleCount;
    externalCount = plan.externalCount;
    importCount = plan.importCount;
    published = 1;
    setOutputLength(identity, 32);
  }
}
