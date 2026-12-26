//! Encodes checked arithmetic declarations inside structured loops.

module wheeler.compiler.closure.loop_arithmetic_instruction_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.opcodes;

classical class LoopArithmeticInstructionEncoding {
  /// Both opcode ranges carry the left local in their low byte.
  public boolean arithmeticBodyOpcode(long opcode) {
    if (opcode < BODY_LONG_MUL_LITERAL_BASE) {
      return false;
    }

    return opcode < BODY_LONG_ADD_LOCAL_BASE + 256;
  }

  /// The source pass admits a literal multiplier or a local addend. Check
  /// that the projected operand still has the kind named by the opcode.
  public long writeArithmeticBodyInstruction(
    borrow mut bytes output,
    long cursor,
    long localBase,
    long opcode,
    long operandKind,
    long operand
  ) {
    if (arithmeticBodyOpcode(opcode) == false) {
      return -1;
    }

    long operation = OPCODE_LOCAL_MUL;
    long source = opcode - BODY_LONG_MUL_LITERAL_BASE;
    if (opcode < BODY_LONG_ADD_LOCAL_BASE) {
      if (operandKind != 0) {
        return -1;
      }
    } else {
      if (operandKind != 1) {
        return -1;
      }

      source = opcode - BODY_LONG_ADD_LOCAL_BASE;
      operation = OPCODE_LOCAL_ADD;
    }

    cursor = writeScalarPair(
      output,
      cursor,
      localBase,
      OPCODE_LOCAL_MOVE,
      source,
      scalarLoad(operandKind == 1),
      operand,
      operation
    );
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + 3, localBase + 2);
  }
}
