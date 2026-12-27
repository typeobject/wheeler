//! Projects source aggregate products into descriptor-compatible rows.

module wheeler.compiler.closure.source_aggregate_layouts;

import wheeler.compiler.closure.source_aggregate_strings;
import wheeler.compiler.type_codes;

classical class SourceAggregateLayouts {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_MEMBERS = 256;
  private const long MAX_STRINGS = 512;
  private const long MAX_ARGUMENTS = 1024;
  private const long AGGREGATE_ROWS = 13 * MAX_AGGREGATES;
  private const long CASE_ROWS = 5 * MAX_CASES;
  private const long MEMBER_ROWS = 8 * MAX_MEMBERS;
  private const long DESCRIPTORS = 9 * MAX_AGGREGATES;
  private const long ARMS = 4 * MAX_CASES;
  private const long FIELDS = 4 * MAX_MEMBERS;
  private const long SCRATCH_BYTES = 8 * (DESCRIPTORS + ARMS + FIELDS + 2 * MAX_STRINGS);

  /// An imported member refers to a closure row, independent of local IDs.
  public const long IMPORTED_FIELD = 2;

  private record Counts(long aggregateCount, long caseCount, long memberCount) {}

  /// Reports descriptor-compatible rows and their source-string window.
  public record ProjectedSourceAggregatePlan(
    long aggregateCount,
    long caseCount,
    long memberCount,
    long stringCount
  ) {}

  /// Source rows have up to thirteen columns. Descriptor rows use only a
  /// prefix of those columns. Preserve the other cells in caller storage.
  public void publishAggregateRows(
    words scratch,
    borrow mut words output,
    long stride,
    long count
  ) {
    long size = bufferLength(scratch);
    assert(size < bufferLength(output) + 1);
    assert(0 < stride);
    assert(stride < MAX_ARGUMENTS + 1);
    assert(size % stride == 0);
    assert(size / stride < 14);
    assert(-1 < count);
    assert(count < stride + 1);

    long column = 0;
    while (column < size) limit 13 {
      long row = 0;
      while (row < count) limit MAX_ARGUMENTS {
        set(output, column + row, scratch[column + row]);
        row += 1;
      }

      column += stride;
    }

    drop(scratch);
  }

  /// Local and linked types use the same kind tag above their descriptor ID.
  public long aggregateTypeTag(long kind) {
    if (kind == 1) {
      return TYPE_RECORD;
    }

    if (kind == 2) {
      return TYPE_ARRAY;
    }

    if (kind == 3) {
      return TYPE_SLICE;
    }

    assert(kind == 4);
    return TYPE_VARIANT;
  }

  /// Linked sequences can refer to a nominal in the completed declaration
  /// prefix. Its row sits above all serialized type codes until linking.
  public boolean validSequenceElement(long type) {
    if (type == TYPE_SIGNED) {
      return true;
    }

    if (type == TYPE_BOOLEAN) {
      return true;
    }

    if (type == TYPE_DONE) {
      return true;
    }

    if (type < TYPE_SOURCE_METADATA_SCALE) {
      return false;
    }

    return type - TYPE_SOURCE_METADATA_SCALE < 4096;
  }

  private long memberType(
    long member,
    borrow mut words source,
    long count,
    borrow mut words descriptors
  ) {
    long value = source[1792 + member];
    if (source[1536 + member] == 0) {
      assert(0 < value);
      assert(value < TYPE_DONE + 1);
      return value;
    }

    // The high word exists only in private field products. A decoded
    // 32-bit type can never alias a reference to another module's row.
    assert(-1 < value);
    if (source[1536 + member] == IMPORTED_FIELD) {
      assert(value < 4096);
      return TYPE_SOURCE_METADATA_SCALE + value;
    }

    assert(source[1536 + member] == 1);
    assert(value < count);
    return aggregateTypeTag(descriptors[value]) + descriptors[128 + value];
  }

  private void assignIds(
    long owner,
    long count,
    borrow mut words source,
    borrow mut words descriptors
  ) {
    // Each kind has its own ID space. Finish this pass before resolving
    // the first field so a record can refer to itself or a later variant.
    long records = 0;
    long arrays = 0;
    long slices = 0;
    long variants = 0;
    long row = 0;
    while (row < count) limit MAX_AGGREGATES {
      long kind = source[row];
      long id = 0;
      if (kind == 1) {
        id = records;
        records += 1;
      } else {
        if (kind == 2) {
          id = arrays;
          arrays += 1;
        } else {
          if (kind == 3) {
            id = slices;
            slices += 1;
          } else {
            assert(kind == 4);
            id = variants;
            variants += 1;
          }
        }
      }

      set(descriptors, row, kind);
      set(descriptors, 64 + row, owner);
      set(descriptors, 128 + row, id);
      row += 1;
    }
  }

  private void name(
    long sourceBytes,
    long start,
    long length,
    long row,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    assert(-1 < start);
    assert(0 < length);
    assert(length < sourceBytes - start + 1);
    assert(row < MAX_STRINGS);
    set(starts, row, start);
    set(lengths, row, length);
  }

  private long copyFields(
    long sourceBytes,
    Counts counts,
    long owner,
    long arm,
    long first,
    long count,
    long target,
    long string,
    borrow mut words source,
    borrow mut words descriptors,
    borrow mut words members,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < counts.memberCount - first + 1);
    assert(count < MAX_MEMBERS - target + 1);

    long offset = 0;
    while (offset < count) limit MAX_MEMBERS {
      long row = first + offset;
      assert(source[row] == owner);
      assert(source[256 + row] == arm);
      name(
        sourceBytes,
        source[512 + row],
        source[768 + row],
        string + offset,
        starts,
        lengths
      );
      long type = memberType(row, source, counts.aggregateCount, descriptors);

      long destination = target + offset;
      set(members, destination, owner);
      set(members, 256 + destination, arm);
      set(members, 512 + destination, string + offset);
      set(members, 768 + destination, type);
      offset += 1;
    }

    return count;
  }

  // A variant occupies one descriptor and contributes a run of case
  // names interleaved with field names. Keep both cursors in this walk.
  private ProjectedSourceAggregatePlan copyArms(
    long sourceBytes,
    Counts counts,
    long row,
    long arm,
    long count,
    long field,
    long string,
    borrow mut words sourceCases,
    borrow mut words sourceMembers,
    borrow mut words descriptors,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    assert(-1 < count);
    assert(count < counts.caseCount - arm + 1);
    long end = arm + count;
    while (arm < end) limit MAX_CASES {
      assert(sourceCases[arm] == row);
      name(
        sourceBytes,
        sourceCases[128 + arm],
        sourceCases[256 + arm],
        string,
        starts,
        lengths
      );
      set(cases, arm, row);
      set(cases, 128 + arm, string);
      set(cases, 256 + arm, field);
      string += 1;

      long width = copyFields(
        sourceBytes,
        counts,
        row,
        arm,
        sourceCases[384 + arm],
        sourceCases[512 + arm],
        field,
        string,
        sourceMembers,
        descriptors,
        members,
        starts,
        lengths
      );
      set(cases, 384 + arm, width);
      field += width;
      string += width;
      arm += 1;
    }

    return new ProjectedSourceAggregatePlan(row + 1, arm, field, string);
  }

  private ProjectedSourceAggregatePlan project(
    long sourceBytes,
    Counts counts,
    borrow mut words source,
    borrow mut words sourceCases,
    borrow mut words sourceMembers,
    borrow mut words descriptors,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long arm = 0;
    long field = 0;
    long string = 0;
    long row = 0;
    while (row < counts.aggregateCount) limit MAX_AGGREGATES {
      name(sourceBytes, source[64 + row], source[128 + row], string, starts, lengths);
      set(descriptors, 192 + row, string);
      set(descriptors, 256 + row, arm);
      set(descriptors, 384 + row, field);
      string += 1;

      long kind = source[row];
      if (kind == 1) {
        long size = copyFields(
          sourceBytes,
          counts,
          row,
          -1,
          source[320 + row],
          source[384 + row],
          field,
          string,
          sourceMembers,
          descriptors,
          members,
          starts,
          lengths
        );
        field += size;
        string += size;
      } else {
        if (kind == 4) {
          assert(source[192 + row] == arm);
          ProjectedSourceAggregatePlan next = copyArms(
            sourceBytes,
            counts,
            row,
            arm,
            source[256 + row],
            field,
            string,
            sourceCases,
            sourceMembers,
            descriptors,
            cases,
            members,
            starts,
            lengths
          );
          arm = next.caseCount;
          field = next.memberCount;
          string = next.stringCount;
        } else {
          // An array or slice adds one unnamed member to the descriptor.
          // This cell has no counterpart in the source field table.
          assert(field < MAX_MEMBERS);
          long element = source[640 + row];
          assert(validSequenceElement(element));
          set(members, field, row);
          set(members, 256 + field, -1);
          set(members, 512 + field, -1);
          set(members, 768 + field, element);
          if (kind == 2) {
            set(descriptors, 512 + row, source[704 + row]);
          }

          field += 1;
        }
      }

      set(descriptors, 320 + row, arm - descriptors[256 + row]);
      set(descriptors, 448 + row, field - descriptors[384 + row]);
      row += 1;
    }

    assert(arm == counts.caseCount);
    return new ProjectedSourceAggregatePlan(row, arm, field, string);
  }

  /// Projects a complete set of validated source declarations before publishing any row.
  public ProjectedSourceAggregatePlan projectSourceAggregateLayouts(
    borrow utf8 source,
    long moduleOwner,
    long aggregateCount,
    long caseCount,
    long memberCount,
    borrow mut words sourceAggregates,
    borrow mut words sourceCases,
    borrow mut words sourceMembers,
    borrow mut words projectedAggregates,
    borrow mut words projectedCases,
    borrow mut words projectedMembers,
    borrow mut words stringStarts,
    borrow mut words stringLengths
  ) {
    assert(-1 < moduleOwner);
    assert(moduleOwner < 512);
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(-1 < caseCount);
    assert(caseCount < MAX_CASES + 1);
    assert(-1 < memberCount);
    assert(memberCount < MAX_MEMBERS + 1);
    assert(bufferLength(sourceAggregates) == AGGREGATE_ROWS);
    assert(bufferLength(sourceCases) == CASE_ROWS);
    assert(bufferLength(sourceMembers) == MEMBER_ROWS);
    assert(bufferLength(projectedAggregates) == AGGREGATE_ROWS);
    assert(bufferLength(projectedCases) == CASE_ROWS);
    assert(bufferLength(projectedMembers) == MEMBER_ROWS);
    assert(bufferLength(stringStarts) == MAX_STRINGS);
    assert(bufferLength(stringLengths) == MAX_STRINGS);

    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 5);
    words descriptors = allocate(scratch, DESCRIPTORS);
    words cases = allocate(scratch, ARMS);
    words members = allocate(scratch, FIELDS);
    words starts = allocate(scratch, MAX_STRINGS);
    words lengths = allocate(scratch, MAX_STRINGS);
    assignIds(moduleOwner, aggregateCount, sourceAggregates, descriptors);
    Counts counts = new Counts(aggregateCount, caseCount, memberCount);
    ProjectedSourceAggregatePlan result = project(
      bufferLength(source),
      counts,
      sourceAggregates,
      sourceCases,
      sourceMembers,
      descriptors,
      cases,
      members,
      starts,
      lengths
    );

    publishAggregateRows(descriptors, projectedAggregates, MAX_AGGREGATES, aggregateCount);
    publishAggregateRows(cases, projectedCases, MAX_CASES, result.caseCount);
    publishAggregateRows(members, projectedMembers, MAX_MEMBERS, result.memberCount);
    publishAggregateRows(starts, stringStarts, MAX_STRINGS, result.stringCount);
    publishAggregateRows(lengths, stringLengths, MAX_STRINGS, result.stringCount);
    drop(scratch);
    return result;
  }
}
