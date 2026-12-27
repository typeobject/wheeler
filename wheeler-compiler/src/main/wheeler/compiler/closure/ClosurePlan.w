//! Joins the manifest's dependency order to physical sources and their headers.

module wheeler.compiler.closure.plan;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.module_manifest;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.graphs.executable_owner_kinds;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.core.encoding.binary;

classical class ClosurePlans {
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_ARCHIVE_ENTRIES = 1024;
  private const long HEADER_BYTES = (
    2 * MAX_LOCAL_MODULES + 3 * MAX_IMPORTS + 2 + 3 * MAX_COMPILER_TOKENS
  ) * 8;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long HEADER_REPORT = 5 * MAX_LOCAL_MODULES + 4 * MAX_IMPORTS;
  private const long QUERY_BYTES = HEADER_REPORT + 8 * (
    4 + 3 * MAX_MODULE_IMPORTS + 3 * MAX_COMPILER_TOKENS
  );
  private const long CLASSIFICATION_ARENA_BYTES = MAX_LOCAL_MODULES * 8
    + EXECUTABLE_KIND_ARENA_BYTES;

  /// Identifies the active prefix of every validated closure-plan column.
  public record CountedClosurePlan(
    long moduleCount,
    long externalCount,
    long importCount,
    long rootModule
  ) {}

  // Source plans have no manifest. Keep each import in header order until
  // the last module has a name. An earlier file can import a later one.
  private long stageHeader(
    borrow byteview archive,
    long start,
    long length,
    long owner,
    long first,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths,
    borrow mut words kinds,
    borrow mut words positions,
    borrow mut words widths,
    borrow mut words module
  ) {
    region arena = new region(/* bytes= */ MAX_SOURCE_BYTES, /* allocations= */ 1);
    bytes copy = allocateBytes(arena, length);
    copyArchiveSource(archive, start, copy);
    utf8 source = freezeUtf8(copy);
    long count = scanSemanticTokens(source, kinds, positions, widths);
    assert(0 < count);
    long body = moduleBodyStart(source, kinds, positions, widths, module, count);
    assert(-1 < body);
    set(names, owner, start + module[0]);
    set(sizes, owner, module[1]);

    if (body == 0) {
      drop(source);
      drop(arena);
      return first;
    }

    long cursor = qualifiedNameEnd(source, kinds, positions, widths, 1, body) + 1;
    assert(0 < cursor);
    long edge = first;
    while (cursor < body) limit MAX_MODULE_IMPORTS {
      long end = qualifiedNameEnd(source, kinds, positions, widths, cursor + 1, body);
      assert(cursor + 1 < end);
      assert(edge < MAX_IMPORTS);
      set(edgeOwners, edge, owner);
      set(edgeStarts, edge, start + positions[cursor + 1]);
      set(edgeLengths, edge, qualifiedNameLength(positions, widths, cursor + 1, end));
      cursor = end + 1;
      edge += 1;
    }

    drop(source);
    drop(arena);
    return edge;
  }

  // A source fits in 32768 bytes. Two little-endian shorts therefore
  // identify any nonempty name, including one after a large comment.
  private void writeNameRange(borrow mut bytes rows, long at, long start, long size) {
    assert(0 < size);
    assert(size < MAX_QUALIFIED_NAME_BYTES + 1);
    setByte(rows, at, start % 256);
    setByte(rows, at + 1, start / 256);
    setByte(rows, at + 2, size % 256);
    setByte(rows, at + 3, size / 256);
  }

  /// Read the module and imports of each original source for the recovery
  /// launcher. Return byte ranges so the launcher never parses source text.
  ///
  /// - Effects: Writes the complete report after all headers pass.
  public long inspectSourceHeaders(borrow byteview input, borrow mut bytes output) {
    long count = readUnsigned(input, 4, 2);
    assert(0 < count);
    assert(count < MAX_LOCAL_MODULES + 1);
    region arena = new region(/* bytes= */ QUERY_BYTES, /* allocations= */ 10);
    bytes rows = allocateBytes(arena, HEADER_REPORT);
    words names = allocate(arena, 1);
    words sizes = allocate(arena, 1);
    words owners = allocate(arena, MAX_MODULE_IMPORTS);
    words positions = allocate(arena, MAX_MODULE_IMPORTS);
    words widths = allocate(arena, MAX_MODULE_IMPORTS);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words tokens = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenWidths = allocate(arena, MAX_COMPILER_TOKENS);
    words module = allocate(arena, 2);

    // Reuse one header window. A module may import a later file or an
    // external module. The package graph checks those edges after this pass.
    long cursor = 6;
    long index = 0;
    long used = 0;
    long edges = 0;
    while (index < count) limit MAX_LOCAL_MODULES {
      long length = readUnsigned(input, cursor, 2);
      cursor += 2;
      assert(0 < length);
      assert(length < MAX_SOURCE_BYTES + 1);
      long imports = stageHeader(
        input,
        cursor,
        length,
        /* owner= */ 0,
        /* first= */ 0,
        names,
        sizes,
        owners,
        positions,
        widths,
        kinds,
        tokens,
        tokenWidths,
        module
      );

      edges += imports;
      assert(edges < MAX_IMPORTS + 1);
      setByte(rows, used, imports);
      writeNameRange(rows, used + 1, names[0] - cursor, sizes[0]);
      used += 5;
      long edge = 0;
      while (edge < imports) limit MAX_MODULE_IMPORTS {
        writeNameRange(rows, used, positions[edge] - cursor, widths[edge]);
        used += 4;
        edge += 1;
      }

      cursor += length;
      index += 1;
    }

    assert(cursor == bufferLength(input));
    assert(used < bufferLength(output) + 1);
    long offset = 0;
    while (offset < used) limit HEADER_REPORT {
      setByte(output, offset, rows[offset]);
      offset += 1;
    }

    drop(module);
    drop(tokenWidths);
    drop(tokens);
    drop(kinds);
    drop(widths);
    drop(positions);
    drop(owners);
    drop(sizes);
    drop(names);
    drop(rows);
    drop(arena);
    return used;
  }

  // Source paths and module names need not sort alike. Reject duplicate
  // names even when no import happens to use the ambiguous spelling.
  private long lookupModule(
    borrow byteview archive,
    borrow mut words names,
    borrow mut words sizes,
    long count,
    long start,
    long length
  ) {
    long row = 0;
    while (row < count) limit MAX_LOCAL_MODULES {
      if (
        compareSourceStringRanges(archive, names[row], sizes[row], archive, start, length) == 0
      ) {
        return row;
      }

      row += 1;
    }

    return -1;
  }

  /// Derive the same import ranks and postorder for a closed set of
  /// module ranges as for a package graph. All columns are private scratch.
  public CountedClosurePlan planSourceWindows(
    borrow byteview archive,
    long count,
    long root,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words ranks,
    borrow mut words order
  ) {
    assert(0 < count);
    assert(count < MAX_LOCAL_MODULES + 1);
    assert(-1 < root);
    assert(root < count);
    region arena = new region(/* bytes= */ HEADER_BYTES, /* allocations= */ 9);
    words names = allocate(arena, MAX_LOCAL_MODULES);
    words sizes = allocate(arena, MAX_LOCAL_MODULES);
    words owners = allocate(arena, MAX_IMPORTS);
    words positions = allocate(arena, MAX_IMPORTS);
    words widths = allocate(arena, MAX_IMPORTS);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words tokens = allocate(arena, MAX_COMPILER_TOKENS);
    words tokenWidths = allocate(arena, MAX_COMPILER_TOKENS);
    words module = allocate(arena, 2);

    long owner = 0;
    long edges = 0;
    while (owner < count) limit MAX_LOCAL_MODULES {
      set(firstImports, owner, edges);
      edges = stageHeader(
        archive,
        starts[owner],
        lengths[owner],
        owner,
        edges,
        names,
        sizes,
        owners,
        positions,
        widths,
        kinds,
        tokens,
        tokenWidths,
        module
      );

      // A single file may declare a class without a module header. No
      // other module can import it or provide a name for its declarations.
      if (1 < count) {
        assert(0 < sizes[owner]);
        assert(
          lookupModule(archive, names, sizes, owner, names[owner], sizes[owner]) == -1
        );
      }

      set(directCounts, owner, edges - firstImports[owner]);
      owner += 1;
    }

    long edge = 0;
    while (edge < edges) limit MAX_IMPORTS {
      long target = lookupModule(
        archive,
        names,
        sizes,
        count,
        positions[edge],
        widths[edge]
      );
      assert(-1 < target);
      set(targets, edge, target);
      set(ranks, edge, edge - firstImports[owners[edge]]);
      edge += 1;
    }

    BootstrapModuleManifestPlan graph = new BootstrapModuleManifestPlan(count, 0, edges, root);
    orderBootstrapModules(graph, owners, targets, order);
    drop(module);
    drop(tokenWidths);
    drop(tokens);
    drop(kinds);
    drop(widths);
    drop(positions);
    drop(owners);
    drop(sizes);
    drop(names);
    drop(arena);
    return new CountedClosurePlan(count, 0, edges, root);
  }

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
    while (cursor < body) limit MAX_MODULE_IMPORTS {
      requireMetadata(edge < count);
      requireMetadata(edgeOwners[edge] == owner);
      long end = qualifiedNameEnd(source, kinds, starts, lengths, cursor + 1, body);
      requireMetadata(cursor + 1 < end);
      long start = starts[cursor + 1];
      long length = qualifiedNameLength(starts, lengths, cursor + 1, end);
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
