//! Emits indexed buffer operations in source evaluation order.

module wheeler.compiler.closure.loop_offset_instruction_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class LoopOffsetInstructionEncoding {
  // Each local occupies one byte. The flags above the local tuple tell us
  // which owners need a temporary before we can evaluate their index.
  private const long PAIR = 65536;
  private const long TRIPLE = 16777216;
  private const long QUAD = 4294967296;
  private const long QUINT = 1099511627776;
  private const long LITERAL_INDEX_OFFSET_SCALE = 2 * PAIR;

  /// The same plan drives local allocation, instruction counts and byte offsets.
  public record LoopBodyInstructionExtent(
    long localCount,
    long instructionCount,
    long length,
    boolean valid
  ) {}

  private long readOpcode(long opcode) {
    if (opcode == BODY_WORDS_GET) {
      return OPCODE_WORDS_GET;
    }

    if (opcode == BODY_WORDS_GET_OFFSET) {
      return OPCODE_WORDS_GET;
    }

    if (opcode == BODY_BYTES_GET) {
      return OPCODE_BYTES_GET;
    }

    if (opcode == BODY_BYTEVIEW_GET) {
      return OPCODE_BYTES_GET;
    }

    return -1;
  }

  private long storeOpcode(long opcode) {
    if (opcode == BODY_WORDS_SET) {
      return OPCODE_WORDS_SET;
    }

    if (opcode == BODY_BYTES_SET) {
      return OPCODE_BYTES_SET;
    }

    return -1;
  }

  private long copyScale(long opcode) {
    if (opcode == BODY_BYTEVIEW_TO_BYTES_COPY_SUM) {
      return QUINT;
    }

    if (opcode == BODY_WORDS_COPY) {
      return QUAD;
    }

    if (opcode == BODY_BYTES_COPY) {
      return QUAD;
    }

    if (opcode == BODY_BYTEVIEW_TO_BYTES_COPY) {
      return QUAD;
    }

    return -1;
  }

  /// The low bytes hold frame locals in evaluation order. A projection
  /// has two locals. The copy form adds a second owner and its index.
  /// A read with a constant offset still has only two local operands.
  public long loopTupleScale(long opcode) {
    if (opcode == BODY_UTF8_SCALAR) {
      return PAIR;
    }

    if (opcode == BODY_UTF8_WIDTH) {
      return PAIR;
    }

    if (-1 < readOpcode(opcode)) {
      return PAIR;
    }

    if (-1 < storeOpcode(opcode)) {
      return TRIPLE;
    }

    return copyScale(opcode);
  }

  private LoopBodyInstructionExtent bufferExtent(
    long locals,
    long count,
    long length,
    long loans
  ) {
    // Each borrowed owner adds exactly one LOCAL_MOVE. An index sum adds
    // one load and one LOCAL_ADD in place of the plain index load.
    return new LoopBodyInstructionExtent(
      locals + loans,
      count + loans,
      length + 24 * loans,
      true
    );
  }

  /// Rejects high bits outside the packed tuple before any owner move.
  public LoopBodyInstructionExtent loopBufferExtent(long opcode, long operand) {
    if (-1 < operand) {
      if (opcode == BODY_WORDS_GET_OFFSET) {
        if (operand / LITERAL_INDEX_OFFSET_SCALE < 65536) {
          return bufferExtent(5, 5, 136, operand / PAIR % 2);
        }

        return new LoopBodyInstructionExtent(-1, 0, 0, false);
      }

      if (-1 < readOpcode(opcode)) {
        if (operand < PAIR * 2) {
          return bufferExtent(3, 3, 80, operand / PAIR);
        }
      }

      if (-1 < storeOpcode(opcode)) {
        if (operand < TRIPLE * 2) {
          return bufferExtent(2, 3, 80, operand / TRIPLE);
        }
      }

      long scale = copyScale(opcode);
      if (0 < scale) {
        long flags = operand / scale;
        if (flags < 4) {
          long loans = flags % 2 + flags / 2;
          if (scale == QUINT) {
            return bufferExtent(5, 6, 168, loans);
          }

          return bufferExtent(3, 4, 112, loans);
        }
      }
    }

    return new LoopBodyInstructionExtent(-1, 0, 0, false);
  }

