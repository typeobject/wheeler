//! Emits one canonical root manifest from counted string and function products.

module wheeler.compiler.closure.linked_manifest_section;

import wheeler.compiler.artifact_directory;
import wheeler.core.encoding.binary;

classical class LinkedManifestSection {
  private const long MANIFEST_BYTES = 24;
  private const long MAX_FUNCTIONS = 4096;
  private const long MAX_MODULES = 512;
  private const long MAX_STRINGS = 16384;
  private const long UNSIGNED_WORD_LIMIT = 4294967296;

  /// Retains manifest facts without an artifact view. Entry -1 denotes no classical entry.
  /// Name and entry coordinates belong to the source module until final binding.
  public record ModuleManifestProduct(
    long nameString,
    long entryFunction,
    long maxHistory,
    long kind,
    long maxStepsLow,
    long maxStepsHigh
  ) {}

  private void requireManifestFields(ModuleManifestProduct manifest) {
    assert(-1 < manifest.nameString);
    assert(manifest.nameString < MAX_STRINGS);
    assert(-2 < manifest.entryFunction);
    assert(manifest.entryFunction < MAX_FUNCTIONS);
    assert(-1 < manifest.maxHistory);
    assert(manifest.maxHistory < UNSIGNED_WORD_LIMIT);
    assert(-1 < manifest.kind);
    assert(manifest.kind < 3);
    assert(-1 < manifest.maxStepsLow);
    assert(manifest.maxStepsLow < UNSIGNED_WORD_LIMIT);
    assert(-1 < manifest.maxStepsHigh);
    assert(manifest.maxStepsHigh < UNSIGNED_WORD_LIMIT);
  }

  private void writeUnsigned(borrow mut bytes output, long cursor, long width, long value) {
    assert(-1 < value);
    long remaining = value;
    long outputByte = 0;
    while (outputByte < width) limit 4 {
      setByte(output, cursor + outputByte, remaining % 256);
      remaining = remaining / 256;
      outputByte += 1;
    }

    assert(remaining == 0);
  }

  /// Copies a structurally indexed manifest into an immutable product before artifact release.
  /// Executable limits and entry semantics remain the artifact verifier's responsibility.
  public ModuleManifestProduct readCompiledModuleManifest(
    borrow byteview artifact,
    long artifactLength
  ) {
    Section section = artifactSection(artifact, artifactLength, /* minimumSections= */ 1, 1);
    assert(section.length == MANIFEST_BYTES);
    long start = section.start;
    long entry = readUnsigned(artifact, start + 4, 4);
    if (entry == UNSIGNED_WORD_LIMIT - 1) {
      entry = -1;
    }

    ModuleManifestProduct manifest = new ModuleManifestProduct(
      readUnsigned(artifact, start, 4),
      entry,
      readUnsigned(artifact, start + 8, 4),
      readUnsigned(artifact, start + 12, 4),
      readUnsigned(artifact, start + 16, 4),
      readUnsigned(artifact, start + 20, 4)
    );
    requireManifestFields(manifest);
    return manifest;
  }

  /// Writes all six manifest words after checking every field and the complete output window.
  /// Coordinates must already belong to the destination artifact. This encodes, not verifies.
  public long writeModuleManifestProduct(
    ModuleManifestProduct manifest,
    borrow mut bytes output,
    long outputStart
  ) {
    requireManifestFields(manifest);
    assert(-1 < outputStart);
    assert(outputStart < bufferLength(output) + 1);
    assert(MANIFEST_BYTES < bufferLength(output) - outputStart + 1);
    long entry = manifest.entryFunction;
    if (entry == -1) {
      entry = UNSIGNED_WORD_LIMIT - 1;
    }

    writeUnsigned(output, outputStart, 4, manifest.nameString);
    writeUnsigned(output, outputStart + 4, 4, entry);
    writeUnsigned(output, outputStart + 8, 4, manifest.maxHistory);
    writeUnsigned(output, outputStart + 12, 4, manifest.kind);
    writeUnsigned(output, outputStart + 16, 4, manifest.maxStepsLow);
    writeUnsigned(output, outputStart + 20, 4, manifest.maxStepsHigh);
    return MANIFEST_BYTES;
  }

  /// Binds a closed root manifest to final string and function IDs, then emits section type 1.
  public long emitLinkedManifestSection(
    ModuleManifestProduct manifest,
    long rootModule,
    long rootStringBase,
    long rootStringCount,
    long closureStringCount,
    borrow mut words finalStringRows,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    borrow mut bytes output,
    long outputStart
  ) {
    requireManifestFields(manifest);
    assert(-1 < rootModule);
    assert(rootModule < MAX_MODULES);
    assert(-1 < closureStringCount);
    assert(closureStringCount < MAX_STRINGS + 1);
    assert(-1 < rootStringBase);
    assert(rootStringBase < closureStringCount + 1);
    assert(-1 < rootStringCount);
    assert(rootStringCount < closureStringCount - rootStringBase + 1);
    assert(bufferLength(finalStringRows) == MAX_STRINGS);
    assert(bufferLength(moduleFirstFunctions) == MAX_MODULES);
    assert(bufferLength(moduleFunctionCounts) == MAX_MODULES);
    assert(manifest.nameString < rootStringCount);
    long closureName = rootStringBase + manifest.nameString;
    long finalName = finalStringRows[closureName];
    assert(-1 < finalName);
    assert(finalName < closureStringCount);
    long firstFunction = moduleFirstFunctions[rootModule];
    long functionCount = moduleFunctionCounts[rootModule];
    assert(-1 < firstFunction);
    assert(firstFunction < MAX_FUNCTIONS + 1);
    assert(-1 < functionCount);
    assert(functionCount < MAX_FUNCTIONS - firstFunction + 1);
    long finalEntry = -1;
    if (-1 < manifest.entryFunction) {
      assert(manifest.entryFunction < functionCount);
      finalEntry = firstFunction + manifest.entryFunction;
    }

    ModuleManifestProduct linked = new ModuleManifestProduct(
      finalName,
      finalEntry,
      manifest.maxHistory,
      manifest.kind,
      manifest.maxStepsLow,
      manifest.maxStepsHigh
    );
    return writeModuleManifestProduct(linked, output, outputStart);
  }
}
