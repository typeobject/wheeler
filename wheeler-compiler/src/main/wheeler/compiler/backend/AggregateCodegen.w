//! Measures and emits the canonical aggregate instruction forms.

module wheeler.compiler.aggregate_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;

classical class AggregateCodegen {
  /// Validate even unused columns. Only zero may pad a short instruction.
  public long aggregateOperandCount(
    long opcode,
    long first,
    long second,
    long third,
    long fourth,
    long fifth
  ) {
    // The instruction registry rejects numeric holes inside the aggregate
    // range. Scalar calls and buffer operations have separate lowerers.
    assert(OPCODE_RECORD_NEW - 1 < opcode);
    assert(opcode < OPCODE_SLICE_GET + 1);
    long count = expectedOperandCount(opcode);
    assert(2 < count);
    assert(count < 6);
    assert(-1 < first);
    assert(-1 < second);
    assert(-1 < third);
    assert(-1 < fourth);
    assert(-1 < fifth);

    if (count < INSTRUCTION_FORM_QUINARY) {
      assert(fifth == 0);
    }

    if (count < INSTRUCTION_FORM_QUATERNARY) {
      assert(fourth == 0);
    }

    return count;
  }

  /// Uses the same form and whole-instruction capacity checks as scalar code.
  public long writeAggregateInstruction(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long first,
    long second,
    long third,
    long fourth,
    long fifth
  ) {
    long count = aggregateOperandCount(opcode, first, second, third, fourth, fifth);
    long end = -1;
    if (count == INSTRUCTION_FORM_TERNARY) {
      end = writeTernary(output, cursor, opcode, first, second, third);
    } else {
      if (count == INSTRUCTION_FORM_QUATERNARY) {
        end = writeQuaternary(output, cursor, opcode, first, second, third, fourth);
      } else {
        end = writeQuinary(output, cursor, opcode, first, second, third, fourth, fifth);
      }
    }

    assert(0 < end);
    return end;
  }
}
