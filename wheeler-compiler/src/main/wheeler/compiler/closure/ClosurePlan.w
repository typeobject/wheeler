//! Joins the manifest's dependency order to physical sources and their headers.

module wheeler.compiler.closure.plan;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.module_manifest;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.graphs.executable_owner_kinds;
import wheeler.compiler.module_headers;

classical class ClosurePlans {
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_ARCHIVE_ENTRIES = 1024;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long CLASSIFICATION_ARENA_BYTES = MAX_LOCAL_MODULES * 8
    + EXECUTABLE_KIND_ARENA_BYTES;

  /// Identifies the active prefix of every validated closure-plan column.
  public record CountedClosurePlan(
    long moduleCount,
    long externalCount,
    long importCount,
    long rootModule
  ) {}

  // The manifest parser already checked the root and every dependency.
  // Preserve its postorder. A second topological sort can change function IDs.
  private void checkSourceRanges(
    borrow byteview archive,
    long count,
    borrow mut words entries,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long module = 0;
    while (module < count) limit MAX_LOCAL_MODULES {
      long entry = entries[module];
      requireMetadata(-1 < entry);
      requireMetadata(entry < MAX_ARCHIVE_ENTRIES);
      long start = starts[entry];
      long length = lengths[entry];
      requireMetadata(-1 < start);
      requireMetadata(0 < length);
      requireMetadata(length < MAX_SOURCE_BYTES + 1);
      requireMetadata(start < bufferLength(archive) - length + 1);
      module += 1;

    }
  }

  /// Publishes source ranges and import ranks from a validated manifest.
  /// The manifest's order stays in the caller's original order column.
  public CountedClosurePlan planClosureStructure(
    borrow byteview archive,
    BootstrapModuleManifestPlan manifestPlan,
    borrow mut words edgeOwners,
    borrow mut words moduleArchiveEntries,
    borrow mut words archiveDataStarts,
    borrow mut words archiveDataLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words importRanks
  ) {
    long modules = manifestPlan.moduleCount;
    long imports = manifestPlan.importCount;
    requireMetadata(0 < modules);
    requireMetadata(modules < MAX_LOCAL_MODULES + 1);
    requireMetadata(-1 < imports);
    requireMetadata(imports < MAX_IMPORTS + 1);
    requireMetadata(-1 < manifestPlan.rootModule);
    requireMetadata(manifestPlan.rootModule < modules);
    checkSourceRanges(
      archive,
      modules,
      moduleArchiveEntries,
      archiveDataStarts,
      archiveDataLengths
    );

    // The parser groups edges by owner, so each header rank is just
    // the distance from that owner's first edge, including externals.
    long edge = 0;
    long module = 0;
    while (module < modules) limit MAX_LOCAL_MODULES {
      long entry = moduleArchiveEntries[module];
      set(sourceStarts, module, archiveDataStarts[entry]);
      set(sourceLengths, module, archiveDataLengths[entry]);
      set(firstImports, module, edge);
      long first = edge;
      while (edge < imports) limit MAX_IMPORTS {
        if (edgeOwners[edge] != module) {
          break;
        }

        set(importRanks, edge, edge - first);
        edge += 1;
      }

      set(directImportCounts, module, edge - first);
      module += 1;

    }

    return new CountedClosurePlan(
      modules,
      manifestPlan.externalCount,
      imports,
      manifestPlan.rootModule
    );
  }

  private boolean sameModuleName(
    borrow byteview manifest,
    long manifestStart,
    long manifestLength,
    borrow utf8 source,
    long sourceStart,
    long sourceLength
  ) {
    if (manifestLength != sourceLength) {
      return false;
    }

    long index = 0;
    while (index < manifestLength) limit 128 {
      if (manifest[manifestStart + index] != utf8Scalar(source, sourceStart + index)) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  // The classifier has already parsed the header. Walk only its qualified
  // names to prove that each edge describes the corresponding source import.
  private long matchImports(
    borrow utf8 source,
    long body,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow byteview manifest,
    long owner,
    long first,
    long count,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths
  ) {
    long cursor = qualifiedNameEnd(source, kinds, starts, lengths, 1, body) + 1;
    requireMetadata(0 < cursor);
    long edge = first;
    while (cursor < body) limit 64 {
      requireMetadata(edge < count);
      requireMetadata(edgeOwners[edge] == owner);
      long end = qualifiedNameEnd(source, kinds, starts, lengths, cursor + 1, body);
      requireMetadata(cursor + 1 < end);
      long start = starts[cursor + 1];
      long length = starts[end - 1] + lengths[end - 1] - start;
      requireMetadata(
        sameModuleName(manifest, edgeStarts[edge], edgeLengths[edge], source, start, length)
      );
      cursor = end + 1;
      edge += 1;
    }

    if (edge < count) {
      requireMetadata(owner < edgeOwners[edge]);
    }

    return edge;
  }

  /// Reuses one token arena to validate the module and import names of every
  /// source. Only a complete match publishes the executable-owner column.
  public void classifyClosureExecutableOwners(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    borrow mut words moduleNameStarts,
    borrow mut words moduleNameLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths,
    borrow mut words executableOwners
  ) {
    region resultArena = new region(/* bytes= */ CLASSIFICATION_ARENA_BYTES, /* allocations= */ 5);
    words scratchOwners = allocate(resultArena, MAX_LOCAL_MODULES);
    words tokenKinds = allocate(resultArena, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(resultArena, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(resultArena, MAX_COMPILER_TOKENS);
    words moduleName = allocate(resultArena, 2);

    long edge = 0;
    long module = 0;
    while (module < plan.moduleCount) limit MAX_LOCAL_MODULES {
      long sourceStart = sourceStarts[module];
      long sourceLength = sourceLengths[module];
      requireMetadata(sourceLength < MAX_SOURCE_BYTES + 1);
      region sourceArena = new region(/* bytes= */ MAX_SOURCE_BYTES, /* allocations= */ 1);
      bytes sourceBytes = allocateBytes(sourceArena, sourceLength);
      long cursor = 0;
      while (cursor < sourceLength) limit MAX_SOURCE_BYTES {
        setByte(sourceBytes, cursor, archive[sourceStart + cursor]);
        cursor += 1;
      }

      utf8 source = freezeUtf8(sourceBytes);
      ExecutableOwnerKind kind = classifyExecutableOwnerWithScratch(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        moduleName
      );
      requireMetadata(kind.valid);
      requireMetadata(
        sameModuleName(
          manifest,
          moduleNameStarts[module],
          moduleNameLengths[module],
          source,
          kind.moduleStart,
          kind.moduleLength
        )
      );
      edge = matchImports(
        source,
        kind.bodyToken,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        manifest,
        module,
        edge,
        plan.importCount,
        edgeOwners,
        edgeStarts,
        edgeLengths
      );
      if (kind.executable) {
        set(scratchOwners, module, 1);
      }

      drop(source);
      drop(sourceArena);
      module += 1;

    }

    requireMetadata(edge == plan.importCount);
    module = 0;

    while (module < plan.moduleCount) limit MAX_LOCAL_MODULES {
      set(executableOwners, module, scratchOwners[module]);
      module += 1;

    }

    drop(moduleName);
    drop(tokenLengths);
    drop(tokenStarts);
    drop(tokenKinds);
    drop(scratchOwners);
    drop(resultArena);
  }
}
