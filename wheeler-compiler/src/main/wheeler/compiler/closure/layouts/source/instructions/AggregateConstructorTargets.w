//! Binds record, array and variant constructors to local descriptor rows.

module wheeler.compiler.closure.aggregate_constructor_targets;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.storage_opcodes;

classical class AggregateConstructorTargets {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_OPERATIONS = 256;
  private const long TARGET_ROWS = 3 * MAX_OPERATIONS;

  private boolean bindConstructor(
    borrow utf8 source,
    long operation,
    borrow mut words operations,
    long aggregateCount,
    borrow mut words aggregates,
    long caseCount,
    borrow mut words cases,
    borrow mut words targets
  ) {
    long owner = aggregateNameRow(
      source,
      operations[256 + operation],
      operations[512 + operation],
      aggregates,
      MAX_AGGREGATES,
      MAX_AGGREGATES,
      0,
      aggregateCount
    );
    if (owner < 0) {
      return false;
    }

    set(targets, 256 + operation, owner);
    long kind = aggregates[owner];
    if (operations[operation] == 1) {
      if (kind == 1) {
        set(targets, operation, OPCODE_RECORD_NEW);
        return true;
      }

      if (kind == 2) {
        set(targets, operation, OPCODE_ARRAY_NEW);
        return true;
      }

      return false;
    }

    // Case names are local to one variant. The instruction carries a tag
    // relative to that variant, independent of all preceding case tables.
    if (kind != 4) {
      return false;
    }

    long first = aggregates[192 + owner];
    long count = aggregates[256 + owner];
    if (aggregateWindow(first, count, caseCount) == false) {
      return false;
    }

    long arm = aggregateNameRow(
      source,
      operations[768 + operation],
      operations[1024 + operation],
      cases,
      MAX_CASES,
      MAX_CASES,
      first,
      count
    );
    if (arm < 0) {
      return false;
    }

    if (cases[arm] != owner) {
      return false;
    }

    set(targets, operation, OPCODE_VARIANT_NEW);
    set(targets, 512 + operation, arm - first);
    return true;
  }

  /// Publishes all constructor targets together. Other operations keep
  /// the missing descriptor and tag so descriptor zero stays usable.
  public boolean resolveLocalAggregateConstructorTargets(
    borrow utf8 source,
    long operationCount,
    borrow mut words operationRows,
    long aggregateCount,
    borrow mut words aggregateRows,
    long caseCount,
    borrow mut words caseRows,
    borrow mut words targetRows
  ) {
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(aggregateWindow(0, aggregateCount, MAX_AGGREGATES));
    assert(aggregateWindow(0, caseCount, MAX_CASES));
    assert(bufferLength(operationRows) == 8 * MAX_OPERATIONS);
    assert(bufferLength(aggregateRows) == 13 * MAX_AGGREGATES);
    assert(bufferLength(caseRows) == 5 * MAX_CASES);
    assert(bufferLength(targetRows) == TARGET_ROWS);

    region scratch = new region(/* bytes= */ 6144, /* allocations= */ 1);
    words targets = allocate(scratch, TARGET_ROWS);
    boolean valid = true;
    long row = 0;
    while (row < operationCount) limit MAX_OPERATIONS {
      set(targets, 256 + row, -1);
      set(targets, 512 + row, -1);
      long kind = operationRows[row];
      if (aggregateOperationKind(kind) == false) {
        valid = false;
        break;
      }

      if (kind < 3) {
        valid = bindConstructor(
          source,
          row,
          operationRows,
          aggregateCount,
          aggregateRows,
          caseCount,
          caseRows,
          targets
        );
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
