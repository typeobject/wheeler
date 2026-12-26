//! Derives aggregate splice points from compiled scalar placeholders.

module wheeler.compiler.closure.aggregate_placeholder_placements;

import wheeler.compiler.closure.aggregate_instruction_composition;
import wheeler.compiler.opcodes;
import wheeler.core.encoding.binary;

classical class AggregatePlaceholderPlacements {
  private const long INSTRUCTION_ROWS = 24576;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_INSTRUCTIONS = 4096;
  private const long MAX_OPERATIONS = 256;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long OPERATION_ROWS = 2048;
  private const long PLACEMENT_ROWS = 768;

  /// Reports whether every operation acquired one exact primitive splice point.
  public record AggregatePlaceholderPlacementPlan(boolean valid) {}

  /// Check every range before comparing nested operations. Even the first
  /// operation can belong to an outer expression in the last row.
  public boolean validPlaceholderRanges(
    long count,
    borrow mut words operations,
    borrow mut words destinations
  ) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long first = operations[1280 + row];
      long length = operations[1536 + row];
      if (first < 0) {
        return false;
      }

      if (length < 1) {
        return false;
      }

      if (MAX_SOURCE_BYTES - first < length) {
        return false;
      }

      if (destinations[row] < 0) {
        return false;
      }

      if (255 < destinations[row]) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  /// Only the outer expression has a zero in the primitive instruction stream.
  public boolean enclosesPlaceholder(borrow mut words operations, long owner, long nested) {
    long first = operations[1280 + owner];
    long start = operations[1280 + nested];
    if (start < first) {
      return false;
    }

    return start + operations[1536 + nested] < first + operations[1536 + owner] + 1;
  }

  // Both allowed instructions have two operands. Check the decoded row
  // against the code window before interpreting either operand.
  private long offsetOf(
    borrow byteview code,
    long length,
    borrow mut words rows,
    long row,
    long opcode
  ) {
    if (rows[12288 + row] != opcode) {
      return -1;
    }

    if (rows[16384 + row] != 2) {
      return -1;
    }

    if (rows[20480 + row] != 24) {
      return -1;
    }

    long offset = rows[8192 + row];
    if (offset < 0) {
      return -1;
    }

    if (length - 24 < offset) {
      return -1;
    }

    if (readUnsigned(code, offset, 2) != opcode) {
      return -1;
    }

    if (readUnsigned(code, offset + 2, 2) != 2) {
      return -1;
    }

    if (readUnsigned(code, offset + 4, 4) != 24) {
      return -1;
    }

    return offset;
  }

  /// An assignment can materialize zero in a temporary and immediately
  /// move it to the destination. The pair must be adjacent in both the
  /// byte stream and the function's instruction run.
  public long placeholderWidth(
    borrow byteview code,
    long length,
    borrow mut words rows,
    long count,
    long row,
    long destination
  ) {
    long offset = offsetOf(code, length, rows, row, OPCODE_LOCAL_CONST);
    if (offset < 0) {
      return 0;
    }

    if (readUnsigned(code, offset + 16, 8) != 0) {
      return 0;
    }

    long local = readUnsigned(code, offset + 8, 8);
    if (local == destination) {
      return 1;
    }

    if (local < 0) {
      return 0;
    }

    if (255 < local) {
      return 0;
    }

    long next = row + 1;
    if (next == count) {
      return 0;
    }

    if (rows[next] != rows[row]) {
      return 0;
    }

    if (rows[4096 + next] != rows[4096 + row]) {
      return 0;
    }

    long bridge = offsetOf(code, length, rows, next, OPCODE_LOCAL_MOVE);
    if (bridge != offset + 24) {
      return 0;
    }

    if (readUnsigned(code, bridge + 8, 8) != destination) {
      return 0;
    }

    if (readUnsigned(code, bridge + 16, 8) != local) {
      return 0;
    }

    return 2;
  }

  private long uniqueOrdinal(
    borrow byteview code,
    long length,
    borrow mut words rows,
    long count,
    long run,
    long destination
  ) {
    long selected = -1;
    long ordinal = 0;
    long row = 0;
    while (row < count) limit MAX_INSTRUCTIONS {
      if (inAggregateRun(rows, MAX_INSTRUCTIONS, count, row, run)) {
        if (0 < placeholderWidth(code, length, rows, count, row, destination)) {
          if (-1 < selected) {
            return -1;
          }

          selected = ordinal;
        }

        ordinal += 1;
      }

      row += 1;
    }

    return selected;
  }

  private boolean place(
    borrow byteview code,
    long length,
    long functionCount,
    long count,
    borrow mut words rows,
    long operationCount,
    borrow mut words operations,
    borrow mut words destinations,
    borrow mut words functions,
    borrow mut words directions,
    borrow mut words staged
  ) {
    long operation = 0;
    while (operation < operationCount) limit MAX_OPERATIONS {
      long function = functions[operation];
      long direction = directions[operation];
      if (function < 0) {
        return false;
      }

      if (functionCount - 1 < function) {
        return false;
      }

      if (direction < 0) {
        return false;
      }

      if (1 < direction) {
        return false;
      }

      long root = operation;
      long peer = 0;
      while (peer < operationCount) limit MAX_OPERATIONS {
        if (functions[peer] == function) {
          if (directions[peer] == direction) {
            if (enclosesPlaceholder(operations, peer, root)) {
              root = peer;
            }
          }
        }

        peer += 1;
      }

      long run = 2 * function + direction;
      long ordinal = uniqueOrdinal(code, length, rows, count, run, destinations[root]);
      if (ordinal < 0) {
        return false;
      }

      set(staged, operation, function);
      set(staged, 256 + operation, direction);
      set(staged, 512 + operation, ordinal);
      operation += 1;
    }

    return true;
  }

  /// Publish function, direction and ordinal rows after exact zero-local matching.
  public AggregatePlaceholderPlacementPlan deriveAggregatePlaceholderPlacements(
    borrow byteview primitiveCode,
    long primitiveCodeLength,
    long functionCount,
    long primitiveInstructionCount,
    borrow mut words primitiveInstructionRows,
    long operationCount,
    borrow mut words operationRows,
    borrow mut words destinationLocals,
    borrow mut words operationFunctions,
    borrow mut words operationDirections,
    borrow mut words placementRows
  ) {
    assert(-1 < primitiveCodeLength);
    assert(primitiveCodeLength < bufferLength(primitiveCode) + 1);
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS + 1);
    assert(-1 < primitiveInstructionCount);
    assert(primitiveInstructionCount < MAX_INSTRUCTIONS + 1);
    assert(bufferLength(primitiveInstructionRows) == INSTRUCTION_ROWS);
    assert(-1 < operationCount);
    assert(operationCount < MAX_OPERATIONS + 1);
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(bufferLength(destinationLocals) == MAX_OPERATIONS);
    assert(bufferLength(operationFunctions) == MAX_OPERATIONS);
    assert(bufferLength(operationDirections) == MAX_OPERATIONS);
    assert(bufferLength(placementRows) == PLACEMENT_ROWS);
    if (
      validPlaceholderRanges(operationCount, operationRows, destinationLocals) == false
    ) {
      return new AggregatePlaceholderPlacementPlan(false);
    }

    region staging = new region(/* bytes= */ 6144, /* allocations= */ 1);
    words staged = allocate(staging, PLACEMENT_ROWS);
    boolean valid = place(
      primitiveCode,
      primitiveCodeLength,
      functionCount,
      primitiveInstructionCount,
      primitiveInstructionRows,
      operationCount,
      operationRows,
      destinationLocals,
      operationFunctions,
      operationDirections,
      staged
    );
    if (valid) {
      copyAggregateColumns(staged, placementRows, operationCount, MAX_OPERATIONS, 3);
    }

    drop(staged);
    drop(staging);
    return new AggregatePlaceholderPlacementPlan(valid);
  }
}
