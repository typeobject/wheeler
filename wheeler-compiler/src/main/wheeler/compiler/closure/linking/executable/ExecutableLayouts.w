//! Links the original type declarations in the same order as executable bodies.

module wheeler.compiler.closure.executable_layouts;

import wheeler.compiler.closure.aggregate_descriptor_rows;
import wheeler.compiler.closure.counted_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_products;
import wheeler.compiler.closure.source_aggregate_strings;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.type_codes;

classical class ExecutableLayouts {
  private const long MODULES = 512;
  private const long MAX_STRINGS = 16384;
  private const long LOCAL_STRINGS = 512;
  private const long LOCAL_AGGREGATES = 64;
  private const long LOCAL_MEMBERS = 256;
  private const long DESCRIPTORS = 13 * LOCAL_AGGREGATES;
  private const long CASES = 5 * 128;
  private const long MEMBERS = 8 * LOCAL_MEMBERS;
  private const long LOCAL_BYTES = 8 * (DESCRIPTORS + CASES + MEMBERS);
  private const long PASS_BYTES = LOCAL_BYTES + 8 * (
    2 * LOCAL_STRINGS + MODULES + MAX_STRINGS + 4096
  );

  /// Only descriptors and their names extend the existing executable.
  public record ExecutableLayoutPlan(long aggregates, long cases, long strings, long nameBytes) {}

  /// Append module::name and update only the destination row. A proof
  /// and a field can refer to the same original spelling.
  public long qualifyExecutableName(
    borrow byteview archive,
    long moduleStart,
    long moduleLength,
    long local,
    long target,
    long cursor,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names
  ) {
    assert(-1 < moduleStart);
    assert(0 < moduleLength);
    assert(moduleLength < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(moduleLength < bufferLength(archive) - moduleStart + 1);
    long start = starts[local];
    long size = lengths[local];
    assert(-1 < start);
    assert(0 < size);
    assert(size < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(size < cursor - start + 1);
    long width = moduleLength + 2 + size;
    assert(width < bufferLength(names) - cursor + 1);

    long offset = 0;
    while (offset < moduleLength) limit MAX_QUALIFIED_NAME_BYTES {
      setByte(names, cursor + offset, archive[moduleStart + offset]);
      offset += 1;
    }

    setByte(names, cursor + moduleLength, 58);
    setByte(names, cursor + moduleLength + 1, 58);
    offset = 0;
    while (offset < size) limit MAX_QUALIFIED_NAME_BYTES {
      setByte(names, cursor + moduleLength + 2 + offset, names[start + offset]);
      offset += 1;
    }

    set(starts, target, cursor);
    set(lengths, target, width);
    return cursor + width;
  }

  // A public descriptor cannot expose a private local type. Check this
  // while the source rows still distinguish visibility and local IDs.
  private void checkExports(
    SourceAggregateProductPlan plan,
    long named,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    assert(plan.valid);
    assert(named < plan.aggregateCount + 1);
    long row = 0;
    while (row < plan.memberCount) limit LOCAL_MEMBERS {
      if (members[1536 + row] == 1) {
        long target = members[1792 + row];
        if (target < named) {
          if (aggregates[448 + members[row]] == 1) {
            assert(aggregates[448 + target] == 1);
          }
        }
      }

      row += 1;
    }

    // Only structural arrays can follow the named prefix. Their unnamed
    // element has no declaration in the string table.
    row = named;
    while (row < plan.aggregateCount) limit LOCAL_AGGREGATES {
      assert(aggregates[row] == 2);
      assert(0 < aggregates[640 + row]);
      assert(aggregates[640 + row] < TYPE_DONE + 1);
      row += 1;
    }
  }

  private ProjectedSourceAggregatePlan projectModule(
    borrow utf8 source,
    long owner,
    long named,
    borrow mut words projected,
    borrow mut words arms,
    borrow mut words fields,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    region arena = new region(/* bytes= */ LOCAL_BYTES, /* allocations= */ 3);
    words aggregates = allocate(arena, DESCRIPTORS);
    words cases = allocate(arena, CASES);
    words members = allocate(arena, MEMBERS);
    SourceAggregateProductPlan plan = materializeSourceAggregateProducts(
      source,
      aggregates,
      cases,
      members
    );
    checkExports(plan, named, aggregates, members);

    ProjectedSourceAggregatePlan result = projectSourceAggregateLayouts(
      source,
      owner,
      plan.aggregateCount,
      plan.caseCount,
      plan.memberCount,
      aggregates,
      cases,
      members,
      projected,
      arms,
      fields,
      starts,
      lengths
    );
    drop(members);
    drop(cases);
    drop(aggregates);
    drop(arena);
    return result;
  }

  private SourceAggregateStringPlan appendNames(
    borrow utf8 source,
    borrow byteview archive,
    long moduleStart,
    long moduleLength,
    long owner,
    long named,
    ProjectedSourceAggregatePlan plan,
    borrow mut words projected,
    borrow mut words localStarts,
    borrow mut words localLengths,
    SourceAggregateStringPlan before,
    borrow mut words ranks,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names
  ) {
    // The projection interleaves fields and cases with their parents. The
    // last rows describe structural types. Omit their source spellings.
    long count = plan.stringCount - (plan.aggregateCount - named);
    SourceAggregateStringPlan copied = appendSourceAggregateStrings(
      source,
      owner,
      count,
      localStarts,
      localLengths,
      before.archiveBytes,
      before.stringCount,
      names,
      ranks,
      starts,
      lengths
    );

    long cursor = copied.archiveBytes;
    long row = 0;
    while (row < named) limit LOCAL_AGGREGATES {
      long local = projected[192 + row];
      assert(-1 < local);
      assert(local < count);
      long target = before.stringCount + local;
      cursor = qualifyExecutableName(
        archive,
        moduleStart,
        moduleLength,
        target,
        target,
        cursor,
        starts,
        lengths,
        names
      );
      row += 1;
    }

    return new SourceAggregateStringPlan(cursor, copied.stringCount);
  }

  /// The body pass owns function, proof and global names. Append an
  /// independent string window for each module that declared a type.
  public ExecutableLayoutPlan linkExecutableLayouts(
    borrow byteview archive,
    long moduleCount,
    borrow mut words order,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words nominals,
    long nameBytes,
    long stringCount,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words descriptors
  ) {
    region pass = new region(/* bytes= */ PASS_BYTES, /* allocations= */ 8);
    words processed = allocate(pass, MODULES);
    words ranks = allocate(pass, MAX_STRINGS);
    words projected = allocate(pass, DESCRIPTORS);
    words arms = allocate(pass, CASES);
    words fields = allocate(pass, MEMBERS);
    words localStarts = allocate(pass, LOCAL_STRINGS);
    words localLengths = allocate(pass, LOCAL_STRINGS);

    CountedAggregateLayoutPlan rows = new CountedAggregateLayoutPlan(0, 0, 0, 0);
    SourceAggregateStringPlan strings = new SourceAggregateStringPlan(nameBytes, stringCount);
    long rank = 0;
    while (rank < moduleCount) limit MODULES {
      long owner = order[rank];
      long named = nominals[owner];
      if (0 < named) {
        region input = new region(/* bytes= */ MAX_SOURCE_STRING_BYTES, /* allocations= */ 1);
        bytes raw = allocateBytes(input, sourceLengths[owner]);
        copyArchiveSource(archive, sourceStarts[owner], raw);
        utf8 source = freezeUtf8(raw);
        ProjectedSourceAggregatePlan local = projectModule(
          source,
          owner,
          named,
          projected,
          arms,
          fields,
          localStarts,
          localLengths
        );

        set(bases, owner, strings.stringCount);
        strings = appendNames(
          source,
          archive,
          moduleStarts[owner],
          moduleLengths[owner],
          owner,
          named,
          local,
          projected,
          localStarts,
          localLengths,
          strings,
          ranks,
          starts,
          lengths,
          names
        );
        drop(source);
        drop(input);

        rows = appendProjectedAggregateLayouts(
          owner,
          rows.moduleCount,
          rows.aggregateCount,
          rows.caseCount,
          rows.memberCount,
          local.aggregateCount,
          local.caseCount,
          local.memberCount,
          projected,
          arms,
          fields,
          processed,
          aggregates,
          cases,
          members
        );
      }

      rank += 1;
    }

    drop(localLengths);
    drop(localStarts);
    drop(fields);
    drop(arms);
    drop(projected);
    drop(ranks);

    words published = allocate(pass, /* length= */ 4096);
    assignFinalAggregateDescriptorRows(
      rows.aggregateCount,
      aggregates,
      processed,
      members,
      descriptors,
      published
    );
    drop(published);
    drop(processed);
    drop(pass);
    return new ExecutableLayoutPlan(
      rows.aggregateCount,
      rows.caseCount,
      strings.stringCount,
      strings.archiveBytes
    );
  }
}
