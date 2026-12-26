//! Removes validated scalar placeholders before aggregate instruction composition.

module wheeler.compiler.closure.primitive_placeholder_projection;

import wheeler.compiler.closure.aggregate_instruction_composition;
import wheeler.compiler.closure.aggregate_placeholder_placements;

classical class PrimitivePlaceholderProjection {
  private const long FUNCTION_ROWS = 640;
  private const long INSTRUCTION_ROWS = 24576;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_INSTRUCTIONS = 4096;
  private const long MAX_OPERATIONS = 256;
  private const long OPERATION_ROWS = 2048;
  private const long PLACEMENT_ROWS = 768;
  private const long STAGING_BYTES = 8 * (FUNCTION_ROWS + INSTRUCTION_ROWS + PLACEMENT_ROWS);

  /// Reports the filtered instruction extent.
  public record PrimitivePlaceholderProjectionPlan(long instructionCount, boolean valid) {}

  // The source walk emits children before their parent. All operations
  // sharing one zero must belong to a single expression. Find its outer
  // range before deciding which destination the placeholder must fill.
  private long outerOperation(borrow mut words operations, long first, long end) {
    long root = first;
    long row = first + 1;
    while (row < end) limit MAX_OPERATIONS {
      if (enclosesPlaceholder(operations, row, root)) {
        root = row;
      }

      row += 1;
    }

    row = first;
    while (row < end) limit MAX_OPERATIONS {
      if (enclosesPlaceholder(operations, root, row) == false) {
        return -1;
      }

      row += 1;
    }

    return root;
  }

  // Each splice keeps its evaluation order. A preceding removal changes
  // the ordinal of every later splice in this run, including its children.
  private long placeGroup(
    borrow mut words original,
    long count,
    long first,
    long run,
    long ordinal,
    long adjusted,
    borrow mut words staged
  ) {
    long row = first;
    while (row < count) limit MAX_OPERATIONS {
      if (inAggregateRun(original, MAX_OPERATIONS, count, row, run) == false) {
        break;
      }

      if (original[512 + row] != ordinal) {
        break;
      }

      set(staged, row, run / 2);
      set(staged, 256 + row, run % 2);
      set(staged, 512 + row, adjusted);
      row += 1;
    }

    return row;
  }

  // Match the composer's two ordered streams. The input ordinal counts
  // both halves of a bridge. Only copied instructions advance the output
  // ordinal. Empty functions and inverse runs reset both coordinates.
  private long filter(
    borrow byteview code,
    long length,
    long functionCount,
    borrow mut words functions,
    long count,
    borrow mut words original,
    long operationCount,
    borrow mut words operations,
    borrow mut words destinations,
    borrow mut words placements,
    borrow mut words instructions,
    borrow mut words staged
  ) {
    long row = 0;
    long written = 0;
    long operation = 0;
    long run = 0;
    while (run < 2 * functionCount) limit 128 {
      long inputBase = row;
      long outputBase = written;
      long extent = 0;
      long removed = 0;
      while (row < count) limit MAX_INSTRUCTIONS {
        if (inAggregateRun(original, MAX_INSTRUCTIONS, count, row, run) == false) {
          break;
        }

        long next = placeGroup(
          placements,
          operationCount,
          operation,
          run,
          row - inputBase,
          written - outputBase,
          staged
        );
        if (next == operation) {
          long copied = copyPrimitiveInstruction(original, row, instructions, written);
          if (copied < 0) {
            return -1;
          }

          extent += copied;
          written += 1;
          row += 1;
        } else {
          long root = outerOperation(operations, operation, next);
          if (root < 0) {
            return -1;
          }

          long width = placeholderWidth(
            code,
            length,
            original,
            count,
            row,
            destinations[root]
          );
          if (width == 0) {
            return -1;
          }

          removed += width * 24;
          row += width;
          operation = next;
        }
      }

      long function = run / 2;
      long column = (3 + 2 * (run % 2)) * MAX_FUNCTIONS;
      if (functions[function] != function) {
        return -1;
      }

      if (functions[column + function] != extent + removed) {
        return -1;
      }

      set(functions, column + function, extent);
      run += 1;
    }

    if (row != count) {
      return -1;
    }

    if (operation != operationCount) {
      return -1;
    }

    return written;
  }

  /// Publish all three products together after consuming the last run.
  public PrimitivePlaceholderProjectionPlan projectPrimitiveAggregatePlaceholders(
    borrow byteview primitiveCode,
    long primitiveCodeLength,
    long functionCount,
    borrow mut words primitiveFunctionRows,
    long primitiveInstructionCount,
    borrow mut words primitiveInstructionRows,
    long operationCount,
    borrow mut words operationRows,
    borrow mut words destinationLocals,
    borrow mut words placementRows,
    borrow mut words projectedFunctionRows,
    borrow mut words projectedInstructionRows,
    borrow mut words projectedPlacementRows
  ) {
    assert(-1 < primitiveCodeLength);
    assert(primitiveCodeLength < bufferLength(primitiveCode) + 1);
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS + 1);
    assert(bufferLength(primitiveFunctionRows) == FUNCTION_ROWS);
    assert(-1 < primitiveInstructionCount);
    assert(primitiveInstructionCount < MAX_INSTRUCTIONS + 1);
    assert(bufferLength(primitiveInstructionRows) == INSTRUCTION_ROWS);
    assert(-1 < operationCount);
    assert(operationCount < MAX_OPERATIONS + 1);
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(bufferLength(destinationLocals) == MAX_OPERATIONS);
    assert(bufferLength(placementRows) == PLACEMENT_ROWS);
    assert(bufferLength(projectedFunctionRows) == FUNCTION_ROWS);
    assert(bufferLength(projectedInstructionRows) == INSTRUCTION_ROWS);
    assert(bufferLength(projectedPlacementRows) == PLACEMENT_ROWS);
    if (
      validPlaceholderRanges(operationCount, operationRows, destinationLocals) == false
    ) {
      return new PrimitivePlaceholderProjectionPlan(0, false);
    }

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 3);
    words functions = allocate(staging, FUNCTION_ROWS);
    words instructions = allocate(staging, INSTRUCTION_ROWS);
    words placements = allocate(staging, PLACEMENT_ROWS);
    copyAggregateColumns(primitiveFunctionRows, functions, functionCount, MAX_FUNCTIONS, 10);
    long count = filter(
      primitiveCode,
      primitiveCodeLength,
      functionCount,
      functions,
      primitiveInstructionCount,
      primitiveInstructionRows,
      operationCount,
      operationRows,
      destinationLocals,
      placementRows,
      instructions,
      placements
    );
    boolean valid = -1 < count;
    if (valid) {
      copyAggregateColumns(functions, projectedFunctionRows, functionCount, MAX_FUNCTIONS, 10);
      copyAggregateColumns(instructions, projectedInstructionRows, count, MAX_INSTRUCTIONS, 6);
      copyAggregateColumns(
        placements,
        projectedPlacementRows,
        operationCount,
        MAX_OPERATIONS,
        3
      );
    } else {
      count = 0;
    }

    drop(placements);
    drop(instructions);
    drop(functions);
    drop(staging);
    return new PrimitivePlaceholderProjectionPlan(count, valid);
  }
}
