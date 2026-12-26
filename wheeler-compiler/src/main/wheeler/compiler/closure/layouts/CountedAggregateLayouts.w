//! Appends source and artifact layouts to the same closure descriptor tables.

module wheeler.compiler.closure.counted_aggregate_layouts;

import wheeler.compiler.closure.compiled_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_products;
import wheeler.compiler.compiler_program_limits;

classical class CountedAggregateLayouts {
  private const long MAX_MODULES = 512;
  private const long LOCAL_AGGREGATES = 64;
  private const long LOCAL_CASES = 128;
  private const long LOCAL_MEMBERS = 256;
  private const long DESCRIPTORS = 9 * LOCAL_AGGREGATES;
  private const long ARMS = 4 * LOCAL_CASES;
  private const long FIELDS = 4 * LOCAL_MEMBERS;
  private const long DECODE_BYTES = 8 * (DESCRIPTORS + ARMS + FIELDS);

  /// Reports the complete counted extent after one atomic append.
  public record CountedAggregateLayoutPlan(
    long moduleCount,
    long aggregateCount,
    long caseCount,
    long memberCount
  ) {}

  private void requireRange(long first, long count, long end) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < end - first + 1);
  }

  // All three tables refer to one another. Check nested windows against
  // the local prefix that survives stub removal, before adding any bases.
  private void checkRows(
    long owner,
    CompiledAggregatePlan local,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    long row = 0;
    while (row < local.aggregateCount) limit LOCAL_AGGREGATES {
      assert(0 < aggregates[row]);
      assert(aggregates[row] < 5);
      assert(aggregates[64 + row] == owner);
      assert(-1 < aggregates[128 + row]);
      requireRange(aggregates[256 + row], aggregates[320 + row], local.caseCount);
      requireRange(aggregates[384 + row], aggregates[448 + row], local.memberCount);
      row += 1;
    }

    row = 0;
    while (row < local.caseCount) limit LOCAL_CASES {
      long parent = cases[row];
      assert(-1 < parent);
      assert(parent < local.aggregateCount);
      assert(aggregates[parent] == 4);
      requireRange(row - aggregates[256 + parent], 1, aggregates[320 + parent]);
      requireRange(cases[256 + row], cases[384 + row], local.memberCount);
      row += 1;
    }

    row = 0;
    while (row < local.memberCount) limit LOCAL_MEMBERS {
      long aggregate = members[row];
      assert(-1 < aggregate);
      assert(aggregate < local.aggregateCount);
      requireRange(row - aggregates[384 + aggregate], 1, aggregates[448 + aggregate]);

      long arm = members[256 + row];
      if (aggregates[aggregate] == 4) {
        assert(-1 < arm);
        assert(arm < local.caseCount);
        assert(cases[arm] == aggregate);
        requireRange(row - cases[256 + arm], 1, cases[384 + arm]);
      } else {
        assert(arm == -1);
      }

      assert(0 < members[768 + row]);
      row += 1;
    }
  }

  private void appendDescriptors(
    CountedAggregateLayoutPlan before,
    long count,
    borrow mut words source,
    borrow mut words output
  ) {
    long row = 0;
    while (row < count) limit LOCAL_AGGREGATES {
      long target = before.aggregateCount + row;
      set(output, target, source[row]);
      set(output, 4096 + target, source[64 + row]);
      set(output, 8192 + target, source[128 + row]);
      set(output, 12288 + target, source[192 + row]);
      set(output, 16384 + target, before.caseCount + source[256 + row]);
      set(output, 20480 + target, source[320 + row]);
      set(output, 24576 + target, before.memberCount + source[384 + row]);
      set(output, 28672 + target, source[448 + row]);
      set(output, 32768 + target, source[512 + row]);
      row += 1;
    }
  }

  private void appendChildren(
    CountedAggregateLayoutPlan before,
    CompiledAggregatePlan local,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words closureCases,
    borrow mut words closureMembers
  ) {
    long arm = 0;
    while (arm < local.caseCount) limit LOCAL_CASES {
      long target = before.caseCount + arm;
      set(closureCases, target, before.aggregateCount + cases[arm]);
      set(closureCases, 8192 + target, cases[128 + arm]);
      set(closureCases, 16384 + target, before.memberCount + cases[256 + arm]);
      set(closureCases, 24576 + target, cases[384 + arm]);
      arm += 1;
    }

    // The -1 arm on a record or sequence member never gets a case base.
    long field = 0;
    while (field < local.memberCount) limit LOCAL_MEMBERS {
      long index = before.memberCount + field;
      long parent = members[256 + field];
      if (-1 < parent) {
        parent += before.caseCount;
      }

      set(closureMembers, index, before.aggregateCount + members[field]);
      set(closureMembers, 16384 + index, parent);
      set(closureMembers, 32768 + index, members[512 + field]);
      set(closureMembers, 49152 + index, members[768 + field]);
      field += 1;
    }
  }

  private CountedAggregateLayoutPlan appendLocalAggregateLayouts(
    long owner,
    CountedAggregateLayoutPlan before,
    CompiledAggregatePlan local,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words processedModules,
    borrow mut words closureAggregates,
    borrow mut words closureCases,
    borrow mut words closureMembers
  ) {
    assert(bufferLength(processedModules) == MAX_MODULES);
    assert(bufferLength(closureAggregates) == 9 * MAX_AGGREGATES);
    assert(bufferLength(closureCases) == 4 * MAX_CASES);
    assert(bufferLength(closureMembers) == 4 * MAX_MEMBERS);
    assert(-1 < owner);
    assert(owner < MAX_MODULES);
    assert(processedModules[owner] == 0);

    requireRange(before.moduleCount, 1, MAX_MODULES);
    requireRange(before.aggregateCount, local.aggregateCount, MAX_AGGREGATES);
    requireRange(before.caseCount, local.caseCount, MAX_CASES);
    requireRange(before.memberCount, local.memberCount, MAX_MEMBERS);
    assert(local.aggregateCount < LOCAL_AGGREGATES + 1);
    assert(local.caseCount < LOCAL_CASES + 1);
    assert(local.memberCount < LOCAL_MEMBERS + 1);
    checkRows(owner, local, aggregates, cases, members);

    appendDescriptors(before, local.aggregateCount, aggregates, closureAggregates);
    appendChildren(before, local, cases, members, closureCases, closureMembers);
    set(processedModules, owner, 1);
    return new CountedAggregateLayoutPlan(
      before.moduleCount + 1,
      before.aggregateCount + local.aggregateCount,
      before.caseCount + local.caseCount,
      before.memberCount + local.memberCount
    );
  }

  /// Appends the local prefix of a compiled module, excluding generated declarations.
  public CountedAggregateLayoutPlan appendCompiledAggregateLayouts(
    borrow byteview artifact,
    long artifactLength,
    long owner,
    long moduleCount,
    long aggregateCount,
    long caseCount,
    long memberCount,
    long generatedAggregateCount,
    long generatedCaseCount,
    long generatedMemberCount,
    borrow mut words processedModules,
    borrow mut words closureAggregates,
    borrow mut words closureCases,
    borrow mut words closureMembers
  ) {
    region scratch = new region(/* bytes= */ DECODE_BYTES, /* allocations= */ 3);
    words aggregates = allocate(scratch, DESCRIPTORS);
    words cases = allocate(scratch, ARMS);
    words members = allocate(scratch, FIELDS);
    CompiledAggregatePlan decoded = indexCompiledAggregateLayouts(
      artifact,
      artifactLength,
      owner,
      aggregates,
      cases,
      members
    );
    requireRange(0, generatedAggregateCount, decoded.aggregateCount);
    requireRange(0, generatedCaseCount, decoded.caseCount);
    requireRange(0, generatedMemberCount, decoded.memberCount);

    CompiledAggregatePlan local = new CompiledAggregatePlan(
      decoded.aggregateCount - generatedAggregateCount,
      decoded.caseCount - generatedCaseCount,
      decoded.memberCount - generatedMemberCount
    );
    CountedAggregateLayoutPlan before = new CountedAggregateLayoutPlan(
      moduleCount,
      aggregateCount,
      caseCount,
      memberCount
    );
    CountedAggregateLayoutPlan result = appendLocalAggregateLayouts(
      owner,
      before,
      local,
      aggregates,
      cases,
      members,
      processedModules,
      closureAggregates,
      closureCases,
      closureMembers
    );
    drop(members);
    drop(cases);
    drop(aggregates);
    drop(scratch);
    return result;
  }

  /// The projected source tables have the same column strides as decoded
  /// artifacts. Read their descriptor columns directly and ignore the tail.
  public CountedAggregateLayoutPlan appendProjectedAggregateLayouts(
    long owner,
    long moduleCount,
    long aggregateCount,
    long caseCount,
    long memberCount,
    long localAggregateCount,
    long localCaseCount,
    long localMemberCount,
    borrow mut words sourceAggregates,
    borrow mut words sourceCases,
    borrow mut words sourceMembers,
    borrow mut words processedModules,
    borrow mut words closureAggregates,
    borrow mut words closureCases,
    borrow mut words closureMembers
  ) {
    assert(bufferLength(sourceAggregates) == 13 * LOCAL_AGGREGATES);
    assert(bufferLength(sourceCases) == 5 * LOCAL_CASES);
    assert(bufferLength(sourceMembers) == 8 * LOCAL_MEMBERS);
    CompiledAggregatePlan local = new CompiledAggregatePlan(
      localAggregateCount,
      localCaseCount,
      localMemberCount
    );
    CountedAggregateLayoutPlan before = new CountedAggregateLayoutPlan(
      moduleCount,
      aggregateCount,
      caseCount,
      memberCount
    );
    return appendLocalAggregateLayouts(
      owner,
      before,
      local,
      sourceAggregates,
      sourceCases,
      sourceMembers,
      processedModules,
      closureAggregates,
      closureCases,
      closureMembers
    );
  }
}
