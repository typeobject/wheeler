//! Joins original aggregate ranges to frontend values before instruction placement.

module wheeler.compiler.closure.aggregate_frontend_bindings;

import wheeler.compiler.closure.aggregate_expression_temporaries;
import wheeler.compiler.closure.source_aggregate_syntax;

classical class AggregateFrontendBindings {
  private const long ARGUMENT_ROWS = 4096;
  private const long MAX_ARGUMENTS = 1024;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_LOCALS = 256;
  private const long MAX_OPERATIONS = 256;
  private const long MAX_STATEMENTS = 4096;
  private const long MAX_VALUES = 1024;
  private const long OPERATION_ROWS = 2048;
  private const long PLACEMENT_ROWS = 768;
  private const long STATEMENT_ROWS = 24576;
  private const long VALUE_ROWS = 7168;

  /// Reports whether every operation and argument joined one frontend value.
  public record AggregateFrontendBindingPlan(boolean valid) {}

  private boolean index(long row, long count) {
    if (row < 0) {
      return false;
    }

    return row < count;
  }

  private boolean rangeValid(borrow utf8 source, long start, long length) {
    if (length < 1) {
      return false;
    }

    return aggregateWindow(start, length, bufferLength(source));
  }

  private boolean validValues(borrow utf8 source, long count, borrow mut words rows) {
    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (index(rows[row], MAX_FUNCTIONS) == false) {
        return false;
      }

      if (index(rows[3072 + row], MAX_LOCALS) == false) {
        return false;
      }

      if (rows[4096 + row] < 0) {
        return false;
      }

      // A temporary can have an empty name. Its definition below must
      // still cover the entire expression used by its consumer.
      if (
        aggregateWindow(rows[1024 + row], rows[2048 + row], bufferLength(source)) == false
      ) {
        return false;
      }

      if (rangeValid(source, rows[5120 + row], rows[6144 + row]) == false) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  private boolean validStatements(borrow utf8 source, long count, borrow mut words rows) {
    long row = 0;
    while (row < count) limit MAX_STATEMENTS {
      if (index(rows[row], MAX_FUNCTIONS) == false) {
        return false;
      }

      if (index(rows[4096 + row], 2) == false) {
        return false;
      }

      if (rows[8192 + row] < 0) {
        return false;
      }

      if (rows[12288 + row] < 0) {
        return false;
      }

      if (rangeValid(source, rows[16384 + row], rows[20480 + row]) == false) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  // A nested expression already has a local at its exact range. Only an
  // ordinary name needs a search through the visible definitions. A tie
  // stays ambiguous until a later definition hides both candidates.
  private long resolve(
    borrow utf8 source,
    long start,
    long length,
    long function,
    long ordinal,
    long count,
    borrow mut words values
  ) {
    if (rangeValid(source, start, length) == false) {
      return -1;
    }

    long exact = aggregateDefinitionRow(count, values, function, start, length);
    if (exact == -2) {
      return -1;
    }

    if (-1 < exact) {
      if (ordinal < values[4096 + exact]) {
        return -1;
      }

      return values[3072 + exact];
    }

    if (256 < length) {
      return -1;
    }

    long local = -1;
    long latest = -1;
    long row = 0;
    while (row < count) limit MAX_VALUES {
      long definition = values[4096 + row];
      if (values[row] == function) {
        if ((ordinal < definition) == false) {
          if (
            sameRange(source, start, length, values[1024 + row], values[2048 + row])
          ) {
            if (definition == latest) {
              local = -1;
            }

            if (latest < definition) {
              local = values[3072 + row];
              latest = definition;
            }
          }
        }
      }

      row += 1;
    }

    return local;
  }

  private boolean stageOperations(
    borrow utf8 source,
    long count,
    borrow mut words rows,
    long valueCount,
    borrow mut words values,
    long statementCount,
    borrow mut words statements,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words placements
  ) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long kind = rows[row];
      if (aggregateOperationKind(kind) == false) {
        return false;
      }

      long start = rows[1280 + row];
      long length = rows[1536 + row];
      long statement = aggregateContainingStatement(statementCount, statements, start, length);
      if (statement < 0) {
        return false;
      }

      long result = aggregateDefinitionRow(valueCount, values, -1, start, length);
      if (result < 0) {
        return false;
      }

      // The destination determines the function. The statement identifies
      // the source ordinal now and the instruction splice at publication.
      long function = values[result];
      long owner = -1;
      if (2 < kind) {
        if (kind < 5) {
          long first = rows[256 + row];
          long size = rows[512 + row];
          if (first != start) {
            return false;
          }

          if (length - 1 < size) {
            return false;
          }

          owner = resolve(
            source,
            first,
            size,
            function,
            statements[8192 + statement],
            valueCount,
            values
          );
          if (owner < 0) {
            return false;
          }
        }
      }

      set(destinations, row, values[3072 + result]);
      set(owners, row, owner);
      set(placements, row, function);
      set(placements, 256 + row, statements[4096 + statement]);
      set(placements, 512 + row, statement);
      row += 1;
    }

    return true;
  }

  private boolean stageArguments(
    borrow utf8 source,
    long count,
    borrow mut words arguments,
    long operationCount,
    borrow mut words operations,
    long valueCount,
    borrow mut words values,
    borrow mut words statements,
    borrow mut words placements,
    borrow mut words locals
  ) {
    long row = 0;
    while (row < count) limit MAX_ARGUMENTS {
      long operation = arguments[row];
      if (index(operation, operationCount) == false) {
        return false;
      }

      // A valid name elsewhere in the source cannot fill a detached
      // argument row. The enclosing operation already fits its statement.
      long start = arguments[2048 + row];
      long length = arguments[3072 + row];
      long first = operations[1280 + operation];
      if (start < first + 1) {
        return false;
      }

      if (
        aggregateWindow(start - first, length, operations[1536 + operation]) == false
      ) {
        return false;
      }

      long statement = placements[512 + operation];
      long local = resolve(
        source,
        start,
        length,
        placements[operation],
        statements[8192 + statement],
        valueCount,
        values
      );
      if (local < 0) {
        return false;
      }

      set(locals, row, local);
      row += 1;
    }

    return true;
  }

  private void publish(
    long count,
    borrow mut words statements,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words placements,
    borrow mut words destinationLocals,
    borrow mut words ownerLocals,
    borrow mut words placementRows
  ) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long statement = placements[512 + row];
      set(destinationLocals, row, destinations[row]);
      set(ownerLocals, row, owners[row]);
      set(placementRows, row, placements[row]);
      set(placementRows, 256 + row, placements[256 + row]);
      set(placementRows, 512 + row, statements[12288 + statement]);
      row += 1;
    }
  }

  /// Publishes destination, owner, argument, and splice rows after complete validation.
  public AggregateFrontendBindingPlan projectAggregateFrontendBindings(
    borrow utf8 source,
    long operationCount,
    borrow mut words operationRows,
    long argumentCount,
    borrow mut words argumentRows,
    long valueCount,
    borrow mut words valueRows,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words destinationLocals,
    borrow mut words ownerLocals,
    borrow mut words argumentLocals,
    borrow mut words placementRows
  ) {
    assert(-1 < operationCount);
    assert(operationCount < MAX_OPERATIONS + 1);
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(-1 < argumentCount);
    assert(argumentCount < MAX_ARGUMENTS + 1);
    assert(bufferLength(argumentRows) == ARGUMENT_ROWS);
    assert(-1 < valueCount);
    assert(valueCount < MAX_VALUES + 1);
    assert(bufferLength(valueRows) == VALUE_ROWS);
    assert(-1 < statementCount);
    assert(statementCount < MAX_STATEMENTS + 1);
    assert(bufferLength(statementRows) == STATEMENT_ROWS);
    assert(bufferLength(destinationLocals) == MAX_OPERATIONS);
    assert(bufferLength(ownerLocals) == MAX_OPERATIONS);
    assert(bufferLength(argumentLocals) == MAX_ARGUMENTS);
    assert(bufferLength(placementRows) == PLACEMENT_ROWS);

    if (validValues(source, valueCount, valueRows) == false) {
      return new AggregateFrontendBindingPlan(false);
    }

    if (validStatements(source, statementCount, statementRows) == false) {
      return new AggregateFrontendBindingPlan(false);
    }

    region staging = new region(/* bytes= */ 18432, /* allocations= */ 4);
    words destinations = allocate(staging, MAX_OPERATIONS);
    words owners = allocate(staging, MAX_OPERATIONS);
    words locals = allocate(staging, MAX_ARGUMENTS);
    words placements = allocate(staging, PLACEMENT_ROWS);
    boolean valid = stageOperations(
      source,
      operationCount,
      operationRows,
      valueCount,
      valueRows,
      statementCount,
      statementRows,
      destinations,
      owners,
      placements
    );

    if (valid) {
      valid = stageArguments(
        source,
        argumentCount,
        argumentRows,
        operationCount,
        operationRows,
        valueCount,
        valueRows,
        statementRows,
        placements,
        locals
      );
    }

    if (valid) {
      publish(
        operationCount,
        statementRows,
        destinations,
        owners,
        placements,
        destinationLocals,
        ownerLocals,
        placementRows
      );

      long argument = 0;
      while (argument < argumentCount) limit MAX_ARGUMENTS {
        set(argumentLocals, argument, locals[argument]);
        argument += 1;
      }
    }

    drop(placements);
    drop(locals);
    drop(owners);
    drop(destinations);
    drop(staging);
    return new AggregateFrontendBindingPlan(valid);
  }
}
