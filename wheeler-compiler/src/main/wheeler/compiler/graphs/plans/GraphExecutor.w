//! Execute constant and private-helper graphs through one source table.

module wheeler.compiler.graphs.executor;

import wheeler.compiler.canonical_helper_linking;
import wheeler.compiler.compiler_core;
import wheeler.compiler.graphs.executable_owner_kinds;
import wheeler.compiler.graphs.execution_order;
import wheeler.compiler.graphs.helper_members;
import wheeler.compiler.graphs.matrix;
import wheeler.compiler.graphs.owner_metadata;
import wheeler.compiler.graphs.source_table;
import wheeler.compiler.helper_owners;
import wheeler.compiler.imported_helpers;
import wheeler.compiler.module_linker;
import wheeler.compiler.module_qualifications;

classical class BoundedGraphPlanExecutor {
  private const long MAX_GRAPH_NODES = 7;
  private const long MAX_LINKED_SOURCE_BYTES = 36864;
  private const long OWNER_METADATA_ARENA_BYTES = 1472;
  private const long SOURCE_BYTE_LIMIT = 36865;

  /// Carries one bounded graph-plan execution result.
  public record GraphPlanExecution(long length, long codeStart) {}

  private record DependencyLink(long helperCount, boolean valid) {}

  private record RootDependencyLink(
    long length,
    long ownerStart,
    long ownerLength,
    long helperCount,
    boolean helper,
    boolean valid
  ) {}

  private record ExecutableOwnerProbe(
    long helperCount,
    long moduleStart,
    long moduleLength,
    boolean executable
  ) {}

  private GraphPlanExecution failedExecution() {
    return new GraphPlanExecution(0, 0);
  }

  private long writeRootSource(borrow utf8 source, borrow mut bytes storage) {
    long length = bufferLength(source);
    assert(length < SOURCE_BYTE_LIMIT);
    long cursor = 0;
    while (cursor < length) limit MAX_LINKED_SOURCE_BYTES {
      assert(utf8Width(source, cursor) == 1);
      setByte(storage, cursor, utf8Scalar(source, cursor));
      cursor += 1;
    }

    return length;
  }

  private utf8 copyRootSource(borrow mut bytes storage, long length, borrow mut region arena) {
    assert(length < SOURCE_BYTE_LIMIT);
    bytes copied = allocateBytes(arena, length);
    long cursor = 0;
    while (cursor < length) limit MAX_LINKED_SOURCE_BYTES {
      setByte(copied, cursor, storage[cursor]);
      cursor += 1;
    }

    return freezeUtf8(copied);
  }

  private long firstDependentNode(BoundedGraphPlan plan, long node) {
    long dependent = 0;
    while (dependent < plan.nodeCount) limit MAX_GRAPH_NODES {
      if (plannedEdge(plan, node, dependent)) {
        return dependent;
      }

      dependent += 1;
    }

    return -1;
  }

  private ExecutableOwnerProbe probeExecutableOwner(
    BoundedGraphPlan plan,
    long node,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut bytes rootStorage,
    long rootLength
  ) {
    region sourceArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 source = copyExecutionSource(node, tableCount, storage, lengths, sourceArena);
    LinkPlan helper = new LinkPlan(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, false, false);
    long dependent = firstDependentNode(plan, node);
    if (0 < dependent + 1) {
      region dependencyTargetArena = new region(
        /* bytes= */ MAX_LINKED_SOURCE_BYTES,
        /* allocations= */ 1
      );
      utf8 dependencyTarget = copyExecutionSource(
        dependent,
        tableCount,
        storage,
        lengths,
        dependencyTargetArena
      );
      helper = planResolvedHelperImport(
        source,
        dependencyTarget,
        plannedIncomingCount(plan, dependent)
      );
      drop(dependencyTarget);
      drop(dependencyTargetArena);
    } else {
      region rootTargetArena = new region(
        /* bytes= */ MAX_LINKED_SOURCE_BYTES,
        /* allocations= */ 1
      );
      utf8 rootTarget = copyRootSource(rootStorage, rootLength, rootTargetArena);
      helper = planResolvedHelperImport(source, rootTarget, plan.rootCount);
      drop(rootTarget);
      drop(rootTargetArena);
    }

    ExecutableOwnerProbe result = new ExecutableOwnerProbe(0, 0, 0, false);
    if (helper.valid) {
      result = new ExecutableOwnerProbe(
        helper.importedHelperCount,
        helper.importedModuleStart,
        helper.importedModuleLength,
        true
      );
    } else {
      ExecutableOwnerKind kind = classifyExecutableOwner(source);
      if (kind.valid) {
        if (kind.executable) {
          result = new ExecutableOwnerProbe(
            kind.helperCount,
            kind.moduleStart,
            kind.moduleLength,
            true
          );
        }
      }
    }

    drop(source);
    drop(sourceArena);
    return result;
  }

  private BoundedGraphPlan classifyExecutableOwners(
    BoundedGraphPlan plan,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut bytes rootStorage,
    long rootLength,
    borrow mut words executableKinds,
    borrow mut words helperCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes
  ) {
    long node = 0;
    while (node < plan.nodeCount) limit MAX_GRAPH_NODES {
      ExecutableOwnerProbe probe = probeExecutableOwner(
        plan,
        node,
        tableCount,
        storage,
        lengths,
        rootStorage,
        rootLength
      );
      if (probe.executable) {
        set(executableKinds, node, 1);
        set(helperCounts, node, probe.helperCount);
        set(moduleStarts, node, probe.moduleStart);
        set(moduleLengths, node, probe.moduleLength);
        set(slotOwnerCounts, node, 1);
        set(slotOwnerNodes, node * MAX_GRAPH_NODES, node);
      }

      node += 1;
    }

    return planExecutableOwners(plan, executableKinds);
  }

  private boolean recordOwnHelperCount(
    BoundedGraphPlan plan,
    long node,
    long totalHelperCount,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words helperCounts
  ) {
    if (0 < totalHelperCount) {} else {
      return false;
    }

    long knownCount = 0;
    boolean ownsHelpers = false;
    long owner = 0;
    while (owner < slotOwnerCounts[node]) limit MAX_GRAPH_NODES {
      long ownerNode = slotOwnerNodes[node * MAX_GRAPH_NODES + owner];
      if (ownerNode == node) {
        ownsHelpers = true;
      } else {
        knownCount += helperCounts[ownerNode];
      }

      owner += 1;
    }

    if (plannedExecutable(plan, node)) {
      if (ownsHelpers) {} else {
        return false;
      }

      long ownCount = totalHelperCount - knownCount;
      if (0 < ownCount) {} else {
        return false;
      }

      if (helperCounts[node] == 0) {
        set(helperCounts, node, ownCount);
      } else {
        if (helperCounts[node] == ownCount) {} else {
          return false;
        }
      }

      return true;
    }

    return totalHelperCount == knownCount;
  }

  private DependencyLink linkDependency(
    BoundedGraphPlan plan,
    long dependencyNode,
    long dependentNode,
    boolean executableSource,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words helperCounts,
    borrow mut words ownerKeep
  ) {
    region dependencyArena = new region(
      /* bytes= */ MAX_LINKED_SOURCE_BYTES,
      /* allocations= */ 1
    );
    utf8 dependencySource = copyExecutionSource(
      dependencyNode,
      tableCount,
      storage,
      lengths,
      dependencyArena
    );
    region linkInputArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 linkInput = filterHelperOwners(
      dependencySource,
      dependencyNode,
      slotOwnerCounts,
      slotOwnerNodes,
      helperCounts,
      ownerKeep,
      linkInputArena
    );
    region dependentArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 dependentSource = copyExecutionSource(
      dependentNode,
      tableCount,
      storage,
      lengths,
      dependentArena
    );
    long incomingCount = plannedIncomingCount(plan, dependentNode);
    LinkPlan link = new LinkPlan(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, false, false);
    if (executableSource) {
      link = planResolvedHelperImport(linkInput, dependentSource, incomingCount);
      if (link.valid) {} else {
        link = planSharedResolvedHelperImport(linkInput, dependentSource, incomingCount);
      }
    } else {
      link = planPrivateResolvedConstantImport(linkInput, dependentSource, incomingCount);
      if (link.valid) {} else {
        link = planSharedResolvedConstantImport(linkInput, dependentSource, incomingCount);
      }
    }

    if (link.valid) {} else {
      drop(dependentSource);
      drop(dependentArena);
      drop(linkInput);
      drop(linkInputArena);
      drop(dependencySource);
      drop(dependencyArena);
      return new DependencyLink(0, false);
    }

    region linkedArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    bytes linkedBytes = allocateBytes(linkedArena, link.linkedLength);
    long linkedLength = 0;
    if (executableSource) {
      linkedLength = writeCanonicalHelperImport(linkInput, dependentSource, link, linkedBytes);
    } else {
      linkedLength = writeConstantImport(linkInput, dependentSource, link, linkedBytes);
    }

    assert(linkedLength == link.linkedLength);
    utf8 linkedSource = freezeUtf8(linkedBytes);
    boolean replaced = replaceSourceTableSlot(
      dependentNode,
      tableCount,
      linkedSource,
      storage,
      lengths
    );
    drop(linkedSource);
    drop(linkedArena);
    drop(dependentSource);
    drop(dependentArena);
    drop(linkInput);
    drop(linkInputArena);
    drop(dependencySource);
    drop(dependencyArena);
    long helperCount = 0;
    if (executableSource) {
      helperCount = link.importedHelperCount;
    }

    return new DependencyLink(helperCount, replaced);
  }

  private void filterSourceOwners(
    long node,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words helperCounts,
    borrow mut words ownerKeep
  ) {
    region sourceArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 source = copyExecutionSource(node, tableCount, storage, lengths, sourceArena);
    region prunedArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 pruned = filterHelperOwners(
      source,
      node,
      slotOwnerCounts,
      slotOwnerNodes,
      helperCounts,
      ownerKeep,
      prunedArena
    );
    assert(replaceSourceTableSlot(node, tableCount, pruned, storage, lengths));
    drop(pruned);
    drop(prunedArena);
    drop(source);
    drop(sourceArena);
  }

  private boolean appendLinkedSlotHelpers(
    long node,
    long prependedHelperCount,
    long existingHelperCount,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths
  ) {
    if (0 < existingHelperCount) {} else {
      return true;
    }

    region sourceArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 source = copyExecutionSource(node, tableCount, storage, lengths, sourceArena);
    region appendedArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 appended = appendPrependedHelpers(
      source,
      prependedHelperCount,
      existingHelperCount,
      appendedArena
    );
    assert(replaceSourceTableSlot(node, tableCount, appended, storage, lengths));
    drop(appended);
    drop(appendedArena);
    drop(source);
    drop(sourceArena);
    return true;
  }

  private long appendLinkedRootHelpers(
    borrow mut bytes rootStorage,
    long rootLength,
    long prependedHelperCount,
    long existingHelperCount
  ) {
    if (0 < existingHelperCount) {} else {
      return rootLength;
    }

    region sourceArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 source = copyRootSource(rootStorage, rootLength, sourceArena);
    region appendedArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 appended = appendPrependedHelpers(
      source,
      prependedHelperCount,
      existingHelperCount,
      appendedArena
    );
    long result = writeRootSource(appended, rootStorage);
    drop(appended);
    drop(appendedArena);
    drop(source);
    drop(sourceArena);
    return result;
  }

  private RootDependencyLink linkRootDependency(
    BoundedGraphPlan plan,
    long dependencyNode,
    boolean executableSource,
    long tableCount,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut bytes rootStorage,
    long rootLength
  ) {
    region dependencyArena = new region(
      /* bytes= */ MAX_LINKED_SOURCE_BYTES,
      /* allocations= */ 1
    );
    utf8 dependencySource = copyExecutionSource(
      dependencyNode,
      tableCount,
      storage,
      lengths,
      dependencyArena
    );
    region rootArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 rootSource = copyRootSource(rootStorage, rootLength, rootArena);
    LinkPlan link = new LinkPlan(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, false, false);
    if (executableSource) {
      link = planResolvedHelperImport(dependencySource, rootSource, plan.rootCount);
      if (link.valid) {} else {
        link = planSharedResolvedHelperImport(dependencySource, rootSource, plan.rootCount);
      }
    } else {
      link = planResolvedConstantImport(dependencySource, rootSource, plan.rootCount);
      if (link.valid) {} else {
        link = planTrailingSharedResolvedPublicConstantImport(
          dependencySource,
          rootSource,
          plan.rootCount
        );
      }
    }

    boolean helper = executableSource;

    if (link.valid) {} else {
      drop(rootSource);
      drop(rootArena);
      drop(dependencySource);
      drop(dependencyArena);
      return new RootDependencyLink(0, 0, 0, 0, false, false);
    }

    region linkedArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    bytes linkedBytes = allocateBytes(linkedArena, link.linkedLength);
    long linkedLength = 0;
    if (helper) {
      linkedLength = writeCanonicalHelperImport(dependencySource, rootSource, link, linkedBytes);
    } else {
      linkedLength = writeConstantImport(dependencySource, rootSource, link, linkedBytes);
    }

    assert(linkedLength == link.linkedLength);
    utf8 linkedSource = freezeUtf8(linkedBytes);
    long replacementLength = writeRootSource(linkedSource, rootStorage);
    RootDependencyLink result = new RootDependencyLink(
      replacementLength,
      link.linkedOwnerStart,
      link.linkedOwnerLength,
      link.importedHelperCount,
      helper,
      true
    );
    drop(linkedSource);
    drop(linkedArena);
    drop(rootSource);
    drop(rootArena);
    drop(dependencySource);
    drop(dependencyArena);
    return result;
  }

  // Constants must reach each dependent before resolving helpers in it.
  // Visit sources in leaf-first order so each replacement includes the
  // constants it inherited through earlier edges.
  private void linkConstants(
    BoundedGraphPlan plan,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut words executableSources,
    borrow mut words helperCounts,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words ownerKeep
  ) {
    long position = 0;
    while (position < plan.nodeCount) limit MAX_GRAPH_NODES {
      long source = plannedNodeAt(plan, position);
      if (executableSources[source] == 0) {
        long dependent = 0;
        while (dependent < plan.nodeCount) limit MAX_GRAPH_NODES {
          if (plannedEdge(plan, source, dependent)) {
            DependencyLink link = linkDependency(
              plan,
              source,
              dependent,
              false,
              plan.nodeCount,
              storage,
              lengths,
              slotOwnerCounts,
              slotOwnerNodes,
              helperCounts,
              ownerKeep
            );
            assert(link.valid);
          }

          dependent += 1;
        }
      }

      position += 1;
    }
  }

  // A shared prerequisite can reach a slot along two paths. Count the
  // incoming helpers before changing either owner list. Only the helpers
  // on the first path take new positions in the dependent's source.
  private void linkHelpers(
    BoundedGraphPlan plan,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut words executableSources,
    borrow mut words helperCounts,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words ownerKeep
  ) {
    long position = 0;
    while (position < plan.nodeCount) limit MAX_GRAPH_NODES {
      long dependent = plannedNodeAt(plan, position);
      long count = plannedIncomingCount(plan, dependent);
      long rank = 0;
      while (rank < count) limit MAX_GRAPH_NODES {
        long source = dependencyNodeAtRank(
          plan,
          dependent,
          rank,
          plan.nodeCount,
          storage,
          lengths
        );
        assert(-1 < source);
        rank += 1;
        if (executableSources[source] == 0) {
          continue;
        }

        assert(0 < slotOwnerCounts[source]);
        long kept = writeUniqueSlotOwners(
          source,
          dependent,
          slotOwnerCounts,
          slotOwnerNodes,
          ownerKeep
        );
        if (kept == 0) {
          continue;
        }

        long removed = removedOwnerHelperCount(
          source,
          slotOwnerCounts,
          slotOwnerNodes,
          helperCounts,
          ownerKeep
        );
        long existing = slotImportedHelperCount(
          plan,
          dependent,
          slotOwnerCounts,
          slotOwnerNodes,
          helperCounts
        );
        DependencyLink link = linkDependency(
          plan,
          source,
          dependent,
          true,
          plan.nodeCount,
          storage,
          lengths,
          slotOwnerCounts,
          slotOwnerNodes,
          helperCounts,
          ownerKeep
        );
        assert(link.valid);
        assert(
          recordOwnHelperCount(
            plan,
            source,
            link.helperCount + removed,
            slotOwnerCounts,
            slotOwnerNodes,
            helperCounts
          )
        );
        assert(
          mergeUniqueOwnerOrders(
            plan,
            source,
            dependent,
            slotOwnerCounts,
            slotOwnerNodes,
            ownerKeep
          )
        );
        assert(
          appendLinkedSlotHelpers(
            dependent,
            link.helperCount,
            existing,
            plan.nodeCount,
            storage,
            lengths
          )
        );
      }

      position += 1;
    }
  }

  // Root imports follow their header ranks once their prerequisites are
  // ready. Remove shared owners from the next source before deciding if
  // it still contributes helpers or only constants.
  private long linkRoots(
    BoundedGraphPlan plan,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow mut bytes rootStorage,
    long rootLength,
    borrow mut words helperCounts,
    borrow mut words slotOwnerCounts,
    borrow mut words slotOwnerNodes,
    borrow mut words rootModuleStarts,
    borrow mut words rootModuleLengths,
    borrow mut words rootOwnerCount,
    borrow mut words rootOwnerNodes,
    borrow mut words linkedRoots,
    borrow mut words ownerKeep
  ) {
    long linked = 0;
    while (linked < plan.rootCount) limit MAX_GRAPH_NODES {
      long node = nextRootNode(plan, linkedRoots, slotOwnerCounts);
      assert(-1 < node);
      long kept = writeUniqueRootOwners(
        node,
        slotOwnerCounts,
        slotOwnerNodes,
        rootOwnerCount,
        rootOwnerNodes,
        ownerKeep
      );
      long removed = removedOwnerHelperCount(
        node,
        slotOwnerCounts,
        slotOwnerNodes,
        helperCounts,
        ownerKeep
      );
      if (0 < removed) {
        filterSourceOwners(
          node,
          plan.nodeCount,
          storage,
          lengths,
          slotOwnerCounts,
          slotOwnerNodes,
          helperCounts,
          ownerKeep
        );
        filterOwnerOrder(node, slotOwnerCounts, slotOwnerNodes, ownerKeep);
      }

      assert(kept == slotOwnerCounts[node]);
      boolean executable = 0 < kept;
      RootDependencyLink link = linkRootDependency(
        plan,
        node,
        executable,
        plan.nodeCount,
        storage,
        lengths,
        rootStorage,
        rootLength
      );
      assert(link.valid);
      assert(link.helper == executable);
      rootLength = link.length;
      if (link.helper) {
        long existing = rootImportedHelperCount(rootOwnerCount, rootOwnerNodes, helperCounts);
        assert(
          recordOwnHelperCount(
            plan,
            node,
            link.helperCount,
            slotOwnerCounts,
            slotOwnerNodes,
            helperCounts
          )
        );
        rootLength = appendLinkedRootHelpers(
          rootStorage,
          rootLength,
          link.helperCount,
          existing
        );
        if (plannedExecutable(plan, node)) {
          set(rootModuleStarts, node, link.ownerStart);
          set(rootModuleLengths, node, link.ownerLength);
        }

        assert(
          appendRootOwnerOrder(
            node,
            slotOwnerCounts,
            slotOwnerNodes,
            rootOwnerCount,
            rootOwnerNodes
          )
        );
      }

      set(linkedRoots, node, 1);
      linked += 1;
    }

    return rootLength;
  }

  /// Execute a validated graph of two through seven imported modules.
  public GraphPlanExecution executeGraphPlan(
    BoundedGraphPlan plan,
    borrow utf8 firstSource,
    borrow utf8 secondSource,
    borrow utf8 thirdSource,
    borrow utf8 fourthSource,
    borrow utf8 fifthSource,
    borrow utf8 sixthSource,
    borrow utf8 seventhSource,
    borrow utf8 rootSource,
    borrow mut bytes output
  ) {
    if (plan.valid == false) {
      return failedExecution();
    }

    region tableArena = new region(/* bytes= */ SOURCE_TABLE_ARENA_BYTES, /* allocations= */ 2);
    bytes storage = allocateBytes(tableArena, SOURCE_TABLE_BYTES);
    words lengths = allocate(tableArena, SOURCE_TABLE_LENGTH_WORDS);
    boolean initialized = initializeSourceTable(
      plan.nodeCount,
      firstSource,
      secondSource,
      thirdSource,
      fourthSource,
      fifthSource,
      sixthSource,
      seventhSource,
      storage,
      lengths
    );
    if (initialized == false) {
      drop(lengths);
      drop(storage);
      drop(tableArena);
      return failedExecution();
    }

    GraphPlanExecution result = executeTable(plan, storage, lengths, rootSource, output);
    drop(lengths);
    drop(storage);
    drop(tableArena);
    return result;
  }

  private GraphPlanExecution executeTable(
    BoundedGraphPlan plan,
    borrow mut bytes storage,
    borrow mut words lengths,
    borrow utf8 rootSource,
    borrow mut bytes output
  ) {
    region rootStorageArena = new region(
      /* bytes= */ MAX_LINKED_SOURCE_BYTES,
      /* allocations= */ 1
    );
    bytes rootStorage = allocateBytes(rootStorageArena, MAX_LINKED_SOURCE_BYTES);
    long rootLength = writeRootSource(rootSource, rootStorage);
    region ownerArena = new region(/* bytes= */ OWNER_METADATA_ARENA_BYTES, /* allocations= */ 16);
    words executableKinds = allocate(ownerArena, MAX_GRAPH_NODES);
    words executableSources = allocate(ownerArena, MAX_GRAPH_NODES);
    words helperCounts = allocate(ownerArena, MAX_GRAPH_NODES);
    words moduleStarts = allocate(ownerArena, MAX_GRAPH_NODES);
    words moduleLengths = allocate(ownerArena, MAX_GRAPH_NODES);
    words slotOwnerCounts = allocate(ownerArena, MAX_GRAPH_NODES);
    words slotOwnerNodes = allocate(ownerArena, MAX_GRAPH_NODES * MAX_GRAPH_NODES);
    words rootModuleStarts = allocate(ownerArena, MAX_GRAPH_NODES);
    words rootModuleLengths = allocate(ownerArena, MAX_GRAPH_NODES);
    words rootOwnerCount = allocate(ownerArena, 1);
    words rootOwnerNodes = allocate(ownerArena, MAX_GRAPH_NODES);
    words linkedRoots = allocate(ownerArena, MAX_GRAPH_NODES);
    words ownerStarts = allocate(ownerArena, MAX_GRAPH_NODES);
    words ownerLengths = allocate(ownerArena, MAX_GRAPH_NODES);
    words ownerCounts = allocate(ownerArena, MAX_GRAPH_NODES);
    words ownerKeep = allocate(ownerArena, MAX_GRAPH_NODES);
    long tableCount = plan.nodeCount;
    BoundedGraphPlan executablePlan = classifyExecutableOwners(
      plan,
      tableCount,
      storage,
      lengths,
      rootStorage,
      rootLength,
      executableKinds,
      helperCounts,
      moduleStarts,
      moduleLengths,
      slotOwnerCounts,
      slotOwnerNodes
    );
    writeExecutableSources(executablePlan, executableKinds, executableSources);

    linkConstants(
      executablePlan,
      storage,
      lengths,
      executableSources,
      helperCounts,
      slotOwnerCounts,
      slotOwnerNodes,
      ownerKeep
    );
    linkHelpers(
      executablePlan,
      storage,
      lengths,
      executableSources,
      helperCounts,
      slotOwnerCounts,
      slotOwnerNodes,
      ownerKeep
    );
    rootLength = linkRoots(
      executablePlan,
      storage,
      lengths,
      rootStorage,
      rootLength,
      helperCounts,
      slotOwnerCounts,
      slotOwnerNodes,
      rootModuleStarts,
      rootModuleLengths,
      rootOwnerCount,
      rootOwnerNodes,
      linkedRoots,
      ownerKeep
    );

    rootLength = markPrivateHelperOwners(
      rootStorage,
      rootLength,
      storage,
      moduleStarts,
      moduleLengths,
      rootModuleStarts,
      rootModuleLengths,
      rootOwnerCount,
      rootOwnerNodes
    );
    assert(-1 < rootLength);
    writeOwnerColumns(
      rootOwnerCount,
      rootOwnerNodes,
      helperCounts,
      rootModuleStarts,
      rootModuleLengths,
      ownerStarts,
      ownerLengths,
      ownerCounts
    );
    HelperOwners owners = helperOwnersFromColumns(
      ownerStarts,
      ownerLengths,
      ownerCounts,
      rootOwnerCount[0]
    );
    region finalArena = new region(/* bytes= */ MAX_LINKED_SOURCE_BYTES, /* allocations= */ 1);
    utf8 finalSource = copyRootSource(rootStorage, rootLength, finalArena);
    CoreCompilation core = compileMinimalCoreWithHelperOwners(finalSource, output, owners);
    GraphPlanExecution executed = new GraphPlanExecution(core.length, core.codeStart);
    drop(finalSource);
    drop(finalArena);
    drop(ownerKeep);
    drop(ownerCounts);
    drop(ownerLengths);
    drop(ownerStarts);
    drop(linkedRoots);
    drop(rootOwnerNodes);
    drop(rootOwnerCount);
    drop(rootModuleLengths);
    drop(rootModuleStarts);
    drop(slotOwnerNodes);
    drop(slotOwnerCounts);
    drop(moduleLengths);
    drop(moduleStarts);
    drop(helperCounts);
    drop(executableSources);
    drop(executableKinds);
    drop(ownerArena);
    drop(rootStorage);
    drop(rootStorageArena);
    return executed;
  }
}
