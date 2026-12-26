//! Binds each projection to its record, variant arm, array or slice.

module wheeler.compiler.closure.aggregate_projection_targets;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.storage_opcodes;

classical class AggregateProjectionTargets {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_MEMBERS = 256;
  private const long MAX_OPERATIONS = 256;
  private const long TARGET_ROWS = 4 * MAX_OPERATIONS;

  private boolean bindField(
    borrow utf8 source,
    long operation,
    borrow mut words operations,
    long owner,
    long tag,
    borrow mut words aggregates,
    long caseCount,
    borrow mut words cases,
    long memberCount,
    borrow mut words members,
    borrow mut words targets
  ) {
    long arm = -1;
    long first = aggregates[320 + owner];
    long count = aggregates[384 + owner];
    if (aggregates[owner] == 1) {
      set(targets, operation, OPCODE_RECORD_GET);
    } else {
      if (aggregates[owner] != 4) {
        return false;
      }

      // A variant uses relative tags in instructions and absolute case
      // rows in its source table. Validate both windows before rebasing.
      long base = aggregates[192 + owner];
      long size = aggregates[256 + owner];
      if (aggregateWindow(base, size, caseCount) == false) {
        return false;
      }

      if (aggregateWindow(tag, 1, size) == false) {
        return false;
      }

      arm = base + tag;
      if (cases[arm] != owner) {
        return false;
      }

      first = cases[384 + arm];
      count = cases[512 + arm];
      set(targets, operation, OPCODE_VARIANT_GET);
      set(targets, 512 + operation, tag);
    }

    if (aggregateWindow(first, count, memberCount) == false) {
      return false;
    }

    long field = aggregateNameRow(
      source,
      operations[768 + operation],
      operations[1024 + operation],
      members,
      2 * MAX_MEMBERS,
      MAX_MEMBERS,
      first,
      count
    );
    if (field < 0) {
      return false;
    }

    if (members[field] != owner) {
      return false;
    }

    if (members[256 + field] != arm) {
      return false;
    }

    set(targets, 768 + operation, field - first);
    return true;
  }

  private boolean bindIndex(long operation, long kind, borrow mut words targets) {
    if (kind == 2) {
      set(targets, operation, OPCODE_ARRAY_GET);
      return true;
    }

    if (kind == 3) {
      set(targets, operation, OPCODE_SLICE_GET);
      return true;
    }

    return false;
  }

  /// A late invalid owner or field leaves the entire target table untouched.
  public boolean resolveLocalAggregateProjectionTargets(
    borrow utf8 source,
    long operationCount,
    borrow mut words operationRows,
    long aggregateCount,
    borrow mut words aggregateRows,
    long caseCount,
    borrow mut words caseRows,
    long memberCount,
    borrow mut words memberRows,
    borrow mut words ownerAggregateRows,
    borrow mut words ownerCaseRows,
    borrow mut words targetRows
  ) {
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(aggregateWindow(0, aggregateCount, MAX_AGGREGATES));
    assert(aggregateWindow(0, caseCount, MAX_CASES));
    assert(aggregateWindow(0, memberCount, MAX_MEMBERS));
    assert(bufferLength(operationRows) == 8 * MAX_OPERATIONS);
    assert(bufferLength(aggregateRows) == 13 * MAX_AGGREGATES);
    assert(bufferLength(caseRows) == 5 * MAX_CASES);
    assert(bufferLength(memberRows) == 8 * MAX_MEMBERS);
    assert(bufferLength(ownerAggregateRows) == MAX_OPERATIONS);
    assert(bufferLength(ownerCaseRows) == MAX_OPERATIONS);
    assert(bufferLength(targetRows) == TARGET_ROWS);

    region scratch = new region(/* bytes= */ 8192, /* allocations= */ 1);
    words targets = allocate(scratch, TARGET_ROWS);
    boolean valid = true;
    long row = 0;
    while (row < operationCount) limit MAX_OPERATIONS {
      set(targets, 256 + row, -1);
      set(targets, 512 + row, -1);
      set(targets, 768 + row, -1);
      long kind = operationRows[row];
      if (aggregateOperationKind(kind) == false) {
        valid = false;
        break;
      }

      boolean projection = kind == 3;
      if (kind == 4) {
        projection = true;
      }

      if (projection) {
        long owner = ownerAggregateRows[row];
        if (aggregateWindow(owner, 1, aggregateCount) == false) {
          valid = false;
          break;
        }

        set(targets, 256 + row, owner);
        if (kind == 3) {
          valid = bindField(
            source,
            row,
            operationRows,
            owner,
            ownerCaseRows[row],
            aggregateRows,
            caseCount,
            caseRows,
            memberCount,
            memberRows,
            targets
          );
        } else {
          valid = bindIndex(row, aggregateRows[owner], targets);
        }

        if (valid == false) {
          break;
        }
      }

      row += 1;
    }

    if (valid) {
      publishAggregateRows(targets, targetRows, MAX_OPERATIONS, operationCount);
    } else {
      drop(targets);
    }

    drop(scratch);
    return valid;
  }
}