  /// Each borrowed owner needs a typed temporary. All other operands in
  /// this window are signed indices, sums or values.
  public long loopBufferLocalType(long opcode, long operand, long offset) {
    long type = TYPE_BYTES_BORROW;
    if (opcode == BODY_WORDS_COPY) {
      type = TYPE_WORDS_BORROW;
    }

    long scale = copyScale(opcode);
    if (0 < scale) {
      long flags = operand / scale;
      long destination = flags % 2;
      if (destination == 1) {
        if (offset == 0) {
          return type;
        }
      }

      if (flags / 2 == 1) {
        if (offset == destination + 1) {
          if (opcode != BODY_BYTES_COPY) {
            if (opcode != BODY_WORDS_COPY) {
              return TYPE_BYTE_VIEW;
            }
          }

          return type;
        }
      }

      return TYPE_SIGNED;
    }

    if (offset == 0) {
      long read = readOpcode(opcode);
      if (-1 < read) {
        if (operand / PAIR % 2 == 1) {
          if (read == OPCODE_WORDS_GET) {
            return TYPE_WORDS_BORROW;
          }

          if (opcode == BODY_BYTEVIEW_GET) {
            return TYPE_BYTE_VIEW;
          }

          return TYPE_BYTES_BORROW;
        }
      }

      long store = storeOpcode(opcode);
      if (-1 < store) {
        if (operand / TRIPLE == 1) {
          if (store == OPCODE_WORDS_SET) {
            return TYPE_WORDS_BORROW;
          }

          return TYPE_BYTES_BORROW;
        }
      }
    }

    return TYPE_SIGNED;
  }

  private long writeRead(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long operand,
    long operation
  ) {
    long owner = operand / 256 % 256;
    long index = operand % 256;
    if (operand / PAIR % 2 == 1) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, owner);
      owner = base;
      base += 1;
    }

    if (opcode == BODY_WORDS_GET_OFFSET) {
      long literal = operand / LITERAL_INDEX_OFFSET_SCALE;
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_CONST,
        literal,
        OPCODE_LOCAL_MOVE,
        index,
        OPCODE_LOCAL_ADD
      );
      base += 2;
    } else {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, index);
    }

    cursor = writeTernary(output, cursor, operation, base + 1, owner, base);
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 2, base + 1);
  }

  private long writeStore(
    borrow mut bytes output,
    long cursor,
    long base,
    long operand,
    long operation
  ) {
    long owner = operand / PAIR % 256;
    if (0 < operand / TRIPLE) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, owner);
      owner = base;
      base += 1;
    }

    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, operand / 256 % 256);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, operand % 256);
    return writeTernary(output, cursor, operation, owner, base, base + 1);
  }

  private long writeCopy(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long operand,
    long scale
  ) {
    long read = OPCODE_BYTES_GET;
    long store = OPCODE_BYTES_SET;
    if (opcode == BODY_WORDS_COPY) {
      read = OPCODE_WORDS_GET;
      store = OPCODE_WORDS_SET;
    }

    // The destination precedes the source in both tuples. A sum inserts
    // one more source local, so decode the destination from the high end.
    long flags = operand / scale;
    long destination = operand / (scale / PAIR) % PAIR;
    long owner = destination / 256;
    if (flags % 2 == 1) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, owner);
      owner = base;
      base += 1;
    }

    long index = base;
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, index, destination % 256);
    base += 1;

    long source = operand / (scale / TRIPLE) % 256;
    if (0 < flags / 2) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, source);
      source = base;
      base += 1;
    }

    if (scale == QUINT) {
      cursor = writeScalarPair(
        output,
        cursor,
        base,
        OPCODE_LOCAL_MOVE,
        operand / 256 % 256,
        OPCODE_LOCAL_MOVE,
        operand % 256,
        OPCODE_LOCAL_ADD
      );
      base += 2;
    } else {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, operand % 256);
    }

    cursor = writeTernary(output, cursor, read, base + 1, source, base);
    return writeTernary(output, cursor, store, owner, index, base + 1);
  }

  /// Emits one measured access. Only read declarations copy the result to a local.
  public long writeLoopBufferInstruction(
    borrow mut bytes output,
    long cursor,
    long localBase,
    long opcode,
    long operand
  ) {
    long read = readOpcode(opcode);
    if (-1 < read) {
      return writeRead(output, cursor, localBase, opcode, operand, read);
    }

    long store = storeOpcode(opcode);
    if (-1 < store) {
      return writeStore(output, cursor, localBase, operand, store);
    }

    long scale = copyScale(opcode);
    if (scale < 0) {
      return -1;
    }

    return writeCopy(output, cursor, localBase, opcode, operand, scale);
  }
}
