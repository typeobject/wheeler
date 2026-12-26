//! Lowers counted aggregate operations into canonical instruction bytes.

module wheeler.compiler.closure.aggregate_instruction_products;

import wheeler.compiler.aggregate_codegen;
import wheeler.compiler.closure.source_aggregate_operations;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.opcodes;

classical class AggregateInstructionProducts {
  private const long MAX_INSTRUCTIONS = 4096;
  private const long OPERATION_ROWS = 6 * MAX_INSTRUCTIONS;

  /// Reports the exact canonical instruction count and byte extent.
  public record AggregateInstructionProductPlan(long instructionCount, long length) {}

  /// Validate the last row before writing the first header. Both walks see
  /// the same operand columns and use the same opcode and padding rules.
  public AggregateInstructionProductPlan writeAggregateInstructionProduct(
    long operationCount,
    borrow mut words operationRows,
    borrow mut bytes output
  ) {
    assert(-1 < operationCount);
    assert(operationCount < MAX_INSTRUCTIONS + 1);
    assert(bufferLength(operationRows) == OPERATION_ROWS);

    long required = 0;
    long row = 0;
    while (row < operationCount) limit MAX_INSTRUCTIONS {
      long count = aggregateOperandCount(
        operationRows[row],
        operationRows[4096 + row],
        operationRows[8192 + row],
        operationRows[12288 + row],
        operationRows[16384 + row],
        operationRows[20480 + row]
      );
      required += ENCODING_INSTRUCTION_HEADER_BYTES + count * INSTRUCTION_OPERAND_WIDTH;
      row += 1;
    }

    assert(required < bufferLength(output) + 1);
    long cursor = 0;
    row = 0;
    while (row < operationCount) limit MAX_INSTRUCTIONS {
      cursor = writeAggregateInstruction(
        output,
        cursor,
        operationRows[row],
        operationRows[4096 + row],
        operationRows[8192 + row],
        operationRows[12288 + row],
        operationRows[16384 + row],
        operationRows[20480 + row]
      );
      row += 1;
    }

    assert(cursor == required);
    return new AggregateInstructionProductPlan(operationCount, cursor);
  }
}
