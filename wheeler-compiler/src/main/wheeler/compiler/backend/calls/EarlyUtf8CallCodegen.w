//! Emits guarded calls that return an owned UTF-8 value.

module wheeler.compiler.early_utf8_call_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.call_arguments;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.scalar_value_call_codegen;

classical class EarlyUtf8CallCodegen {
  /// Emits the call only along the matching selector arm.
  public long writeEarlyUtf8Call(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long localBase,
    long instructionBase,
    long callFunction,
    long firstSourceType,
    long secondSourceType
  ) {
    if (earlyUtf8Call(opcode) == false) {
      return -1;
    }

    assert(-1 < callFunction);
    long target = instructionBase + earlyUtf8CallInstructionCount(opcode);
    cursor = writeScalarPair(
      output,
      cursor,
      localBase,
      OPCODE_LOCAL_MOVE,
      earlyUtf8ConditionLocal(opcode),
      OPCODE_LOCAL_CONST,
      earlyUtf8Selector(opcode),
      OPCODE_LOCAL_EQ
    );
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, localBase + 2, target);

    long first = operand / EARLY_UTF8_CALL_SOURCE_SCALE;
    long second = operand % EARLY_UTF8_CALL_SOURCE_SCALE;
    long base = localBase + 3;
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, first);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, second);
    cursor = writeBinary(output, cursor, callArgumentOpcode(firstSourceType), base + 2, base);
    cursor = writeBinary(
      output,
      cursor,
      callArgumentOpcode(secondSourceType),
      base + 3,
      base + 1
    );
    cursor = writeValueCall(output, cursor, callFunction, base, 2);

    cursor = writeUnary(output, cursor, OPCODE_RETURN_VALUE, base + 4);
    return writeUnary(output, cursor, OPCODE_JUMP, target);
  }
}
