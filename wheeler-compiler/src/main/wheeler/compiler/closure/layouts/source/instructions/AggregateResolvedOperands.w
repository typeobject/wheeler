//! Assembles resolved aggregate instruction operands from counted source products.

module wheeler.compiler.closure.aggregate_resolved_operands;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.storage_opcodes;

classical class AggregateResolvedOperands {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_ARGUMENTS = 1024;
  private const long MAX_CASES = 128;
  private const long MAX_LOCALS = 256;
  private const long MAX_MEMBERS = 256;
  private const long MAX_OPERATIONS = 256;
  private const long RESOLVED_ROWS = 6 * MAX_OPERATIONS;

  // Argument rows belong to one operation at a time. Validate the entire
  // run before a constructor uses its first local as a window base.
  private long argumentEnd(
    long operation,
    long first,
    long count,
    borrow mut words rows,
    borrow mut words locals
  ) {
    long row = first;
    while (row < count) limit MAX_ARGUMENTS {
      if (rows[row] != operation) {
        break;
      }

      if (rows[MAX_ARGUMENTS + row] != row - first) {
        return -1;
      }

      if (aggregateWindow(locals[row], 1, MAX_LOCALS) == false) {
        return -1;
      }

      row += 1;
    }

    return row;
  }

  private boolean constructor(
    long row,
    long kind,
    long first,
    long end,
    borrow mut words locals,
    borrow mut words targets,
    borrow mut words output
  ) {
    long opcode = targets[row];
    long descriptor = targets[256 + row];
    if (aggregateWindow(descriptor, 1, MAX_AGGREGATES) == false) {
      return false;
    }

    // A variant carries its tag before the payload window. Empty windows
    // use base zero even when the last argument occupies the final row.
    long window = 768 + row;
    if (kind == 2) {
      if (opcode != OPCODE_VARIANT_NEW) {
        return false;
      }

      long tag = targets[512 + row];
      if (aggregateWindow(tag, 1, MAX_CASES) == false) {
        return false;
      }

      set(output, window, tag);
      window += MAX_OPERATIONS;
    } else {
      if (opcode != OPCODE_RECORD_NEW) {
        if (opcode != OPCODE_ARRAY_NEW) {
          return false;
        }
      }
    }

    if (first < end) {
      long base = locals[first];
      long argument = first + 1;
      while (argument < end) limit MAX_ARGUMENTS {
        if (locals[argument] != base + (argument - first)) {
          return false;
        }

        argument += 1;
      }

      set(output, window, base);
    }

    set(output, row, opcode);
    set(output, 512 + row, descriptor);
    set(output, window + MAX_OPERATIONS, end - first);
    return true;
  }

  private boolean projection(
    long row,
    long kind,
    long first,
    long count,
    long owner,
    borrow mut words locals,
    borrow mut words targets,
    borrow mut words output
  ) {
    if (aggregateWindow(owner, 1, MAX_LOCALS) == false) {
      return false;
    }

    long opcode = targets[row];
    set(output, row, opcode);
    set(output, 512 + row, owner);
    if (kind == 4) {
      if (count != 1) {
        return false;
      }

      set(output, 768 + row, locals[first]);
      if (opcode == OPCODE_ARRAY_GET) {
        return true;
      }

      return opcode == OPCODE_SLICE_GET;
    }

    if (count != 0) {
      return false;
    }

    long field = targets[768 + row];
    if (aggregateWindow(field, 1, MAX_MEMBERS) == false) {
      return false;
    }

    if (opcode == OPCODE_RECORD_GET) {
      set(output, 768 + row, field);
      return true;
    }

    if (opcode != OPCODE_VARIANT_GET) {
      return false;
    }

    long tag = targets[512 + row];
    if (aggregateWindow(tag, 1, MAX_CASES) == false) {
      return false;
    }

    set(output, 768 + row, tag);
    set(output, 1024 + row, field);
    return true;
  }

  private boolean stage(
    long count,
    borrow mut words operations,
    long argumentCount,
    borrow mut words arguments,
    borrow mut words locals,
    borrow mut words constructors,
    borrow mut words projections,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words slices,
    borrow mut words output
  ) {
    long first = 0;
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      if (operations[1792 + row] != first) {
        return false;
      }

      long end = argumentEnd(row, first, argumentCount, arguments, locals);
      if (end < 0) {
        return false;
      }

      long kind = operations[row];
      if (aggregateOperationKind(kind) == false) {
        return false;
      }

      long destination = destinations[row];
      if (aggregateWindow(destination, 1, MAX_LOCALS) == false) {
        return false;
      }

      set(output, 256 + row, destination);
      if (kind < 3) {
        if (
          constructor(row, kind, first, end, locals, constructors, output) == false
        ) {
          return false;
        }
      } else {
        if (kind == 5) {
          // Slice operands are separate locals and need not be adjacent.
          if (end - first != 3) {
            return false;
          }

          if (aggregateWindow(slices[row], 1, MAX_AGGREGATES) == false) {
            return false;
          }

          set(output, row, OPCODE_SLICE_NEW);
          set(output, 512 + row, slices[row]);
          set(output, 768 + row, locals[first]);
          set(output, 1024 + row, locals[first + 1]);
          set(output, 1280 + row, locals[first + 2]);
        } else {
          if (
            projection(
              row,
              kind,
              first,
              end - first,
              owners[row],
              locals,
              projections,
              output
            ) == false
          ) {
            return false;
          }
        }
      }

      first = end;
      row += 1;
    }

    return first == argumentCount;
  }

  /// Publishes exact canonical operands only after every source product joins.
  public boolean assembleAggregateResolvedOperands(
    long operationCount,
    borrow mut words operationRows,
    long argumentCount,
    borrow mut words argumentRows,
    borrow mut words argumentLocals,
    borrow mut words constructorTargets,
    borrow mut words projectionTargets,
    borrow mut words destinationLocals,
    borrow mut words ownerLocals,
    borrow mut words sliceDescriptors,
    borrow mut words resolvedRows
  ) {
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(aggregateWindow(0, argumentCount, MAX_ARGUMENTS));
    assert(bufferLength(operationRows) == 8 * MAX_OPERATIONS);
    assert(bufferLength(argumentRows) == 4 * MAX_ARGUMENTS);
    assert(bufferLength(argumentLocals) == MAX_ARGUMENTS);
    assert(bufferLength(constructorTargets) == 3 * MAX_OPERATIONS);
    assert(bufferLength(projectionTargets) == 4 * MAX_OPERATIONS);
    assert(bufferLength(destinationLocals) == MAX_OPERATIONS);
    assert(bufferLength(ownerLocals) == MAX_OPERATIONS);
    assert(bufferLength(sliceDescriptors) == MAX_OPERATIONS);
    assert(bufferLength(resolvedRows) == RESOLVED_ROWS);

    region scratch = new region(/* bytes= */ 12288, /* allocations= */ 1);
    words staged = allocate(scratch, RESOLVED_ROWS);
    boolean valid = stage(
      operationCount,
      operationRows,
      argumentCount,
      argumentRows,
      argumentLocals,
      constructorTargets,
      projectionTargets,
      destinationLocals,
      ownerLocals,
      sliceDescriptors,
      staged
    );
    if (valid) {
      publishAggregateRows(staged, resolvedRows, MAX_OPERATIONS, operationCount);
    } else {
      drop(staged);
    }

    drop(scratch);
    return valid;
  }
}
