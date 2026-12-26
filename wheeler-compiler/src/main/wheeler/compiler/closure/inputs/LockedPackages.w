//! Resolves external edges through the selected library's checked source graph.

module wheeler.compiler.closure.locked_packages;

import wheeler.compiler.closure.compiler_inputs;
import wheeler.compiler.closure.module_manifest;
import wheeler.compiler.closure.package_frames;
import wheeler.compiler.closure.package_target;
import wheeler.compiler.closure.plan;
import wheeler.core.encoding.binary;

classical class LockedPackages {
  private const long MODULES = 512;
  private const long EXTERNALS = 64;
  private const long IMPORTS = 3072;
  private const long SCRATCH = 8 * (2 * INPUT_NAME_ROWS + 8 * MODULES + 3 * IMPORTS + EXTERNALS);

  private boolean sameRelease(
    borrow byteview input,
    PackageRelease required,
    PackageRelease provided
  ) {
    if (required.nameLength < 1) {
      return false;
    }

    if (
      compareAsciiRanges(
        input,
        required.name,
        required.nameLength,
        provided.name,
        provided.nameLength
      ) != 0
    ) {
      return false;
    }

    return compareAsciiRanges(
      input,
      required.version,
      required.versionLength,
      provided.version,
      provided.versionLength
    ) == 0;
  }

  private long selectModules(
    borrow byteview input,
    CountedClosurePlan tool,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words targets,
    CountedClosurePlan library,
    borrow mut words libraryNames,
    borrow mut words librarySizes,
    borrow mut words libraryTargets,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words order,
    borrow mut words external,
    borrow mut words selected
  ) {
    // Every external name must come from an import in the tool. Mark
    // those names first, then reuse the marks for library row numbers.
    assert(0 < tool.externalCount);
    long edge = 0;
    while (edge < tool.importCount) limit IMPORTS {
      long target = targets[edge];
      if (target < 0) {
        set(external, 0 - target - 1, 1);
      }

      edge += 1;
    }

    long row = 0;
    while (row < tool.externalCount) limit EXTERNALS {
      assert(external[row] == 1);
      long found = listedIndex(
        input,
        libraryNames,
        librarySizes,
        library.moduleCount,
        names[MODULES + row],
        sizes[MODULES + row]
      );
      assert(-1 < found);
      set(external, row, found);
      set(selected, found, 1);
      row += 1;
    }

    // Reversing a dependency-first order visits every user before the
    // modules it can select. One pass therefore marks the whole closure.
    long rank = library.moduleCount;
    while (0 < rank) limit MODULES {
      rank -= 1;
      long owner = order[rank];
      if (selected[owner] == 1) {
        edge = first[owner];
        while (edge < first[owner] + counts[owner]) limit 64 {
          set(selected, libraryTargets[edge], 1);
          edge += 1;
        }
      }
    }

    // Keep zero for unselected rows. The tool has at least one module,
    // so numbering library rows after the tool gives each a positive ID.
    long next = tool.moduleCount;
    row = 0;
    while (row < library.moduleCount) limit MODULES {
      if (selected[row] == 1) {
        long local = listedIndex(
          input,
          names,
          sizes,
          tool.moduleCount,
          libraryNames[row],
          librarySizes[row]
        );
        assert(local == -1);
        assert(next < MODULES);
        set(selected, row, next);
        next += 1;
      }

      row += 1;
    }

    return next;
  }

  private CountedClosurePlan join(
    CountedClosurePlan tool,
    long moduleCount,
    borrow mut words identities,
    borrow mut words targets,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words ranks,
    borrow mut words order,
    CountedClosurePlan library,
    borrow mut words libraryIdentities,
    borrow mut words libraryTargets,
    borrow mut words libraryStarts,
    borrow mut words libraryLengths,
    borrow mut words libraryFirst,
    borrow mut words libraryCounts,
    borrow mut words external,
    borrow mut words selected,
    borrow mut words owners
  ) {
    long edge = 0;
    long module = 0;
    while (module < tool.moduleCount) limit MODULES {
      while (edge < first[module] + counts[module]) limit 64 {
        set(owners, edge, module);
        long target = targets[edge];
        if (target < 0) {
          long mapped = selected[external[0 - target - 1]];
          assert(0 < mapped);
          set(targets, edge, mapped);
        }

        edge += 1;
      }

      module += 1;

    }

    assert(edge == tool.importCount);

    long row = 0;
    while (row < library.moduleCount) limit MODULES {
      long owner = selected[row];
      if (0 < owner) {
        assert(owner == module);
        set(identities, owner, libraryIdentities[row]);
        set(starts, owner, libraryStarts[row]);
        set(lengths, owner, libraryLengths[row]);
        set(first, owner, edge);
        long count = libraryCounts[row];
        assert(count < IMPORTS - edge + 1);
        set(counts, owner, count);

        long rank = 0;
        while (rank < count) limit 64 {
          long imported = libraryTargets[libraryFirst[row] + rank];
          assert(0 < selected[imported]);
          set(owners, edge, owner);
          set(targets, edge, selected[imported]);
          set(ranks, edge, rank);
          edge += 1;
          rank += 1;
        }

        module += 1;

      }

      row += 1;
    }

    assert(module == moduleCount);

    // A library call can fall between two local calls. Only a fresh walk
    // from the tool root yields the same IDs as the source linker.
    BootstrapModuleManifestPlan graph = new BootstrapModuleManifestPlan(
      moduleCount,
      0,
      edge,
      tool.rootModule
    );
    orderBootstrapModules(graph, owners, targets, order);
    return new CountedClosurePlan(moduleCount, 0, edge, tool.rootModule);
  }

  /// The caller owns private plan columns and the two immutable archives.
  /// No library source enters the dependent module's scanner window.
  public CountedClosurePlan bindLockedPackage(
    borrow byteview input,
    PackageWindow window,
    CompilerInputPlan tool,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words identities,
    borrow mut words targets,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words ranks,
    borrow mut words order
  ) {
    if (window.length == 0) {
      assert(tool.closure.externalCount == 0);
      return tool.closure;
    }

    region scratch = new region(/* bytes= */ SCRATCH, /* allocations= */ 14);
    words libraryNames = allocate(scratch, INPUT_NAME_ROWS);
    words librarySizes = allocate(scratch, INPUT_NAME_ROWS);
    words libraryIdentities = allocate(scratch, MODULES);
    words libraryTargets = allocate(scratch, IMPORTS);
    words libraryStarts = allocate(scratch, MODULES);
    words libraryLengths = allocate(scratch, MODULES);
    words libraryFirst = allocate(scratch, MODULES);
    words libraryCounts = allocate(scratch, MODULES);
    words libraryRanks = allocate(scratch, IMPORTS);
    words libraryOrder = allocate(scratch, MODULES);
    words executable = allocate(scratch, MODULES);
    CompilerInputPlan library = openFramedPackage(
      input,
      window,
      libraryNames,
      librarySizes,
      libraryIdentities,
      libraryTargets,
      libraryStarts,
      libraryLengths,
      libraryFirst,
      libraryCounts,
      libraryRanks,
      libraryOrder,
      executable
    );
    assert(library.closure.externalCount == 0);
    assert(sameRelease(input, tool.release, library.release));
    drop(executable);
    drop(libraryRanks);

    words external = allocate(scratch, EXTERNALS);
    words selected = allocate(scratch, MODULES);
    long moduleCount = selectModules(
      input,
      tool.closure,
      names,
      sizes,
      targets,
      library.closure,
      libraryNames,
      librarySizes,
      libraryTargets,
      libraryFirst,
      libraryCounts,
      libraryOrder,
      external,
      selected
    );
    drop(libraryOrder);
    drop(librarySizes);
    drop(libraryNames);

    words owners = allocate(scratch, IMPORTS);
    CountedClosurePlan result = join(
      tool.closure,
      moduleCount,
      identities,
      targets,
      starts,
      lengths,
      first,
      counts,
      ranks,
      order,
      library.closure,
      libraryIdentities,
      libraryTargets,
      libraryStarts,
      libraryLengths,
      libraryFirst,
      libraryCounts,
      external,
      selected,
      owners
    );

    drop(owners);
    drop(selected);
    drop(external);
    drop(libraryCounts);
    drop(libraryFirst);
    drop(libraryLengths);
    drop(libraryStarts);
    drop(libraryTargets);
    drop(libraryIdentities);
    drop(scratch);
    return result;
  }
}
