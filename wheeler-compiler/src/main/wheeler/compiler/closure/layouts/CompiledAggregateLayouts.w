//! Indexes aggregate layouts without exposing rows from an incomplete artifact.

module wheeler.compiler.closure.compiled_aggregate_layouts;

import wheeler.compiler.artifact_directory;
import wheeler.core.encoding.binary;

classical class CompiledAggregateLayouts {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_MEMBERS = 256;
  private const long AGGREGATE_ROWS = 9 * MAX_AGGREGATES;
  private const long CASE_ROWS = 4 * MAX_CASES;
  private const long MEMBER_ROWS = 4 * MAX_MEMBERS;
  private const long STAGING_BYTES = (AGGREGATE_ROWS + CASE_ROWS + MEMBER_ROWS) * 8;

  /// The three active prefixes share local aggregate and case coordinates.
  public record CompiledAggregatePlan(long aggregateCount, long caseCount, long memberCount) {}

  private record LayoutCursor(long offset, long aggregates, long cases, long members) {}

  private void descriptor(
    borrow mut words rows,
    LayoutCursor first,
    long kind,
    long owner,
    long typeId,
    long name,
    long cases,
    long members,
    long extent
  ) {
    long row = first.aggregates;
    set(rows, row, kind);
    set(rows, 64 + row, owner);
    set(rows, 128 + row, typeId);
    set(rows, 192 + row, name);
    set(rows, 256 + row, first.cases);
    set(rows, 320 + row, cases);
    set(rows, 384 + row, first.members);
    set(rows, 448 + row, members);
    set(rows, 512 + row, extent);
  }

  // Records and variant cases serialize the same name/type pairs. A case
  // index of -1 distinguishes a record field from the first variant arm.
  private long fields(
    borrow byteview artifact,
    long cursor,
    long end,
    long strings,
    long aggregate,
    long arm,
    long first,
    long count,
    borrow mut words members
  ) {
    assert(count < MAX_MEMBERS - first + 1);
    assert(artifactRange(cursor, count * 8, end));
    long index = 0;
    while (index < count) limit MAX_MEMBERS {
      long name = readUnsigned(artifact, cursor, 4);
      assert(name < strings);
      long row = first + index;
      set(members, row, aggregate);
      set(members, 256 + row, arm);
      set(members, 512 + row, name);
      set(members, 768 + row, readUnsigned(artifact, cursor + 4, 4));
      cursor += 8;
      index += 1;
    }

    return cursor;
  }

  private LayoutCursor records(
    borrow byteview artifact,
    Section types,
    long owner,
    long strings,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    // The globals prefix is separate from every local type ID space.
    long end = types.start + types.length;
    assert(3 < types.length);
    long globals = readUnsigned(artifact, types.start, 4);
    assert(globals < 4097);
    long cursor = types.start + 4 + globals * 16;
    assert(artifactRange(cursor, 4, end));
    long count = readUnsigned(artifact, cursor, 4);
    assert(count < MAX_AGGREGATES + 1);
    cursor += 4;

    long row = 0;
    long member = 0;
    while (row < count) limit MAX_AGGREGATES {
      assert(artifactRange(cursor, 12, end));
      long typeId = readUnsigned(artifact, cursor, 4);
      long name = readUnsigned(artifact, cursor + 4, 4);
      long size = readUnsigned(artifact, cursor + 8, 4);
      assert(name < strings);

      LayoutCursor first = new LayoutCursor(cursor, row, 0, member);
      cursor = fields(artifact, cursor + 12, end, strings, row, -1, member, size, members);
      descriptor(aggregates, first, 1, owner, typeId, name, 0, size, 0);
      member += size;
      row += 1;
    }

    return new LayoutCursor(cursor, row, 0, member);
  }

  // Each array or slice contributes one unnamed element type. Only an
  // array has a serialized extent. Both tables follow the record fields.
  private LayoutCursor sequences(
    borrow byteview artifact,
    LayoutCursor first,
    long end,
    long owner,
    long kind,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    long cursor = first.offset;
    assert(artifactRange(cursor, 4, end));
    long count = readUnsigned(artifact, cursor, 4);
    assert(count < MAX_AGGREGATES - first.aggregates + 1);
    assert(count < MAX_MEMBERS - first.members + 1);
    cursor += 4;

    long width = 8;
    if (kind == 2) {
      width = 12;
    }

    assert(artifactRange(cursor, count * width, end));
    long index = 0;
    while (index < count) limit MAX_AGGREGATES {
      long row = first.aggregates + index;
      long member = first.members + index;
      long typeId = readUnsigned(artifact, cursor, 4);
      long extent = -1;
      if (kind == 2) {
        extent = readUnsigned(artifact, cursor + 8, 4);
      }

      LayoutCursor position = new LayoutCursor(cursor, row, 0, member);
      descriptor(aggregates, position, kind, owner, typeId, -1, 0, 1, extent);
      set(members, member, row);
      set(members, 256 + member, -1);
      set(members, 512 + member, -1);
      set(members, 768 + member, readUnsigned(artifact, cursor + 4, 4));
      cursor += width;
      index += 1;
    }

    return new LayoutCursor(cursor, first.aggregates + count, 0, first.members + count);
  }

  private LayoutCursor variant(
    borrow byteview artifact,
    LayoutCursor first,
    long end,
    long owner,
    long strings,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    long cursor = first.offset;
    assert(artifactRange(cursor, 12, end));
    long typeId = readUnsigned(artifact, cursor, 4);
    long name = readUnsigned(artifact, cursor + 4, 4);
    long count = readUnsigned(artifact, cursor + 8, 4);
    assert(name < strings);
    assert(count < MAX_CASES - first.cases + 1);
    cursor += 12;

    long member = first.members;
    long index = 0;
    while (index < count) limit MAX_CASES {
      assert(artifactRange(cursor, 8, end));
      long armName = readUnsigned(artifact, cursor, 4);
      long size = readUnsigned(artifact, cursor + 4, 4);
      assert(armName < strings);

      long row = first.cases + index;
      cursor = fields(
        artifact,
        cursor + 8,
        end,
        strings,
        first.aggregates,
        row,
        member,
        size,
        members
      );
      set(cases, row, first.aggregates);
      set(cases, 128 + row, armName);
      set(cases, 256 + row, member);
      set(cases, 384 + row, size);
      member += size;
      index += 1;
    }

    descriptor(aggregates, first, 4, owner, typeId, name, count, member - first.members, 0);
    return new LayoutCursor(cursor, first.aggregates + 1, first.cases + count, member);
  }

  private CompiledAggregatePlan stageLayouts(
    borrow byteview artifact,
    long length,
    long owner,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    Section names = artifactSection(artifact, length, 6, 2);
    Section types = artifactSection(artifact, length, 6, 3);
    Section variants = artifactSection(artifact, length, 6, 4);
    assert(3 < names.length);
    long strings = readUnsigned(artifact, names.start, 4);
    long end = types.start + types.length;
    LayoutCursor position = records(artifact, types, owner, strings, aggregates, members);
    position = sequences(artifact, position, end, owner, 2, aggregates, members);
    position = sequences(artifact, position, end, owner, 3, aggregates, members);
    assert(position.offset == end);

    // Variant bytes begin in their own section. Aggregate and member IDs
    // continue where the slices ended, while the first case starts at zero.
    assert(3 < variants.length);
    end = variants.start + variants.length;
    long count = readUnsigned(artifact, variants.start, 4);
    assert(count < MAX_AGGREGATES - position.aggregates + 1);
    position = new LayoutCursor(variants.start + 4, position.aggregates, 0, position.members);
    long index = 0;
    while (index < count) limit MAX_AGGREGATES {
      position = variant(
        artifact,
        position,
        end,
        owner,
        strings,
        aggregates,
        cases,
        members
      );
      index += 1;
    }

    assert(position.offset == end);
    return new CompiledAggregatePlan(position.aggregates, position.cases, position.members);
  }

  /// Stages all layouts before a late case can invalidate an earlier record.
  public CompiledAggregatePlan indexCompiledAggregateLayouts(
    borrow byteview artifact,
    long artifactLength,
    long owner,
    borrow mut words aggregateRows,
    borrow mut words caseRows,
    borrow mut words memberRows
  ) {
    assert(-1 < owner);
    assert(bufferLength(aggregateRows) == AGGREGATE_ROWS);
    assert(bufferLength(caseRows) == CASE_ROWS);
    assert(bufferLength(memberRows) == MEMBER_ROWS);

    region scratch = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 3);
    words aggregates = allocate(scratch, AGGREGATE_ROWS);
    words cases = allocate(scratch, CASE_ROWS);
    words members = allocate(scratch, MEMBER_ROWS);
    CompiledAggregatePlan plan = stageLayouts(
      artifact,
      artifactLength,
      owner,
      aggregates,
      cases,
      members
    );
    publishArtifactColumns(aggregates, aggregateRows, MAX_AGGREGATES, plan.aggregateCount);
    publishArtifactColumns(cases, caseRows, MAX_CASES, plan.caseCount);
    publishArtifactColumns(members, memberRows, MAX_MEMBERS, plan.memberCount);
    drop(scratch);
    return plan;
  }
}
