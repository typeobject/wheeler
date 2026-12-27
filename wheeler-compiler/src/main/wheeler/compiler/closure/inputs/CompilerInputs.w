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
  /// Each WPK must fit the archive index, including the file checksum.
  public const long MAX_ARCHIVE_BYTES = 16777216;
  /// Each graph must fit the parser's input window.
  public const long MAX_MANIFEST_BYTES = 262144;
  /// Bit 31 of the tool WPK length selects packed classical frames.
  public const long PACKED_FRAMES = 2147483648;
  private const long MAX_ARCHIVE_ENTRIES = 1024;
  private const long MAX_MODULES = 512;
  private const long MAX_EXTERNALS = 64;
  private const long MAX_IMPORTS = 3072;
  private const long SCRATCH_BYTES = (
    4 * MAX_ARCHIVE_ENTRIES + 2 * MAX_EXTERNALS + 5 * MAX_MODULES + 3 * MAX_IMPORTS
  ) * 8 + 256;

  /// Holds the archive and manifest after the host length word is removed.
  public const long COMPILER_INPUT_BYTES = MAX_ARCHIVE_BYTES + MAX_MANIFEST_BYTES;

  /// Each name has a start and length. External names follow local names.
  public const long INPUT_NAME_ROWS = MAX_MODULES + MAX_EXTERNALS;

  /// Holds the two payload sizes after checking the complete binary input.
  public record CompilerInputFrame(long archiveLength, long manifestLength) {}

  /// The selector and graph refer to distinct windows in one host input.
  public record PackageWindow(
    long start,
    long length,
    long graphStart,
    long graphLength,
    boolean library
  ) {}

  /// Keeps the selected package target and root entry alongside the closure.
  public record CompilerInputPlan(
    CountedClosurePlan closure,
    long archiveEntryCount,
    long rootEntry,
    long compilerTarget,
    PackageRelease release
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
    long archive = readUnsigned(source, 0, 4) % PACKED_FRAMES;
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
    boolean library,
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
    PackageSelection selected = validatePackageTarget(
      library,
      archive,
      index,
      pathStarts,
      pathLengths,
      manifest,
      graph,
      moduleStarts,
      moduleLengths,
      sourceStarts,
      sourceLengths
    );
    long target = -1;
    PackageRelease release = new PackageRelease(0, 0, 0, 0);
    match (selected) {
      case PackageSelection.Value(long ordinal, PackageRelease selectedRelease) {
        target = ordinal;
        release = selectedRelease;
      }
      case PackageSelection.Error(long offset) {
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
      target,
      release
    );
    return new CompilerInputResult.Value(result);
  }

  // Once the temporary graph copy is gone, identities and names must still
  // refer to the same bytes in the input. Leave the archive offsets alone.
  private void recordNames(
    BootstrapModuleManifestPlan graph,
    long base,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words externalStarts,
    borrow mut words externalLengths,
    borrow mut words identities,
    borrow mut words names,
    borrow mut words sizes
  ) {
    long row = 0;
    while (row < graph.moduleCount) limit MAX_MODULES {
      set(identities, row, base + identities[row]);
      set(names, row, base + moduleStarts[row]);
      set(sizes, row, moduleLengths[row]);
      row += 1;
    }

    row = 0;
    while (row < graph.externalCount) limit MAX_EXTERNALS {
      set(names, MAX_MODULES + row, base + externalStarts[row]);
      set(sizes, MAX_MODULES + row, externalLengths[row]);
      row += 1;
    }
  }

  /// The parser borrows one exact graph. The archive stays in the host loan.
  /// All columns are private scratch until both headers and digests agree.
  public CompilerInputResult openPackageWindow(
    PackageWindow window,
    borrow mut words names,
    borrow mut words sizes,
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
    requireMetadata(bufferLength(names) == INPUT_NAME_ROWS);
    requireMetadata(bufferLength(sizes) == INPUT_NAME_ROWS);
    requireMetadata(bufferLength(manifest) == window.graphLength);
    requireMetadata(-1 < window.graphStart);
    if (0 < window.graphStart) {
      requireMetadata(window.graphStart < bufferLength(archive) - window.graphLength + 1);
    }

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

    ArchiveSourceIndexResult indexed = indexArchiveWindow(
      archive,
      window.start,
      window.length,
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
          window.library,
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
        recordNames(
          graph,
          window.graphStart,
          moduleStarts,
          moduleLengths,
          externalStarts,
          externalLengths,
          identityStarts,
          names,
          sizes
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

  /// Separate WPK and graph loans each start at zero for metadata clients.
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
    region scratch = new region(/* bytes= */ 9216, /* allocations= */ 2);
    words names = allocate(scratch, INPUT_NAME_ROWS);
    words sizes = allocate(scratch, INPUT_NAME_ROWS);
    PackageWindow window = new PackageWindow(
      0,
      bufferLength(archive),
      0,
      bufferLength(manifest),
      false
    );
    CompilerInputResult result = openPackageWindow(
      window,
      names,
      sizes,
      archive,
      manifest,
      identityStarts,
      edgeTargets,
      archiveStarts,
      archiveLengths,
      firstImports,
      directCounts,
      ranks,
      order,
      executable
    );

    drop(sizes);
    drop(names);
    drop(scratch);
    return result;
  }
}
