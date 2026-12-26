//! Opens a compiler package and its rooted module manifest for counted compilation.

module wheeler.compiler.closure.compiler_inputs;

import wheeler.compiler.closure.archive_module_sources;
import wheeler.compiler.closure.archive_sources;
import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.module_manifest;
import wheeler.compiler.closure.package_target;
import wheeler.compiler.closure.plan;
import wheeler.core.encoding.binary;

classical class CompilerInputs {
  private const long MAX_ARCHIVE_BYTES = 16777216;
  private const long MAX_MANIFEST_BYTES = 262144;
  private const long MAX_ARCHIVE_ENTRIES = 1024;
  private const long MAX_MODULES = 512;
  private const long MAX_EXTERNALS = 64;
  private const long MAX_IMPORTS = 3072;
  private const long SCRATCH_BYTES = (
    4 * MAX_ARCHIVE_ENTRIES + 2 * MAX_EXTERNALS + 5 * MAX_MODULES + 3 * MAX_IMPORTS
  ) * 8 + 256;

  /// Holds the archive and manifest after the host length word is removed.
  public const long COMPILER_INPUT_BYTES = MAX_ARCHIVE_BYTES + MAX_MANIFEST_BYTES;

  /// Holds the two payload sizes after checking the complete binary input.
  public record CompilerInputFrame(long archiveLength, long manifestLength) {}

  /// Keeps the selected package target and root entry alongside the closure.
  public record CompilerInputPlan(
    CountedClosurePlan closure,
    long archiveEntryCount,
    long rootEntry,
    long compilerTarget
  ) {}

  /// Reports the failing archive offset when package or target validation fails.
  public variant CompilerInputResult {
    case Value(CompilerInputPlan plan);
    case Error(long offset);
  }

  /// The host prefixes the WPK with its four-byte length. The remaining
  /// bytes are exactly the module manifest, with no padding or terminator.
  public CompilerInputFrame compilerInputFrame(borrow byteview source) {
    long length = bufferLength(source);
    requireMetadata(4 < length);
    long archive = readUnsigned(source, 0, 4);
    requireMetadata(0 < archive);
    requireMetadata(archive < MAX_ARCHIVE_BYTES + 1);
    long manifest = length - 4 - archive;
    requireMetadata(0 < manifest);
    requireMetadata(manifest < MAX_MANIFEST_BYTES + 1);
    return new CompilerInputFrame(archive, manifest);
  }

  /// Keeps both sets of offsets relative to the same bytes used for identity checks.
  public void copyCompilerInputs(
    borrow byteview source,
    borrow mut bytes archive,
    borrow mut bytes manifest
  ) {
    CompilerInputFrame frame = compilerInputFrame(source);
    requireMetadata(bufferLength(archive) == frame.archiveLength);
    requireMetadata(bufferLength(manifest) == frame.manifestLength);

    long cursor = 0;
    while (cursor < frame.archiveLength) limit MAX_ARCHIVE_BYTES {
      setByte(archive, cursor, source[cursor + 4]);
      cursor += 1;
    }

    cursor = 0;
    while (cursor < frame.manifestLength) limit MAX_MANIFEST_BYTES {
      setByte(manifest, cursor, source[frame.archiveLength + cursor + 4]);
      cursor += 1;
    }
  }

  private CompilerInputResult bindInputs(
    borrow byteview archive,
    ArchiveSourceIndex index,
    borrow byteview manifest,
    borrow mut words pathStarts,
    borrow mut words pathLengths,
    borrow mut words dataStarts,
    borrow mut words dataLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words identityStarts,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths,
    borrow mut words edgeTargets,
    borrow mut words entries,
    borrow mut words archiveStarts,
    borrow mut words archiveLengths,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words ranks,
    borrow mut words order,
    borrow mut words executable,
    BootstrapModuleManifestPlan graph
  ) {
    CompilerToolTargetResult selected = validateCompilerToolTarget(
      archive,
      index,
      manifest,
      graph,
      moduleStarts,
      moduleLengths,
      sourceStarts,
      sourceLengths
    );
    long target = -1;
    match (selected) {
      case CompilerToolTargetResult.Value(CompilerToolTarget tool) {
        target = tool.target;
      }
      case CompilerToolTargetResult.Error(long offset) {
        return new CompilerInputResult.Error(offset);
      }
    }

    // Paths and digests establish which bytes belong to each module.
    // Only the source header can confirm its name and ordered imports.
    ArchiveModuleSourcePlan joined = joinArchiveModuleSources(
      archive,
      index,
      pathStarts,
      pathLengths,
      dataStarts,
      dataLengths,
      manifest,
      graph,
      sourceStarts,
      sourceLengths,
      identityStarts,
      entries
    );
    CountedClosurePlan closure = planClosureStructure(
      archive,
      graph,
      edgeOwners,
      entries,
      dataStarts,
      dataLengths,
      archiveStarts,
      archiveLengths,
      firstImports,
      directCounts,
      ranks
    );
    classifyClosureExecutableOwners(
      archive,
      manifest,
      closure,
      moduleStarts,
      moduleLengths,
      archiveStarts,
      archiveLengths,
      edgeOwners,
      edgeStarts,
      edgeLengths,
      executable
    );

    CompilerInputPlan result = new CompilerInputPlan(
      closure,
      joined.archiveEntryCount,
      entries[joined.rootModule],
      target
    );
    return new CompilerInputResult.Value(result);
  }

  /// Opens the complete compiler closure before any source product can escape.
  /// Callers keep the columns private and consume them only on success.
  public CompilerInputResult openCompilerInputs(
    borrow byteview archive,
    borrow byteview manifest,
    borrow mut words identityStarts,
    borrow mut words edgeTargets,
    borrow mut words archiveStarts,
    borrow mut words archiveLengths,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words ranks,
    borrow mut words order,
    borrow mut words executable
  ) {
    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 15);
    words pathStarts = allocate(scratch, MAX_ARCHIVE_ENTRIES);
    words pathLengths = allocate(scratch, MAX_ARCHIVE_ENTRIES);
    words dataStarts = allocate(scratch, MAX_ARCHIVE_ENTRIES);
    words dataLengths = allocate(scratch, MAX_ARCHIVE_ENTRIES);
    words externalStarts = allocate(scratch, MAX_EXTERNALS);
    words externalLengths = allocate(scratch, MAX_EXTERNALS);
    words moduleStarts = allocate(scratch, MAX_MODULES);
    words moduleLengths = allocate(scratch, MAX_MODULES);
    words sourceStarts = allocate(scratch, MAX_MODULES);
    words sourceLengths = allocate(scratch, MAX_MODULES);
    words edgeOwners = allocate(scratch, MAX_IMPORTS);
    words edgeStarts = allocate(scratch, MAX_IMPORTS);
    words edgeLengths = allocate(scratch, MAX_IMPORTS);
    words entries = allocate(scratch, MAX_MODULES);
    bytes expected = allocateBytes(scratch, 256);

    ArchiveSourceIndexResult indexed = indexArchiveSources(
      archive,
      pathStarts,
      pathLengths,
      dataStarts,
      dataLengths
    );
    CompilerInputResult result = new CompilerInputResult.Error(0);
    match (indexed) {
      case ArchiveSourceIndexResult.Value(ArchiveSourceIndex index) {
        BootstrapModuleManifestPlan graph = parseBootstrapModuleManifest(
          manifest,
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
          order
        );
        result = bindInputs(
          archive,
          index,
          manifest,
          pathStarts,
          pathLengths,
          dataStarts,
          dataLengths,
          moduleStarts,
          moduleLengths,
          sourceStarts,
          sourceLengths,
          identityStarts,
          edgeOwners,
          edgeStarts,
          edgeLengths,
          edgeTargets,
          entries,
          archiveStarts,
          archiveLengths,
          firstImports,
          directCounts,
          ranks,
          order,
          executable,
          graph
        );
      }
      case ArchiveSourceIndexResult.Error(long offset) {
        result = new CompilerInputResult.Error(offset);
      }
    }

    drop(expected);
    drop(entries);
    drop(edgeLengths);
    drop(edgeStarts);
    drop(edgeOwners);
    drop(sourceLengths);
    drop(sourceStarts);
    drop(moduleLengths);
    drop(moduleStarts);
    drop(externalLengths);
    drop(externalStarts);
    drop(dataLengths);
    drop(dataStarts);
    drop(pathLengths);
    drop(pathStarts);
    drop(scratch);
    return result;
  }
}
