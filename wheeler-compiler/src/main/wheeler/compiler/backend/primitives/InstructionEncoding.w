//! Writes whole instructions into the code window measured by the caller.

module wheeler.compiler.instruction_encoding;

import wheeler.compiler.encoding;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcode_kinds;
import wheeler.compiler.opcodes;

classical class InstructionEncoding {
  private const long U64 = INSTRUCTION_OPERAND_WIDTH;

  // Check the whole instruction before writing its header. A failed writer
  // returns minus one, which also stops the next writer in a sequence.
  private boolean fits(long capacity, long cursor, long opcode, long form) {
    if (cursor < 0) {
      return false;
    }

    long width = ENCODING_INSTRUCTION_HEADER_BYTES + form * U64;
    if (capacity - width < cursor) {
      return false;
    }

    return expectedOperandCount(opcode) == form;
  }

  /// Writes one function, local or branch target.
  public long writeUnary(borrow mut bytes output, long cursor, long opcode, long operand) {
    if (operand < 0) {
      return -1;
    }

    if (fits(bufferLength(output), cursor, opcode, INSTRUCTION_FORM_UNARY) == false) {
      return -1;
    }

    cursor = writeInstructionHeader(output, cursor, opcode, INSTRUCTION_FORM_UNARY);
    return writeUnsignedLittleEndian(output, cursor, operand, U64);
  }

  // A negative bit pattern is legal only for a literal. Keep the index check
  // when the same statement selects between a literal and a named source.
  private boolean signedImmediate(long opcode) {
    if (opcode == OPCODE_LOCAL_CONST) {
      return true;
    }

    if (opcode == OPCODE_EXPECT_EQ) {
      return true;
    }

    if (opcode == OPCODE_RESULT_FILL_CONSTANT) {
      return true;
    }

    return isGlobalConstantOpcode(opcode);
  }

  /// Writes two operands, selecting the literal encoding from the final opcode.
  public long writeBinary(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long first,
    long second
  ) {
    if (first < 0) {
      return -1;
    }

    boolean literal = signedImmediate(opcode);
    if (literal == false) {
      if (second < 0) {
        return -1;
      }
    }

    if (fits(bufferLength(output), cursor, opcode, INSTRUCTION_FORM_BINARY) == false) {
      return -1;
    }

    cursor = writeInstructionHeader(output, cursor, opcode, INSTRUCTION_FORM_BINARY);
    cursor = writeUnsignedLittleEndian(output, cursor, first, U64);
    if (literal) {
      return writeSignedLittleEndian(output, cursor, second, U64);
    }

    return writeUnsignedLittleEndian(output, cursor, second, U64);
  }

  private boolean indices(long first, long second, long third) {
    if (first < 0) {
      return false;
    }

    if (second < 0) {
      return false;
    }

    return -1 < third;
  }

  /// Writes three indices in instruction order.
  public long writeTernary(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long first,
    long second,
    long third
  ) {
    if (indices(first, second, third) == false) {
      return -1;
    }

    if (
      fits(bufferLength(output), cursor, opcode, INSTRUCTION_FORM_TERNARY) == false
    ) {
      return -1;
    }

    cursor = writeInstructionHeader(output, cursor, opcode, INSTRUCTION_FORM_TERNARY);
    cursor = writeUnsignedLittleEndian(output, cursor, first, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, second, U64);
    return writeUnsignedLittleEndian(output, cursor, third, U64);
  }

  /// Writes a call or a result-slot expression. Only the immediate form of
  /// the latter can end in a signed operand.
  public long writeQuaternary(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long first,
    long second,
    long third,
    long fourth
  ) {
    if (indices(first, second, third) == false) {
      return -1;
    }

    if (opcode != OPCODE_RESULT_FILL_BINARY) {
      if (fourth < 0) {
        return -1;
      }
    }

    if (
      fits(bufferLength(output), cursor, opcode, INSTRUCTION_FORM_QUATERNARY) == false
    ) {
      return -1;
    }

    cursor = writeInstructionHeader(output, cursor, opcode, INSTRUCTION_FORM_QUATERNARY);
    cursor = writeUnsignedLittleEndian(output, cursor, first, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, second, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, third, U64);
    if (opcode == OPCODE_RESULT_FILL_BINARY) {
      return writeSignedLittleEndian(output, cursor, fourth, U64);
    }

    return writeUnsignedLittleEndian(output, cursor, fourth, U64);
  }

  /// The five-operand forms construct a variant or a slice. All operands
  /// are indices or extents, so a negative last operand rejects the whole row.
  public long writeQuinary(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long first,
    long second,
    long third,
    long fourth,
    long fifth
  ) {
    if (indices(first, second, third) == false) {
      return -1;
    }

    if (fourth < 0) {
      return -1;
    }

    if (fifth < 0) {
      return -1;
    }

    if (
      fits(bufferLength(output), cursor, opcode, INSTRUCTION_FORM_QUINARY) == false
    ) {
      return -1;
    }

    cursor = writeInstructionHeader(output, cursor, opcode, INSTRUCTION_FORM_QUINARY);
    cursor = writeUnsignedLittleEndian(output, cursor, first, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, second, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, third, U64);
    cursor = writeUnsignedLittleEndian(output, cursor, fourth, U64);
    return writeUnsignedLittleEndian(output, cursor, fifth, U64);
  }
}
