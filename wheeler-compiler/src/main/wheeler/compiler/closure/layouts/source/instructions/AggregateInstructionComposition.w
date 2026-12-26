//! Merges canonical aggregate code with source-local primitive instruction products.

module wheeler.compiler.closure.aggregate_instruction_composition;

import wheeler.compiler.instruction_forms;
import wheeler.core.encoding.binary;

classical class AggregateInstructionComposition {
  private const long FUNCTION_ROWS = 640;
  private const long INSTRUCTION_ROWS = 24576;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_INSTRUCTIONS = 4096;
  private const long MAX_OPERATIONS = 256;
  private const long PLACEMENT_ROWS = 768;
  private const long STAGING_BYTES = 8 * (FUNCTION_ROWS + INSTRUCTION_ROWS + MAX_INSTRUCTIONS);

  /// Reports the exact merged source-local instruction extent.
  public record AggregateCompositionPlan(long instructionCount, boolean valid) {}

  /// Projection and composition visit functions in the same order. A row
  /// from a later run stays pending until that run starts. An earlier or
  /// malformed row will still be pending when we check complete coverage.
  public boolean inAggregateRun(
    borrow mut words rows,
    long stride,
    long count,
    long row,
    long run
  ) {
    if (row == count) {
      return false;
    }

    if (rows[row] != run / 2) {
      return false;
    }

    return rows[stride + row] == run % 2;
  }

  // Unknown opcodes have arity -1. Check that sentinel before comparing
  // counts or computing a length from an untrusted operand column.
  private boolean header(long opcode, long operands, long length) {
    long expected = expectedOperandCount(opcode);
    if (expected < 0) {
      return false;
    }

    if (expected != operands) {
      return false;
    }

    return length == 8 + expected * 8;
  }

  private long insert(
    borrow byteview code,
    long cursor,
    long remaining,
    long run,
    long row,
    borrow mut words instructions,
    borrow mut words selectors
  ) {
    if (remaining < 8) {
      return -1;
    }

    long opcode = readUnsigned(code, cursor, 2);
    long operands = readUnsigned(code, cursor + 2, 2);
    long length = readUnsigned(code, cursor + 4, 4);
    if (remaining < length) {
      return -1;
    }

    if (header(opcode, operands, length) == false) {
      return -1;
    }

    set(instructions, row, run / 2);
    set(instructions, MAX_INSTRUCTIONS + row, run % 2);
    set(instructions, 2 * MAX_INSTRUCTIONS + row, cursor);
    set(instructions, 3 * MAX_INSTRUCTIONS + row, opcode);
    set(instructions, 4 * MAX_INSTRUCTIONS + row, operands);
    set(instructions, 5 * MAX_INSTRUCTIONS + row, length);
    set(selectors, row, 1);
    return length;
  }

  /// Copy a checked instruction row while keeping its original byte offset.
  public long copyPrimitiveInstruction(
    borrow mut words source,
    long index,
    borrow mut words instructions,
    long row
  ) {
    if (source[2 * MAX_INSTRUCTIONS + index] < 0) {
      return -1;
    }

    long opcode = source[3 * MAX_INSTRUCTIONS + index];
    long operands = source[4 * MAX_INSTRUCTIONS + index];
    long length = source[5 * MAX_INSTRUCTIONS + index];
    if (header(opcode, operands, length) == false) {
      return -1;
    }

    // The new selector table starts at zero, the primitive artifact rank.
    long column = 0;
    while (column < INSTRUCTION_ROWS) limit 6 {
      set(instructions, column + row, source[column + index]);
      column += MAX_INSTRUCTIONS;
    }

    return length;
  }

  private boolean merge(
    long functionCount,
    borrow mut words functions,
    long count,
    borrow mut words original,
    long operations,
    borrow byteview code,
    long length,
    borrow mut words placements,
    borrow mut words instructions,
    borrow mut words selectors
  ) {
    long primitive = 0;
    long operation = 0;
    long cursor = 0;
    long run = 0;
    while (run < 2 * functionCount) limit 128 {
      long ordinal = 0;
      long extent = 0;
      while (primitive + operation < count + operations) limit MAX_INSTRUCTIONS {
        // Only a primitive advances the splice ordinal. Equal ordinals
        // enter in source order, including after the last primitive.
        long row = primitive + operation;
        boolean splice = inAggregateRun(placements, MAX_OPERATIONS, operations, operation, run);
        if (splice) {
          splice = placements[2 * MAX_OPERATIONS + operation] == ordinal;
        }

        if (splice) {
          long added = insert(
            code,
            cursor,
            length - cursor,
            run,
            row,
            instructions,
            selectors
          );
          if (added < 0) {
            return false;
          }

          extent += added;
          cursor += added;
          operation += 1;
        } else {
          if (
            inAggregateRun(original, MAX_INSTRUCTIONS, count, primitive, run) == false
          ) {
            break;
          }

          long copied = copyPrimitiveInstruction(original, primitive, instructions, row);
          if (copied < 0) {
            return false;
          }

          extent += copied;
          primitive += 1;
          ordinal += 1;
        }
      }

      long column = 3 + 2 * (run % 2);
      set(functions, column * MAX_FUNCTIONS + run / 2, extent);
      run += 1;
    }

    if (cursor != length) {
      return false;
    }

    return primitive + operation == count + operations;
  }

  /// Only the active prefix of each fixed-stride column belongs to the run.
  public void copyAggregateColumns(
    borrow mut words source,
    borrow mut words destination,
    long count,
    long stride,
    long columns
  ) {
    long column = 0;
    while (column < columns) limit 10 {
      long row = column * stride;
      long end = row + count;
      while (row < end) limit MAX_INSTRUCTIONS {
        set(destination, row, source[row]);
        row += 1;
      }

      column += 1;
    }
  }

  /// Publish the three active prefixes only after both streams end together.
  public AggregateCompositionPlan composeAggregateInstructionProducts(
    long functionCount,
    borrow mut words primitiveFunctionRows,
    long primitiveInstructionCount,
    borrow mut words primitiveInstructionRows,
    long operationCount,
    borrow byteview aggregateCode,
    long aggregateCodeLength,
    borrow mut words placementRows,
    borrow mut words composedFunctionRows,
    borrow mut words composedInstructionRows,
    borrow mut words artifactSelectors
  ) {
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS + 1);
    assert(bufferLength(primitiveFunctionRows) == FUNCTION_ROWS);
    assert(-1 < primitiveInstructionCount);
    assert(primitiveInstructionCount < MAX_INSTRUCTIONS + 1);
    assert(bufferLength(primitiveInstructionRows) == INSTRUCTION_ROWS);
    assert(-1 < operationCount);
    assert(operationCount < MAX_OPERATIONS + 1);
    assert(-1 < aggregateCodeLength);
    assert(aggregateCodeLength < bufferLength(aggregateCode) + 1);
    assert(bufferLength(placementRows) == PLACEMENT_ROWS);
    assert(bufferLength(composedFunctionRows) == FUNCTION_ROWS);
    assert(bufferLength(composedInstructionRows) == INSTRUCTION_ROWS);
    assert(bufferLength(artifactSelectors) == MAX_INSTRUCTIONS);
    assert(operationCount < MAX_INSTRUCTIONS - primitiveInstructionCount + 1);

    long function = 0;
    while (function < functionCount) limit MAX_FUNCTIONS {
      if (primitiveFunctionRows[function] != function) {
        return new AggregateCompositionPlan(0, false);
      }

      function += 1;
    }

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 3);
    words functions = allocate(staging, FUNCTION_ROWS);
    words instructions = allocate(staging, INSTRUCTION_ROWS);
    words selectors = allocate(staging, MAX_INSTRUCTIONS);
    copyAggregateColumns(primitiveFunctionRows, functions, functionCount, MAX_FUNCTIONS, 10);
    boolean valid = merge(
      functionCount,
      functions,
      primitiveInstructionCount,
      primitiveInstructionRows,
      operationCount,
      aggregateCode,
      aggregateCodeLength,
      placementRows,
      instructions,
      selectors
    );

    long count = 0;
    if (valid) {
      count = primitiveInstructionCount + operationCount;
      copyAggregateColumns(functions, composedFunctionRows, functionCount, MAX_FUNCTIONS, 10);
      copyAggregateColumns(instructions, composedInstructionRows, count, MAX_INSTRUCTIONS, 6);
      copyAggregateColumns(selectors, artifactSelectors, count, MAX_INSTRUCTIONS, 1);
    }

    drop(selectors);
    drop(instructions);
    drop(functions);
    drop(staging);
    return new AggregateCompositionPlan(count, valid);
  }
}
