//! Encodes reads and writes through borrowed storage.

module wheeler.compiler.borrowed_intrinsic_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.borrowed_intrinsic_shapes;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.local_type_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class BorrowedIntrinsicCodegen {
  private long mutationOpcode(long opcode) {
    if (opcode == STATEMENT_SET_WORD) {
      return OPCODE_WORDS_SET;
    }

    if (opcode == STATEMENT_SET_BYTE) {
      return OPCODE_BYTES_SET;
    }

    if (opcode == STATEMENT_SET_OWNED_BYTE) {
      return OPCODE_BYTES_SET;
    }

    if (opcode == STATEMENT_MAP_PUT) {
      return OPCODE_MAP_PUT;
    }

    return -1;
  }

  private long indexedOpcode(long opcode, long type) {
    if (opcode == STATEMENT_LOCAL_MAP_GET) {
      return OPCODE_MAP_GET;
    }

    if (opcode == STATEMENT_RETURN_MAP_GET) {
      return OPCODE_MAP_GET;
    }

    if (opcode == STATEMENT_LOCAL_MAP_HAS) {
      return OPCODE_MAP_HAS;
    }

    if (opcode == STATEMENT_RETURN_MAP_HAS) {
      return OPCODE_MAP_HAS;
    }

    if (opcode == STATEMENT_LOCAL_UTF8_WIDTH) {
      return OPCODE_UTF8_WIDTH;
    }

    if (opcode == STATEMENT_RETURN_UTF8_WIDTH) {
      return OPCODE_UTF8_WIDTH;
    }

    if (opcode == STATEMENT_LOCAL_UTF8_SCALAR) {
      return OPCODE_UTF8_SCALAR;
    }

    if (opcode == STATEMENT_RETURN_UTF8_SCALAR) {
      return OPCODE_UTF8_SCALAR;
    }

    if (opcode != STATEMENT_LOCAL_BUFFER_GET) {
      if (opcode != STATEMENT_RETURN_BUFFER_GET) {
        return -1;
      }
    }

    // Fixed arrays pack the element count above the canonical type code.
    long source = type % TYPE_SOURCE_METADATA_SCALE;
    if (source == TYPE_WORDS_BORROW) {
      return OPCODE_WORDS_GET;
    }

    if (source == TYPE_ARRAY) {
      return OPCODE_ARRAY_GET;
    }

    return OPCODE_BYTES_GET;
  }

  private long defaultOwner(long operation) {
    if (operation == OPCODE_WORDS_SET) {
      return TYPE_WORDS_BORROW;
    }

    if (operation == OPCODE_UTF8_WIDTH) {
      return TYPE_UTF8_BORROW;
    }

    if (operation == OPCODE_UTF8_SCALAR) {
      return TYPE_UTF8_BORROW;
    }

    if (operation == OPCODE_MAP_PUT) {
      return TYPE_LONG_MAP_BORROW;
    }

    if (operation == OPCODE_MAP_GET) {
      return TYPE_LONG_MAP_BORROW;
    }

    if (operation == OPCODE_MAP_HAS) {
      return TYPE_LONG_MAP_BORROW;
    }

    return TYPE_BYTES_BORROW;
  }

  /// An untyped entry passes zero for the owner type. Helpers carry the
  /// declared type, including the descriptor of a fixed array parameter.
  public long writeBorrowedIntrinsicTypes(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long owner,
    long indexType,
    long resultType
  ) {
    long mutation = mutationOpcode(opcode);
    if (-1 < mutation) {
      if (owner == 0) {
        owner = defaultOwner(mutation);
      }

      if (opcode == STATEMENT_SET_OWNED_BYTE) {
        owner = TYPE_BYTES;
      }

      cursor = writeLocalType(output, cursor, owner);
      cursor = writeSignedLocalType(output, cursor);
      return writeSignedLocalType(output, cursor);
    }

    long operation = indexedOpcode(opcode, owner);
    if (operation < 0) {
      if (opcode != STATEMENT_LOCAL_BUFFER_LENGTH) {
        if (opcode != STATEMENT_RETURN_BUFFER_LENGTH) {
          return -1;
        }
      }
    }

    if (owner == 0) {
      owner = defaultOwner(operation);
    }

    cursor = writeLocalType(output, cursor, owner);
    if (opcode == STATEMENT_RETURN_BUFFER_LENGTH) {
      return writeLocalType(output, cursor, resultType);
    }

    if (-1 < operation) {
      cursor = writeLocalType(output, cursor, indexType);
    }

    long type = TYPE_SIGNED;
    if (operation == OPCODE_MAP_HAS) {
      type = TYPE_BOOLEAN;
    }

    cursor = writeLocalType(output, cursor, type);
    if (-1 < borrowedIntrinsicResultOffset(opcode)) {
      return writeLocalType(output, cursor, type);
    }

    return cursor;
  }

  private long writeMutation(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operation,
    long owner,
    long sources,
    long base
  ) {
    long move = OPCODE_LOCAL_MOVE;
    if (opcode == STATEMENT_SET_OWNED_BYTE) {
      move = OPCODE_OWNED_MOVE;
    }

    long index = sources / INTRINSIC_LOCAL_SOURCE_COUNT;
    long value = sources % INTRINSIC_LOCAL_SOURCE_COUNT;
    cursor = writeBinary(output, cursor, move, base, owner);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, index);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 2, value);
    return writeTernary(output, cursor, operation, base, base + 1, base + 2);
  }

  /// Writes an intrinsic or returns minus one before touching any output.
  public long writeBorrowedIntrinsicStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long firstSourceType
  ) {
    long mutation = mutationOpcode(opcode);
    if (-1 < mutation) {
      return writeMutation(
        output,
        cursor,
        opcode,
        mutation,
        operand,
        secondaryOperand,
        localBase
      );
    }

    long operation = indexedOpcode(opcode, firstSourceType);
    long result = localBase + 2;
    if (-1 < operation) {
      cursor = writeScalarPair(
        output,
        cursor,
        localBase,
        OPCODE_LOCAL_MOVE,
        operand,
        OPCODE_LOCAL_MOVE,
        secondaryOperand,
        operation
      );
    } else {
      if (opcode != STATEMENT_RETURN_BUFFER_LENGTH) {
        if (opcode != STATEMENT_LOCAL_BUFFER_LENGTH) {
          return -1;
        }
      }

      result = localBase + 1;
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase, operand);
      cursor = writeBinary(output, cursor, OPCODE_BUFFER_LENGTH, result, localBase);
    }

    // A declaration has one more local than a direct return. Use the same
    // result offset that name resolution assigns to the declared value.
    long offset = borrowedIntrinsicResultOffset(opcode);
    if (offset < 0) {
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, result);
    }

    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + offset, result);
  }
}
