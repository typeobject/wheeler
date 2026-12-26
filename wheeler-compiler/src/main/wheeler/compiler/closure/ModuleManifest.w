//! Parses the canonical bootstrap module manifest and binds its rooted graph.

module wheeler.compiler.closure.module_manifest;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.manifest_profile;
import wheeler.compiler.closure.manifest_syntax;

classical class BootstrapModuleManifestParser {
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_EXTERNAL_MODULES = 64;
  private const long MAX_IMPORTS_PER_MODULE = 64;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_MANIFEST_BYTES = 262144;
  private const long GRAPH_ARENA_BYTES = 12288;
  private const long VISIT_LIMIT = MAX_LOCAL_MODULES + MAX_IMPORTS;

  /// The schema and opening quote precede the first profile byte.
  public const long MODULE_PROFILE_START = 20;

  /// Counts and locates one completely validated bootstrap module closure.
  public record BootstrapModuleManifestPlan(
    long moduleCount,
    long externalCount,
    long importCount,
    long rootModule
  ) {}

  private record NameList(long cursor, long end) {}

  private record ModuleCounts(long modules, long imports) {}

  private boolean moduleByte(long scalar, boolean first) {
    if (64 < scalar) {
      if (scalar < 91) {
        return true;
      }
    }

    if (96 < scalar) {
      if (scalar < 123) {
        return true;
      }
    }

    if (first == false) {
      if (47 < scalar) {
        if (scalar < 58) {
          return true;
        }
      }
    }

    return scalar == 95;
  }

  private long consumeModuleName(borrow byteview source, long cursor) {
    long start = cursor;
    boolean first = true;
    while (source[cursor] != 34) limit 128 {
      long scalar = source[cursor];
      if (scalar == 46) {
        requireMetadata(first == false);
        first = true;
      } else {
        requireMetadata(moduleByte(scalar, first));
        first = false;
      }

      cursor += 1;
    }

    requireMetadata(first == false);
    requireMetadata(cursor - start < 129);
    return cursor;
  }

  private long compareNames(
    borrow byteview source,
    long left,
    long leftLength,
    long right,
    long rightLength
  ) {
    long common = leftLength;
    if (rightLength < common) {
      common = rightLength;
    }

    long index = 0;
    while (index < common) limit 256 {
      long difference = source[left + index] - source[right + index];
      if (difference != 0) {
        return difference;
      }

      index += 1;
    }

    return leftLength - rightLength;
  }

  private long consumeSourcePath(borrow byteview source, long cursor) {
    long start = cursor;
    boolean separator = true;
    while (source[cursor] != 34) limit 256 {
      long scalar = source[cursor];
      boolean boundary = scalar == 46;
      if (scalar == 47) {
        boundary = true;
      }

      if (boundary) {
        requireMetadata(separator == false);
      } else {
        if (scalar != 45) {
          requireMetadata(moduleByte(scalar, false));
        }
      }

      separator = boundary;
      cursor += 1;
    }

    requireMetadata(start + 2 < cursor);
    requireMetadata(source[cursor - 2] == 46);
    requireMetadata(source[cursor - 1] == 119);
    return cursor;
  }

  /// Both the manifest binder and package join search sorted module names.
  /// All ranges in one search must address the same immutable loan.
  public long listedIndex(
    borrow byteview source,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long candidate,
    long candidateLength
  ) {
    long low = 0;
    long high = count;
    while (low < high) limit MAX_LOCAL_MODULES {
      long middle = (low + high) / 2;
      long order = compareNames(
        source,
        starts[middle],
        lengths[middle],
        candidate,
        candidateLength
      );
      if (order == 0) {
        return middle;
      }

      if (order < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }

    return -1;
  }

  private long header(borrow byteview source, borrow mut bytes expected) {
    writeAscii(expected, 0, "schema: 1");
    setByte(expected, 9, 10);
    writeAscii(expected, 10, "profile: ");
    setByte(expected, 19, 34);
    long start = consumeMetadata(source, 0, expected, MODULE_PROFILE_START);
    long cursor = start;
    while (source[cursor] != 34) limit 128 {
      requireMetadata(profileByte(source[cursor], cursor != start, false));
      cursor += 1;
    }

    requireMetadata(start < cursor);
    setByte(expected, 0, 34);
    setByte(expected, 1, 10);
    writeAscii(expected, 2, "root: ");
    setByte(expected, 8, 34);
    return consumeMetadata(source, cursor, expected, 9);
  }

  // Every name list has its own ordering domain. The first import of a
  // module may sort before the last import of the previous module.
  private long appendName(
    borrow byteview source,
    long start,
    long first,
    long row,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long end = consumeModuleName(source, start);
    long length = end - start;
    if (first < row) {
      requireMetadata(
        compareNames(source, starts[row - 1], lengths[row - 1], start, length) < 0
      );
    }

    set(starts, row, start);
    set(lengths, row, length);
    requireMetadata(source[end + 1] == 10);
    return end + 2;
  }

  // The input cursor follows the colon. External names start after two
  // spaces. An import has four more spaces inside the owning module.
  private NameList names(
    borrow byteview source,
    long cursor,
    borrow mut bytes expected,
    boolean external,
    long first,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (source[cursor] == 32) {
      writeAscii(expected, 0, " []");
      setByte(expected, 3, 10);
      return new NameList(consumeMetadata(source, cursor, expected, 4), first);
    }

    requireMetadata(source[cursor] == 10);
    cursor += 1;
    long prefix = 9;
    long capacity = MAX_IMPORTS;
    long perList = MAX_IMPORTS_PER_MODULE;
    if (external) {
      prefix = 5;
      capacity = MAX_EXTERNAL_MODULES;
      perList = MAX_EXTERNAL_MODULES;
      writeAscii(expected, 0, "  - ");
    } else {
      writeAscii(expected, 0, "      - ");
    }

    setByte(expected, prefix - 1, 34);
    long row = first;
    boolean more = true;
    while (more) limit 64 {
      requireMetadata(row < capacity);
      requireMetadata(row - first < perList);
      long start = consumeMetadata(source, cursor, expected, prefix);
      cursor = appendName(source, start, first, row, starts, lengths);
      row += 1;

      long indent = cursor + 2;
      if (external) {
        indent = cursor;
      }

      more = false;
      if (indent < bufferLength(source)) {
        more = source[indent] == 32;
      }
    }

    return new NameList(cursor, row);
  }

  private long modulePath(
    borrow byteview source,
    long cursor,
    borrow mut bytes expected,
    long module,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words identityStarts
  ) {
    writeAscii(expected, 0, "    source: ");
    setByte(expected, 12, 34);
    long start = consumeMetadata(source, cursor, expected, 13);
    long end = consumeSourcePath(source, start);
    long length = end - start;
    long prior = 0;
    while (prior < module) limit MAX_LOCAL_MODULES {
      if (lengths[prior] == length) {
        requireMetadata(compareNames(source, starts[prior], length, start, length) != 0);
      }

      prior += 1;
    }

    set(starts, module, start);
    set(lengths, module, length);
    setByte(expected, 0, 34);
    setByte(expected, 1, 10);
    writeAscii(expected, 2, "    identity: ");
    cursor = consumeMetadata(source, end, expected, 16);
    set(identityStarts, module, cursor + 1);
    cursor = consumeQuotedIdentity(source, cursor);

    setByte(expected, 0, 10);
    writeAscii(expected, 1, "    imports:");
    return consumeMetadata(source, cursor, expected, 13);
  }

  private ModuleCounts modules(
    borrow byteview source,
    long cursor,
    borrow mut bytes expected,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words identityStarts,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths
  ) {
    writeAscii(expected, 0, "modules:");
    setByte(expected, 8, 10);
    cursor = consumeMetadata(source, cursor, expected, 9);
    long parsedModules = 0;
    long parsedImports = 0;
    while (cursor < bufferLength(source)) limit MAX_LOCAL_MODULES {
      requireMetadata(parsedModules < MAX_LOCAL_MODULES);
      writeAscii(expected, 0, "  - name: ");
      setByte(expected, 10, 34);
      long start = consumeMetadata(source, cursor, expected, 11);
      cursor = appendName(source, start, 0, parsedModules, moduleStarts, moduleLengths);
      cursor = modulePath(
        source,
        cursor,
        expected,
        parsedModules,
        sourceStarts,
        sourceLengths,
        identityStarts
      );

      NameList imports = names(
        source,
        cursor,
        expected,
        false,
        parsedImports,
        edgeStarts,
        edgeLengths
      );
      while (parsedImports < imports.end) limit MAX_IMPORTS_PER_MODULE {
        set(edgeOwners, parsedImports, parsedModules);
        parsedImports += 1;
      }

      cursor = imports.cursor;
      parsedModules += 1;
    }

    requireMetadata(cursor == bufferLength(source));
    requireMetadata(0 < parsedModules);
    return new ModuleCounts(parsedModules, parsedImports);
  }

  private void bindImports(
    borrow byteview source,
    BootstrapModuleManifestPlan plan,
    borrow mut words externalStarts,
    borrow mut words externalLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths,
    borrow mut words edgeTargets
  ) {
    // A root must be local. Checking that every external is absent from
    // the local table also rules out an external with the root's name.
    long external = 0;
    while (external < plan.externalCount) limit MAX_EXTERNAL_MODULES {
      requireMetadata(
        listedIndex(
          source,
          moduleStarts,
          moduleLengths,
          plan.moduleCount,
          externalStarts[external],
          externalLengths[external]
        ) < 0
      );
      external += 1;
    }

    long edge = 0;
    while (edge < plan.importCount) limit MAX_IMPORTS {
      long start = edgeStarts[edge];
      long length = edgeLengths[edge];
      long target = listedIndex(
        source,
        moduleStarts,
        moduleLengths,
        plan.moduleCount,
        start,
        length
      );
      if (target < 0) {
        long index = listedIndex(
          source,
          externalStarts,
          externalLengths,
          plan.externalCount,
          start,
          length
        );
        requireMetadata(-1 < index);
        target = 0 - index - 1;
      }

      requireMetadata(target != edgeOwners[edge]);
      set(edgeTargets, edge, target);
      edge += 1;
    }
  }

  /// Walk an owner-ordered graph after all names bind. The package linker
  /// repeats this walk after replacing external edges with library rows.
  public void orderBootstrapModules(
    BootstrapModuleManifestPlan plan,
    borrow mut words edgeOwners,
    borrow mut words edgeTargets,
    borrow mut words order
  ) {
    region graphArena = new region(/* bytes= */ GRAPH_ARENA_BYTES, /* allocations= */ 3);
    words parents = allocate(graphArena, MAX_LOCAL_MODULES);
    words ends = allocate(graphArena, MAX_LOCAL_MODULES);
    words next = allocate(graphArena, MAX_LOCAL_MODULES);

    // Edges of each owner are contiguous. Empty windows have the same
    // exclusive end as the previous owner, including at the last module.
    long module = 0;
    long edge = 0;
    while (module < plan.moduleCount) limit MAX_LOCAL_MODULES {
      while (edge < plan.importCount) limit MAX_IMPORTS {
        if (edgeOwners[edge] != module) {
          break;
        }

        edge += 1;
      }

      set(ends, module, edge);
      module += 1;

    }

    // Follow the root's imports in header order. A lowest-ready sort
    // also puts dependencies first, but gives siblings different IDs
    // from the source linker. Each visit consumes one edge or one exit.
    long count = 0;
    module = plan.rootModule;

    set(parents, module, -1);
    while (-1 < module) limit VISIT_LIMIT {
      // Zero means unseen. An active module keeps a one-based resume
      // position, including when its first edge is row zero.
      if (next[module] == 0) {
        long first = 0;
        if (0 < module) {
          first = ends[module - 1];
        }

        set(next, module, first + 1);
      }

      edge = next[module] - 1;
      if (edge < ends[module]) {
        set(next, module, edge + 2);
        long target = edgeTargets[edge];
        if (-1 < target) {
          requireMetadata(next[target] < 1);
          if (next[target] == 0) {
            set(parents, target, module);
            module = target;

          }
        }
      } else {
        set(order, count, module);
        count += 1;
        set(next, module, -1);
        module = parents[module];

      }
    }

    // A disconnected component cannot contribute an exit.
    requireMetadata(count == plan.moduleCount);
    drop(next);
    drop(ends);
    drop(parents);
    drop(graphArena);
  }

  /// Validates canonical syntax, names, binding, acyclicity and rooted reachability.
  /// All columns are scratch until this returns a complete plan.
  public BootstrapModuleManifestPlan parseBootstrapModuleManifest(
    borrow byteview source,
    borrow mut bytes expected,
    borrow mut words externalStarts,
    borrow mut words externalLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words identityStarts,
    borrow mut words edgeOwners,
    borrow mut words edgeStarts,
    borrow mut words edgeLengths,
    borrow mut words edgeTargets,
    borrow mut words leafFirstOrder
  ) {
    requireMetadata(bufferLength(source) < MAX_MANIFEST_BYTES + 1);
    long rootStart = header(source, expected);
    long rootEnd = consumeModuleName(source, rootStart);
    setByte(expected, 0, 34);
    setByte(expected, 1, 10);
    writeAscii(expected, 2, "externals:");
    long cursor = consumeMetadata(source, rootEnd, expected, 12);
    NameList external = names(
      source,
      cursor,
      expected,
      true,
      0,
      externalStarts,
      externalLengths
    );
    ModuleCounts local = modules(
      source,
      external.cursor,
      expected,
      moduleStarts,
      moduleLengths,
      sourceStarts,
      sourceLengths,
      identityStarts,
      edgeOwners,
      edgeStarts,
      edgeLengths
    );

    long root = listedIndex(
      source,
      moduleStarts,
      moduleLengths,
      local.modules,
      rootStart,
      rootEnd - rootStart
    );
    requireMetadata(-1 < root);
    BootstrapModuleManifestPlan plan = new BootstrapModuleManifestPlan(
      local.modules,
      external.end,
      local.imports,
      root
    );
    bindImports(
      source,
      plan,
      externalStarts,
      externalLengths,
      moduleStarts,
      moduleLengths,
      edgeOwners,
      edgeStarts,
      edgeLengths,
      edgeTargets
    );
    orderBootstrapModules(plan, edgeOwners, edgeTargets, leafFirstOrder);
    return plan;
  }
}
