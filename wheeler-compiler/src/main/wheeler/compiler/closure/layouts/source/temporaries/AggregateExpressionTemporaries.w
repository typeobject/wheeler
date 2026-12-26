//! Assigns frontend locals to nested aggregate expressions in evaluation order.

module wheeler.compiler.closure.aggregate_expression_temporaries;

import wheeler.compiler.closure.source_aggregate_syntax;

classical class AggregateExpressionTemporaries {
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_LOCALS = 256;
  private const long MAX_OPERATIONS = 256;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long MAX_STATEMENTS = 4096;
  private const long MAX_VALUES = 1024;
  private const long OPERATION_ROWS = 2048;
  private const long STATEMENT_ROWS = 24576;
  private const long VALUE_ROWS = 7168;

  /// Reports the complete frontend value extent and appended temporary count.
  public record AggregateExpressionTemporaryPlan(
    long valueCount,
    long temporaryCount,
    boolean valid
  ) {}

  private boolean validRange(long start, long length) {
    if (length < 1) {
      return false;
    }

    return aggregateWindow(start, length, MAX_SOURCE_BYTES);
  }

  private boolean contains(long first, long size, long start, long length) {
    if (start < first) {
      return false;
    }

    return start + length < first + size + 1;
  }

  /// Returns the only statement containing the expression, or -1. Both
  /// temporary allocation and binding must select the same source ordinal.
  public long aggregateContainingStatement(
    long count,
    borrow mut words rows,
    long start,
    long length
  ) {
    if (validRange(start, length) == false) {
      return -1;
    }

    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_STATEMENTS {
      long first = rows[16384 + row];
      long size = rows[20480 + row];
      if (validRange(first, size) == false) {
        return -1;
      }

      if (contains(first, size, start, length)) {
        if (-1 < selected) {
          return -1;
        }

        selected = row;
      }

      row += 1;
    }

    return selected;
  }

  /// A destination can establish its own function. Pass -1 for that lookup.
  /// A missing definition returns -1. Ambiguity returns -2 and must never
  /// fall through to name lookup.
  public long aggregateDefinitionRow(
    long count,
    borrow mut words rows,
    long function,
    long start,
    long length
  ) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (rows[5120 + row] == start) {
        if (rows[6144 + row] == length) {
          boolean matches = function == -1;
          if (rows[row] == function) {
            matches = true;
          }

          if (matches) {
            if (-1 < selected) {
              return -2;
            }

            selected = row;
          }
        }
      }

      row += 1;
    }

    return selected;
  }

  // In evaluation order a later operation either starts after this one
  // or encloses it. The first enclosing row is the parent. Its own pass
  // checks all later rows, so a crossing or duplicate cannot hide here.
  private long parent(long row, long count, borrow mut words rows) {
    long start = rows[1280 + row];
    long length = rows[1536 + row];
    long next = row + 1;
    while (next < count) limit MAX_OPERATIONS {
      long first = rows[1280 + next];
      long size = rows[1536 + next];
      if (first < start + length) {
        if (size < length + 1) {
          return -2;
        }

        if (contains(first, size, start, length) == false) {
          return -2;
        }

        return next;
      }

      next += 1;
    }

    return -1;
  }

  // The primitive frontend records a whole declaration. Narrow just its
  // definition to the outer expression so the binding pass can find it.
  private boolean narrow(
    long count,
    borrow mut words rows,
    long function,
    long start,
    long length
  ) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (rows[row] == function) {
        long first = rows[5120 + row];
        long size = rows[6144 + row];
        if (validRange(first, size) == false) {
          return false;
        }

        if (contains(first, size, start, length)) {
          if (-1 < selected) {
            return false;
          }

          selected = row;
        }
      }

      row += 1;
    }

    if (selected < 0) {
      return false;
    }

    set(rows, 5120 + selected, start);
    set(rows, 6144 + selected, length);
    return true;
  }

  private long stage(
    long count,
    borrow mut words operations,
    long statementCount,
    borrow mut words statements,
    long valueCount,
    borrow mut words values,
    borrow mut words locals
  ) {
    // A nested operation can refer to the last row. Check every extent
    // before comparing the ends of any two expressions.
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long first = operations[1280 + row];
      long size = operations[1536 + row];
      if (validRange(first, size) == false) {
        return -1;
      }

      long name = operations[256 + row];
      long width = operations[512 + row];
      if (validRange(name, width) == false) {
        return -1;
      }

      if (contains(first, size, name, width) == false) {
        return -1;
      }

      row += 1;
    }

    long next = valueCount;
    row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long start = operations[1280 + row];
      long length = operations[1536 + row];
      long statement = aggregateContainingStatement(statementCount, statements, start, length);
      if (statement < 0) {
        return -1;
      }

      long function = statements[statement];
      if (function < 0) {
        return -1;
      }

      if (MAX_FUNCTIONS - 1 < function) {
        return -1;
      }

      if (statements[8192 + statement] < 0) {
        return -1;
      }

      long enclosing = parent(row, count, operations);
      if (enclosing == -2) {
        return -1;
      }

      long definition = aggregateDefinitionRow(next, values, function, start, length);
      if (definition == -2) {
        return -1;
      }

      if (definition == -1) {
        if (-1 < enclosing) {
          long local = locals[function];
          if (local < 0) {
            return -1;
          }

          if (MAX_LOCALS - 1 < local) {
            return -1;
          }

          if (next == MAX_VALUES) {
            return -1;
          }

          set(values, next, function);
          set(values, 1024 + next, operations[256 + row]);
          set(values, 2048 + next, operations[512 + row]);
          set(values, 3072 + next, local);
          set(values, 4096 + next, statements[8192 + statement]);
          set(values, 5120 + next, start);
          set(values, 6144 + next, length);
          set(locals, function, local + 1);
          next += 1;
        } else {
          if (narrow(next, values, function, start, length) == false) {
            return -1;
          }
        }
      }

      row += 1;
    }

    return next;
  }

  private void copy(long columns, long count, borrow mut words source, borrow mut words target) {
    long column = 0;
    while (column < columns) limit 7 {
      long start = column * MAX_VALUES;
      long row = start;
      while (row < start + count) limit MAX_VALUES {
        set(target, row, source[row]);
        row += 1;
      }

      column += 1;
    }
  }

  /// Appends one local for each nested operation not already named by the frontend.
  public AggregateExpressionTemporaryPlan appendAggregateExpressionTemporaries(
    long operationCount,
    borrow mut words operationRows,
    long statementCount,
    borrow mut words statementRows,
    long valueCount,
    borrow mut words valueRows,
    borrow mut words functionLocalCounts
  ) {
    assert(-1 < operationCount);
    assert(operationCount < MAX_OPERATIONS + 1);
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(-1 < statementCount);
    assert(statementCount < MAX_STATEMENTS + 1);
    assert(bufferLength(statementRows) == STATEMENT_ROWS);
    assert(-1 < valueCount);
    assert(valueCount < MAX_VALUES + 1);
    assert(bufferLength(valueRows) == VALUE_ROWS);
    assert(bufferLength(functionLocalCounts) == MAX_FUNCTIONS);

    region staging = new region(/* bytes= */ 57856, /* allocations= */ 2);
    words values = allocate(staging, VALUE_ROWS);
    words locals = allocate(staging, MAX_FUNCTIONS);
    copy(7, valueCount, valueRows, values);
    copy(1, MAX_FUNCTIONS, functionLocalCounts, locals);

    long next = stage(
      operationCount,
      operationRows,
      statementCount,
      statementRows,
      valueCount,
      values,
      locals
    );
    if (-1 < next) {
      copy(7, next, values, valueRows);
      copy(1, MAX_FUNCTIONS, locals, functionLocalCounts);
    }

    drop(locals);
    drop(values);
    drop(staging);
    if (next < 0) {
      return new AggregateExpressionTemporaryPlan(valueCount, 0, false);
    }

    return new AggregateExpressionTemporaryPlan(next, next - valueCount, true);
  }
}
