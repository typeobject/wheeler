//! Encodes bounded owned byte allocation and explicit destruction.

module wheeler.compiler.owned_storage_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.owned_storage_forms;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.storage_opcodes;

classical class OwnedStorageCodegen {
  /// Writes one owned-storage statement, or reports that another emitter owns it.
  public long writeOwnedStorageStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase
  ) {
    if (opcode == STATEMENT_LOCAL_BYTES_ALLOCATE_NAMED) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase, operand);
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + 1, secondaryOperand);
      return writeTernary(
        output,
        cursor,
        OPCODE_BYTES_ALLOC,
        localBase + 2,
        localBase,
        localBase + 1
      );
    }

    if (opcode == STATEMENT_RETURN_FREEZE_UTF8_NAMED) {
      cursor = writeBinary(output, cursor, OPCODE_OWNED_MOVE, localBase, operand);
      cursor = writeBinary(output, cursor, OPCODE_UTF8_FREEZE, localBase + 1, localBase);
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, localBase + 1);
    }

    if (opcode == STATEMENT_RETURN_FREEZE_MOVED_UTF8) {
      cursor = writeBinary(output, cursor, OPCODE_UTF8_FREEZE, localBase, operand);
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, localBase);
    }

    if (opcode == STATEMENT_DROP_MOVED_OWNED) {
      return writeUnary(output, cursor, OPCODE_BUFFER_DROP, operand);
    }

    if (opcode == STATEMENT_DROP_OWNED_NAMED) {
      cursor = writeBinary(output, cursor, OPCODE_OWNED_MOVE, localBase, operand);
      return writeUnary(output, cursor, OPCODE_BUFFER_DROP, localBase);
    }

    return -1;
  }
}
