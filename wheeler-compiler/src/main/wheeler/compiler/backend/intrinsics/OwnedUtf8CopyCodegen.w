//! Emits the UTF-8 copy loop into an owned byte buffer.

module wheeler.compiler.owned_utf8_copy_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.owned_utf8_copy_loops;
import wheeler.compiler.storage_opcodes;

classical class OwnedUtf8CopyCodegen {
  /// Emits the ownership transfer once. The back edge resumes at the first
  /// comparison operand so each iteration sees the updated loop cursor.
  public long writeOwnedUtf8CopyLoop(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long instructionBase
  ) {
    if (ownedUtf8CopyLoop(opcode) == false) {
      return -1;
    }

    long owner = operand / COPY_LOOP_SOURCE_SCALE;
    long utf8Source = operand % COPY_LOOP_SOURCE_SCALE;
    long length = secondaryOperand / COPY_LOOP_LIMIT_SCALE;
    long limit = secondaryOperand % COPY_LOOP_LIMIT_SCALE;
    long loopCursor = ownedUtf8CopyCursor(opcode);
    cursor = writeBinary(output, cursor, OPCODE_OWNED_MOVE, localBase, owner);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, localBase + 1, limit);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, localBase + 2, 0);

    long target = instructionBase + ownedUtf8CopyInstructionCount(opcode);
    cursor = writeScalarPair(
      output,
      cursor,
      localBase + 3,
      OPCODE_LOCAL_MOVE,
      loopCursor,
      OPCODE_LOCAL_MOVE,
      length,
      OPCODE_LOCAL_LT
    );
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, localBase + 5, target);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_LOOP_CHECK, localBase + 2, localBase + 1);

    // Evaluate the destination index before the source expression.
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + 6, loopCursor);
    cursor = writeScalarPair(
      output,
      cursor,
      localBase + 7,
      OPCODE_LOCAL_MOVE,
      utf8Source,
      OPCODE_LOCAL_MOVE,
      loopCursor,
      OPCODE_UTF8_SCALAR
    );
    cursor = writeTernary(
      output,
      cursor,
      OPCODE_BYTES_SET,
      localBase,
      localBase + 6,
      localBase + 9
    );

    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, localBase + 10, 1);
    cursor = writeTernary(
      output,
      cursor,
      OPCODE_LOCAL_ADD,
      loopCursor,
      loopCursor,
      localBase + 10
    );
    return writeUnary(output, cursor, OPCODE_JUMP, instructionBase + 3);
  }
}
