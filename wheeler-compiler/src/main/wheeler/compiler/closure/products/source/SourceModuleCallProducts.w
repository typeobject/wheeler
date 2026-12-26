//! Collects source-ordered calls across one module.

module wheeler.compiler.closure.source_module_call_products;

import wheeler.compiler.closure.qualified_source_call_products;
import wheeler.compiler.closure.source_call_products;

classical class SourceModuleCallProducts {
  private const long CALL_COUNT_LIMIT = 256;
  private const long CALL_ROWS = 1024;
  private const long MAX_CALLABLES = 64;
  private const long MAX_PRODUCT_CALLABLES = 4096;
  private const long STATEMENT_ROWS = 28672;
  private const long STAGING_BYTES = 2 * (CALL_ROWS + CALL_COUNT_LIMIT) * 8;

  /// Reports one complete module-local call and statement product set.
  public record SourceModuleCallPlan(long callCount, boolean valid) {}

  // The graph stores absolute archive offsets. Both scanners read the same
  // module-relative body windows. Check them before subtracting the base.
  private boolean validBodies(
    long length,
    long base,
    long first,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    long statementCount,
    borrow mut words statements,
    borrow mut words calls,
    borrow mut words owners
  ) {
    assert(-1 < base);
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_CALLABLES + 1);
    assert(count < MAX_PRODUCT_CALLABLES - first + 1);
    assert(bufferLength(starts) == MAX_PRODUCT_CALLABLES);
    assert(bufferLength(lengths) == MAX_PRODUCT_CALLABLES);
    assert(-1 < statementCount);
    assert(statementCount < 4097);
    assert(bufferLength(statements) == STATEMENT_ROWS);
    assert(bufferLength(calls) == CALL_ROWS);
    assert(bufferLength(owners) == CALL_COUNT_LIMIT);

    long row = first;
    while (row < first + count) limit MAX_CALLABLES {
      if (starts[row] < base) {
        return false;
      }

      if (lengths[row] < 1) {
        return false;
      }

      if (length - (starts[row] - base) < lengths[row]) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  private void copyCalls(
    long count,
    borrow mut words calls,
    borrow mut words owners,
    long first,
    borrow mut words destination,
    borrow mut words statements
  ) {
    long row = 0;
    while (row < count) limit CALL_COUNT_LIMIT {
      copySourceCall(calls, row, destination, first + row);
      set(statements, first + row, owners[row]);
      row += 1;
    }
  }

  // Every call takes its owner from the narrowest containing statement.
  // Do this before a body joins the module so both scans use local rows.
  private long appendBody(
    long local,
    long count,
    long first,
    long statementCount,
    borrow mut words statements,
    borrow mut words calls,
    borrow mut words owners,
    borrow mut words staged,
    borrow mut words stagedOwners
  ) {
    if (CALL_COUNT_LIMIT - first < count) {
      return -1;
    }

    SourceCallStatementPlan plan = bindSourceCallStatements(
      count,
      /* callSourceBase= */ 0,
      local,
      statementCount,
      statements,
      calls,
      owners
    );
    if (plan.valid == false) {
      return -1;
    }

    copyCalls(count, calls, owners, first, staged, stagedOwners);
    return first + count;
  }

  // Each scan already visits call sites in source order. Merge the two
  // runs into the expired body scratch and reject repeated coordinates.
  private boolean merge(
    long length,
    long bareCount,
    borrow mut words bare,
    borrow mut words bareOwners,
    long qualifiedCount,
    borrow mut words qualified,
    borrow mut words qualifiedOwners,
    borrow mut words result,
    borrow mut words owners
  ) {
    long left = 0;
    long right = 0;
    long prior = -1;
    long count = bareCount + qualifiedCount;
    while (left + right < count) limit CALL_COUNT_LIMIT {
      long row = left + right;
      boolean takeLeft = right == qualifiedCount;
      if (left < bareCount) {
        if (right < qualifiedCount) {
          takeLeft = bare[left] < qualified[right];
        }
      }

      if (takeLeft) {
        copySourceCall(bare, left, result, row);
        set(owners, row, bareOwners[left]);
        left += 1;
      } else {
        copySourceCall(qualified, right, result, row);
        set(owners, row, qualifiedOwners[right]);
        right += 1;
      }

      long start = result[row];
      if (start < prior + 1) {
        return false;
      }

      if (length - 1 < start) {
        return false;
      }

      prior = start;
    }

    return true;
  }

  /// Add qualified imported calls and publish all calls in source order.
  public SourceModuleCallPlan appendQualifiedSourceModuleCallProducts(
    borrow utf8 source,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow byteview names,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableParameterCounts,
    long firstImportedCallable,
    long importedCallableCount,
    borrow byteview qualifierNames,
    borrow mut words qualifierNameStarts,
    borrow mut words qualifierNameLengths,
    borrow mut words qualifierDependencyRanks,
    borrow mut words importedDependencyRanks,
    long statementCount,
    borrow mut words statementRows,
    long unqualifiedCallCount,
    borrow mut words callRows,
    borrow mut words callStatements
  ) {
    assert(-1 < unqualifiedCallCount);
    assert(unqualifiedCallCount < CALL_COUNT_LIMIT + 1);
    boolean valid = validBodies(
      bufferLength(source),
      archiveSourceStart,
      firstCallable,
      callableCount,
      bodyStarts,
      bodyLengths,
      statementCount,
      statementRows,
      callRows,
      callStatements
    );
    if (valid == false) {
      return new SourceModuleCallPlan(0, false);
    }

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 4);
    words qualified = allocate(staging, CALL_ROWS);
    words owners = allocate(staging, CALL_COUNT_LIMIT);
    words bodyCalls = allocate(staging, CALL_ROWS);
    words bodyStatements = allocate(staging, CALL_COUNT_LIMIT);
    long count = 0;
    long local = 0;
    while (local < callableCount) limit MAX_CALLABLES {
      long row = firstCallable + local;
      QualifiedSourceCallPlan plan = resolveQualifiedSourceCallProducts(
        source,
        bodyStarts[row] - archiveSourceStart,
        bodyLengths[row],
        names,
        firstImportedCallable,
        importedCallableCount,
        callableNameStarts,
        callableNameLengths,
        callableParameterCounts,
        qualifierNames,
        qualifierNameStarts,
        qualifierNameLengths,
        qualifierDependencyRanks,
        importedDependencyRanks,
        bodyCalls
      );
      if (plan.valid == false) {
        valid = false;
        break;
      }

      count = appendBody(
        local,
        plan.callCount,
        count,
        statementCount,
        statementRows,
        bodyCalls,
        bodyStatements,
        qualified,
        owners
      );
      if (count < 0) {
        valid = false;
        break;
      }

      if (CALL_COUNT_LIMIT - unqualifiedCallCount < count) {
        valid = false;
        break;
      }

      local += 1;
    }

    if (valid) {
      valid = merge(
        bufferLength(source),
        unqualifiedCallCount,
        callRows,
        callStatements,
        count,
        qualified,
        owners,
        bodyCalls,
        bodyStatements
      );
    }

    long published = 0;
    if (valid) {
      published = unqualifiedCallCount + count;
      copyCalls(published, bodyCalls, bodyStatements, 0, callRows, callStatements);
    }

    drop(bodyStatements);
    drop(bodyCalls);
    drop(owners);
    drop(qualified);
    drop(staging);
    return new SourceModuleCallPlan(published, valid);
  }

  /// Resolve each callable body and publish module-relative call ranges atomically.
  public SourceModuleCallPlan materializeSourceModuleCallProducts(
    borrow utf8 source,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow byteview names,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableParameterCounts,
    long dependencyCount,
    borrow mut words dependencyRows,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words callRows,
    borrow mut words callStatements
  ) {
    assert(bufferLength(callableNameStarts) == MAX_PRODUCT_CALLABLES);
    assert(bufferLength(callableNameLengths) == MAX_PRODUCT_CALLABLES);
    assert(bufferLength(callableParameterCounts) == MAX_PRODUCT_CALLABLES);
    assert(-1 < dependencyCount);
    assert(dependencyCount < MAX_PRODUCT_CALLABLES + 1);
    if (0 < dependencyCount) {
      assert(bufferLength(dependencyRows) == 8192);
    }

    boolean valid = validBodies(
      bufferLength(source),
      archiveSourceStart,
      firstCallable,
      callableCount,
      bodyStarts,
      bodyLengths,
      statementCount,
      statementRows,
      callRows,
      callStatements
    );
    if (valid == false) {
      return new SourceModuleCallPlan(0, false);
    }

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 4);
    words stagedCalls = allocate(staging, CALL_ROWS);
    words stagedStatements = allocate(staging, CALL_COUNT_LIMIT);
    words bodyCalls = allocate(staging, CALL_ROWS);
    words bodyStatements = allocate(staging, CALL_COUNT_LIMIT);
    long count = 0;
    long local = 0;
    while (local < callableCount) limit MAX_CALLABLES {
      long row = firstCallable + local;
      long start = bodyStarts[row] - archiveSourceStart;
      long length = bodyLengths[row];
      long calls = 0;
      if (0 < dependencyCount) {
        calls = resolveUtf8ProductSourceCallProducts(
          source,
          start,
          length,
          names,
          /* firstLocalCallable= */ 0,
          callableCount,
          callableNameStarts,
          callableNameLengths,
          callableParameterCounts,
          dependencyCount,
          dependencyRows,
          bodyCalls
        );
      } else {
        calls = resolveLocalUtf8ProductSourceCallProducts(
          source,
          start,
          length,
          names,
          /* firstLocalCallable= */ 0,
          callableCount,
          callableNameStarts,
          callableNameLengths,
          callableParameterCounts,
          bodyCalls
        );
      }

      count = appendBody(
        local,
        calls,
        count,
        statementCount,
        statementRows,
        bodyCalls,
        bodyStatements,
        stagedCalls,
        stagedStatements
      );
      if (count < 0) {
        valid = false;
        break;
      }

      local += 1;
    }

    long published = 0;
    if (valid) {
      published = count;
      copyCalls(count, stagedCalls, stagedStatements, 0, callRows, callStatements);
    }

    drop(bodyStatements);
    drop(bodyCalls);
    drop(stagedStatements);
    drop(stagedCalls);
    drop(staging);
    return new SourceModuleCallPlan(published, valid);
  }
}
