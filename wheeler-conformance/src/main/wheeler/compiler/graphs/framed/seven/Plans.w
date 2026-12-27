//! Match the imports of each source before ordering the six- and seven-source graphs.

module wheeler.compiler.graphs.seven.plans;

import wheeler.compiler.graphs.matrix;
import wheeler.compiler.module_headers;

classical class SevenGraphPlans {
  private const long MAX_NODES = 7;

  // The recovery frame passes separate loans. Select the candidate here
  // so the rest of the planner can walk the active prefix by index.
  private HeaderDependency dependency(
    long index,
    borrow utf8 owner,
    borrow utf8 a,
    borrow utf8 b,
    borrow utf8 c,
    borrow utf8 d,
    borrow utf8 e,
    borrow utf8 f,
    borrow utf8 g
  ) {
    if (index == 0) {
      return moduleDependency(a, owner);
    }

    if (index == 1) {
      return moduleDependency(b, owner);
    }

    if (index == 2) {
      return moduleDependency(c, owner);
    }

    if (index == 3) {
      return moduleDependency(d, owner);
    }

    if (index == 4) {
      return moduleDependency(e, owner);
    }

    if (index == 5) {
      return moduleDependency(f, owner);
    }

    return moduleDependency(g, owner);
  }

  // A reachable module can still import a missing name. Match each rank
  // exactly once before handing the column to the topological sort. Store
  // source indices plus one so an empty rank differs from source zero.
  private long importsFor(
    borrow mut words order,
    long count,
    borrow utf8 owner,
    borrow utf8 a,
    borrow utf8 b,
    borrow utf8 c,
    borrow utf8 d,
    borrow utf8 e,
    borrow utf8 f,
    borrow utf8 g
  ) {
    long index = 0;
    while (index < count) limit MAX_NODES {
      set(order, index, 0);
      index += 1;
    }

    long matched = 0;
    long imports = 0;
    index = 0;
    while (index < count) limit MAX_NODES {
      HeaderDependency edge = dependency(index, owner, a, b, c, d, e, f, g);
      if (edge.valid == false) {
        return -1;
      }

      imports = edge.importCount;
      if (count < imports) {
        return -1;
      }

      if (edge.importsCandidate) {
        long rank = edge.candidateImportRank;
        if (order[rank] != 0) {
          return -1;
        }

        set(order, rank, index + 1);
        matched += 1;
      }

      index += 1;
    }

    if (matched != imports) {
      return -1;
    }

    return matched;
  }

  private long column(
    borrow mut words order,
    long count,
    long node,
    borrow utf8 a,
    borrow utf8 b,
    borrow utf8 c,
    borrow utf8 d,
    borrow utf8 e,
    borrow utf8 f,
    borrow utf8 g,
    borrow utf8 root
  ) {
    if (node == count) {
      return importsFor(order, count, root, a, b, c, d, e, f, g);
    }

    if (node == 0) {
      return importsFor(order, count, a, a, b, c, d, e, f, g);
    }

    if (node == 1) {
      return importsFor(order, count, b, a, b, c, d, e, f, g);
    }

    if (node == 2) {
      return importsFor(order, count, c, a, b, c, d, e, f, g);
    }

    if (node == 3) {
      return importsFor(order, count, d, a, b, c, d, e, f, g);
    }

    if (node == 4) {
      return importsFor(order, count, e, a, b, c, d, e, f, g);
    }

    if (node == 5) {
      return importsFor(order, count, f, a, b, c, d, e, f, g);
    }

    return importsFor(order, count, g, a, b, c, d, e, f, g);
  }

  /// Each dependency owns one column. A self edge stays on the diagonal
  /// so the matrix rejects it as a cycle. The root owns the final column,
  /// which records visibility and source order outside the matrix.
  public BoundedGraphPlan planHeaderGraph(
    long count,
    borrow utf8 a,
    borrow utf8 b,
    borrow utf8 c,
    borrow utf8 d,
    borrow utf8 e,
    borrow utf8 f,
    borrow utf8 g,
    borrow utf8 root
  ) {
    assert(5 < count);
    assert(count < MAX_NODES + 1);
    region arena = new region(/* bytes= */ 616, /* allocations= */ 5);
    words graph = allocate(arena, count * count);
    words direct = allocate(arena, count);
    words ranks = allocate(arena, count);
    words order = allocate(arena, count);
    words reachable = allocate(arena, count);

    long node = 0;
    while (node < count + 1) limit 8 {
      long imports = column(order, count, node, a, b, c, d, e, f, g, root);
      if (imports < 0) {
        break;
      }

      long rank = 0;
      while (rank < imports) limit MAX_NODES {
        long source = order[rank] - 1;
        if (node == count) {
          set(direct, source, 1);
          set(ranks, source, rank);
        } else {
          set(graph, source * count + node, 1);
        }

        rank += 1;
      }

      node += 1;
    }

    // Topological sorting writes the order from the beginning. Its first
    // read sees only the prefix it has already written.
    BoundedGraphPlan result = invalidPlan();
    if (node == count + 1) {
      result = planBoundedGraph(graph, direct, ranks, count, order, reachable);
    }

    drop(reachable);
    drop(order);
    drop(ranks);
    drop(direct);
    drop(graph);
    drop(arena);
    return result;
  }

  /// Select all seven sources from the recovery frame.
  public BoundedGraphPlan planSevenBoundedGraph(
    borrow utf8 a,
    borrow utf8 b,
    borrow utf8 c,
    borrow utf8 d,
    borrow utf8 e,
    borrow utf8 f,
    borrow utf8 g,
    borrow utf8 root
  ) {
    return planHeaderGraph(MAX_NODES, a, b, c, d, e, f, g, root);
  }
}
