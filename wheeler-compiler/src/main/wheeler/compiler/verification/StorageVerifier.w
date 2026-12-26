//! Checks ownership, storage and host output operands against frame types.

module wheeler.compiler.storage_verifier;

import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class StorageVerifier {
  // REGION_NEW declares a ceiling. The linker checks the bytecode contract
  // without reserving the region. The interpreter also needs its own arena.
  private const long REGION_BYTE_LIMIT = 1073741824;
  private const long REGION_OBJECT_LIMIT = 65535;

  /// An owner can only move. It cannot participate in scalar copy or equality.
  public boolean ownedType(long code) {
    if (code < TYPE_REGION) {
      return false;
    }

    return code < TYPE_UTF8 + 1;
  }

  /// All table indices occupy eight bytes on the wire and fit in four.
  /// Reject a nonzero high word before computing an offset or window end.
  public long indexOperand(borrow byteview artifact, long start) {
    if (readUnsigned(artifact, start + 4, 4) != 0) {
      return -1;
    }

    return readUnsigned(artifact, start, 4);
  }

  /// Zero is never a local type. Use it to report an invalid operand without
  /// reading the next frame or treating a missing value as a signed local.
  public long operandType(borrow byteview artifact, long types, long count, long start) {
    long local = indexOperand(artifact, start);
    if (local < 0) {
      return 0;
    }

    if (local < count) {
      return readUnsigned(artifact, types + local * 4, 4);
    }

    return 0;
  }

  private boolean ownerOrLoan(long code, long owner) {
    if (code == owner) {
      return true;
    }

    if (owner == TYPE_REGION) {
      return code == TYPE_REGION_BORROW;
    }

    if (owner == TYPE_WORDS) {
      return code == TYPE_WORDS_BORROW;
    }

    if (owner == TYPE_BYTES) {
      return code == TYPE_BYTES_BORROW;
    }

    if (owner == TYPE_UTF8) {
      return code == TYPE_UTF8_BORROW;
    }

    return code == TYPE_LONG_MAP_BORROW;
  }

  private boolean textSequence(long code) {
    if (ownerOrLoan(code, TYPE_BYTES)) {
      return true;
    }

    return ownerOrLoan(code, TYPE_UTF8);
  }

  private boolean regionValid(borrow byteview artifact, long cursor, boolean linked) {
    long size = indexOperand(artifact, cursor + 16);
    long objects = indexOperand(artifact, cursor + 24);
    if (size < 1) {
      return false;
    }

    if (objects < 1) {
      return false;
    }

    if (linked) {
      if (REGION_BYTE_LIMIT < size) {
        return false;
      }

      return objects < REGION_OBJECT_LIMIT + 1;
    }

    if (INTERPRETER_STORAGE_WORDS * 8 < size) {
      return false;
    }

    return objects < INTERPRETER_STORAGE_COUNT + 1;
  }

  private boolean bufferLoan(long destination, long source) {
    if (destination == TYPE_WORDS_BORROW) {
      return ownerOrLoan(source, TYPE_WORDS);
    }

    if (destination == TYPE_BYTE_VIEW) {
      if (source == TYPE_BYTE_VIEW) {
        return true;
      }
    } else {
      if (destination != TYPE_BYTES_BORROW) {
        return false;
      }
    }

    // A read-only host view cannot become a mutable bytes loan.
    return ownerOrLoan(source, TYPE_BYTES);
  }

  private boolean pairValid(long opcode, long destination, long source) {
    if (opcode == OPCODE_OWNED_MOVE) {
      if (ownedType(destination)) {
        return destination == source;
      }

      return false;
    }

    if (opcode == OPCODE_BUFFER_BORROW) {
      return bufferLoan(destination, source);
    }

    if (opcode == OPCODE_UTF8_FREEZE) {
      if (destination == TYPE_UTF8) {
        return source == TYPE_BYTES;
      }

      return false;
    }

    if (opcode == OPCODE_REGION_BORROW) {
      if (destination == TYPE_REGION_BORROW) {
        return ownerOrLoan(source, TYPE_REGION);
      }

      return false;
    }

    if (opcode == OPCODE_MAP_BORROW) {
      if (destination == TYPE_LONG_MAP_BORROW) {
        return ownerOrLoan(source, TYPE_LONG_MAP);
      }

      return false;
    }

    if (opcode == OPCODE_UTF8_BORROW) {
      if (destination == TYPE_UTF8_BORROW) {
        return ownerOrLoan(source, TYPE_UTF8);
      }

      return false;
    }

    if (opcode == OPCODE_UTF8_VALID) {
      if (destination == TYPE_BOOLEAN) {
        return textSequence(source);
      }

      return false;
    }

    if (destination != TYPE_SIGNED) {
      return false;
    }

    if (opcode == OPCODE_UTF8_COUNT) {
      return textSequence(source);
    }

    if (opcode == OPCODE_BUFFER_LENGTH) {
      if (source == TYPE_BYTE_VIEW) {
        return true;
      }

      if (ownerOrLoan(source, TYPE_WORDS)) {
        return true;
      }

      return textSequence(source);
    }

    return false;
  }

  private boolean indexedValid(long opcode, long first, long second) {
    // The last operand is always a signed length, key, index or value.
    // Writes take the owner first. Reads take the destination first.
    if (opcode == OPCODE_WORDS_ALLOC) {
      if (first == TYPE_WORDS) {
        return ownerOrLoan(second, TYPE_REGION);
      }

      return false;
    }

    if (opcode == OPCODE_BYTES_ALLOC) {
      if (first == TYPE_BYTES) {
        return ownerOrLoan(second, TYPE_REGION);
      }

      return false;
    }

    if (opcode == OPCODE_MAP_ALLOC) {
      if (first == TYPE_LONG_MAP) {
        return ownerOrLoan(second, TYPE_REGION);
      }

      return false;
    }

    if (second == TYPE_SIGNED) {
      if (opcode == OPCODE_WORDS_SET) {
        return ownerOrLoan(first, TYPE_WORDS);
      }

      if (opcode == OPCODE_BYTES_SET) {
        return ownerOrLoan(first, TYPE_BYTES);
      }

      if (opcode == OPCODE_MAP_PUT) {
        return ownerOrLoan(first, TYPE_LONG_MAP);
      }
    }

    if (opcode == OPCODE_MAP_HAS) {
      if (first == TYPE_BOOLEAN) {
        return ownerOrLoan(second, TYPE_LONG_MAP);
      }

      return false;
    }

    if (first != TYPE_SIGNED) {
      return false;
    }

    if (opcode == OPCODE_MAP_GET) {
      return ownerOrLoan(second, TYPE_LONG_MAP);
    }

    if (opcode == OPCODE_WORDS_GET) {
      return ownerOrLoan(second, TYPE_WORDS);
    }

    if (opcode == OPCODE_BYTES_GET) {
      if (second == TYPE_BYTE_VIEW) {
        return true;
      }

      return ownerOrLoan(second, TYPE_BYTES);
    }

    if (opcode == OPCODE_UTF8_SCALAR) {
      return textSequence(second);
    }

    if (opcode == OPCODE_UTF8_WIDTH) {
      return textSequence(second);
    }

    return false;
  }

  /// The instruction reader has checked arity and byte extent. Only
  /// REGION_NEW carries immediates in place of the second and third locals.
  public boolean storageOperandsValid(
    borrow byteview artifact,
    long cursor,
    long opcode,
    long arity,
    long count,
    long types,
    boolean linked
  ) {
    long first = operandType(artifact, types, count, cursor + 8);
    if (opcode == OPCODE_REGION_NEW) {
      if (first != TYPE_REGION) {
        return false;
      }

      return regionValid(artifact, cursor, linked);
    }

    if (opcode == OPCODE_REGION_DROP) {
      return first == TYPE_REGION;
    }

    if (opcode == OPCODE_BUFFER_DROP) {
      if (first == TYPE_REGION) {
        return false;
      }

      return ownedType(first);
    }

    long second = operandType(artifact, types, count, cursor + 16);
    if (arity == 2) {
      return pairValid(opcode, first, second);
    }

    if (arity == 3) {
      if (operandType(artifact, types, count, cursor + 24) == TYPE_SIGNED) {
        return indexedValid(opcode, first, second);
      }
    }

    return false;
  }
}
