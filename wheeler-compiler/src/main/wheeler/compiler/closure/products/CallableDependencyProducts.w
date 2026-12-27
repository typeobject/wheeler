//! Packs header-ranked public callable products from direct dependencies.

module wheeler.compiler.closure.callable_dependency_products;

classical class CallableDependencyProducts {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_DIRECT_IMPORTS = 64;
  private const long MAX_EXTERNALS = 64;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_MODULES = 512;

  // Both passes visit exactly the same declarations. Check availability
  // even for private callables so a bad final row invalidates the count.
  private long append(
    long rank,
    long first,
    long count,
    borrow mut words visibilities,
    borrow mut words available,
    boolean external,
    boolean publish,
    long next,
    borrow mut words output
  ) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_CALLABLES - first + 1);

    long row = first;
    while (row < first + count) limit MAX_CALLABLES {
      long visibility = visibilities[row];
      long ready = available[row];
      assert(-1 < visibility);
      assert(visibility < 2);
      assert(-1 < ready);
      assert(ready < 2);
      if (visibility == 1) {
        if (ready == 1) {
          assert(next < MAX_CALLABLES);
          if (publish) {
            long target = row;
            if (external) {
              target = -1 - row;
            }

            set(output, next, rank);
            set(output, MAX_CALLABLES + next, target);
          }

          next += 1;
        }
      }

      row += 1;
    }

    return next;
  }

  private long pack(
    long modules,
    long externals,
    long first,
    long count,
    borrow mut words targets,
    borrow mut words localStarts,
    borrow mut words localCounts,
    borrow mut words localVisibilities,
    borrow mut words localAvailable,
    borrow mut words externalStarts,
    borrow mut words externalCounts,
    borrow mut words externalVisibilities,
    borrow mut words externalAvailable,
    boolean publish,
    borrow mut words output
  ) {
    long next = 0;
    long rank = 0;
    while (rank < count) limit MAX_DIRECT_IMPORTS {
      long target = targets[first + rank];
      if (target < 0) {
        // External zero is -1. Subtract from -1 so even the minimum signed
        // value can be decoded and rejected before indexing either table.
        long external = -1 - target;
        assert(external < externals);
        next = append(
          rank,
          externalStarts[external],
          externalCounts[external],
          externalVisibilities,
          externalAvailable,
          true,
          publish,
          next,
          output
        );
      } else {
        assert(target < modules);
        next = append(
          rank,
          localStarts[target],
          localCounts[target],
          localVisibilities,
          localAvailable,
          false,
          publish,
          next,
          output
        );
      }

      rank += 1;
    }

    return next;
  }

  /// Publishes dependency rank and local or negative external callable index columns.
  public long packCallableDependencyProducts(
    long moduleCount,
    long externalCount,
    long module,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words edgeTargets,
    borrow mut words moduleFirstCallables,
    borrow mut words moduleCallableCounts,
    borrow mut words localVisibilities,
    borrow mut words localAvailableCallables,
    borrow mut words externalFirstCallables,
    borrow mut words externalCallableCounts,
    borrow mut words externalVisibilities,
    borrow mut words externalAvailableCallables,
    borrow mut words dependencyRows
  ) {
    assert(0 < moduleCount);
    assert(moduleCount < MAX_MODULES + 1);
    assert(-1 < externalCount);
    assert(externalCount < MAX_EXTERNALS + 1);
    assert(-1 < module);
    assert(module < moduleCount);
    assert(bufferLength(firstImports) == MAX_MODULES);
    assert(bufferLength(directImportCounts) == MAX_MODULES);
    assert(bufferLength(edgeTargets) == MAX_IMPORTS);
    assert(bufferLength(moduleFirstCallables) == MAX_MODULES);
    assert(bufferLength(moduleCallableCounts) == MAX_MODULES);
    assert(bufferLength(localVisibilities) == MAX_CALLABLES);
    assert(bufferLength(localAvailableCallables) == MAX_CALLABLES);
    assert(bufferLength(externalFirstCallables) == MAX_EXTERNALS);
    assert(bufferLength(externalCallableCounts) == MAX_EXTERNALS);
    assert(bufferLength(externalVisibilities) == MAX_CALLABLES);
    assert(bufferLength(externalAvailableCallables) == MAX_CALLABLES);
    assert(bufferLength(dependencyRows) == 2 * MAX_CALLABLES);

    long first = firstImports[module];
    long count = directImportCounts[module];
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_DIRECT_IMPORTS + 1);
    assert(count < MAX_IMPORTS - first + 1);

    long total = pack(
      moduleCount,
      externalCount,
      first,
      count,
      edgeTargets,
      moduleFirstCallables,
      moduleCallableCounts,
      localVisibilities,
      localAvailableCallables,
      externalFirstCallables,
      externalCallableCounts,
      externalVisibilities,
      externalAvailableCallables,
      false,
      dependencyRows
    );
    long published = pack(
      moduleCount,
      externalCount,
      first,
      count,
      edgeTargets,
      moduleFirstCallables,
      moduleCallableCounts,
      localVisibilities,
      localAvailableCallables,
      externalFirstCallables,
      externalCallableCounts,
      externalVisibilities,
      externalAvailableCallables,
      true,
      dependencyRows
    );
    assert(published == total);
    return total;
  }
}
