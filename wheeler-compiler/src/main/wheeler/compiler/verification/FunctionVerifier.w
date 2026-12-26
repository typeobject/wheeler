//! Checks descriptor order, type windows and both directions of each function.

module wheeler.compiler.function_verifier;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.entry_signatures;
import wheeler.compiler.instruction_verifier;
import wheeler.compiler.opcodes;
import wheeler.compiler.type_codes;
import wheeler.compiler.type_kinds;
import wheeler.core.encoding.binary;

classical class FunctionVerifier {
  private const long DESCRIPTOR_BYTES = 40;
  private const long MAX_RESULT_RELATION_BYTES = 40;
  private const long NO_INVERSE = 4294967295;

  private record Descriptor(
    long flags,
    long forward,
    long forwardBytes,
    long inverse,
    long inverseBytes,
    long parameters,
    long locals,
    long firstType
  ) {}

  private Descriptor readDescriptor(borrow byteview artifact, long start) {
    return new Descriptor(
      readUnsigned(artifact, start + 8, 4),
      readUnsigned(artifact, start + 12, 4),
      readUnsigned(artifact, start + 16, 4),
      readUnsigned(artifact, start + 20, 4),
      readUnsigned(artifact, start + 24, 4),
      readUnsigned(artifact, start + 28, 4),
      readUnsigned(artifact, start + 32, 4),
      readUnsigned(artifact, start + 36, 4)
    );
  }

  private boolean validType(long code, FunctionTables tables) {
    // Primitive codes occupy the contiguous interval from signed to Done.
    if (0 < code) {
      if (code < TYPE_DONE + 1) {
        return true;
      }
    }

    long kind = code & TYPE_KIND_MASK;
    if (kind == TYPE_RECORD) {
      return typeDescriptor(code) < tables.records;
    }

    if (kind == TYPE_VARIANT) {
      return typeDescriptor(code) < tables.cases;
    }

    if (kind == TYPE_ARRAY) {
      return typeDescriptor(code) < tables.arrays;
    }

    if (kind == TYPE_SLICE) {
      return typeDescriptor(code) < tables.slices;
    }

    return false;
  }

  private boolean validResult(long code, FunctionTables tables) {
    // Borrowed storage and slices cannot outlive this frame.
    if (TYPE_UTF8_BORROW - 1 < code) {
      if (code < TYPE_BYTE_VIEW + 1) {
        return false;
      }
    }

    if ((code & TYPE_KIND_MASK) == TYPE_SLICE) {
      return false;
    }

    return validType(code, tables);
  }

  private boolean validEntry(borrow byteview artifact, long start, long parameters) {
    long first = 0;
    long second = 0;
    if (0 < parameters) {
      first = readUnsigned(artifact, start, 4);
    }

    if (1 < parameters) {
      second = readUnsigned(artifact, start + 4, 4);
    }

    return entryParameterTypesValid(parameters, first, second);
  }

  private boolean validCodeRange(Descriptor row, long expected, long codeBytes) {
    if (row.forward != expected) {
      return false;
    }

    if (row.forwardBytes < 8) {
      return false;
    }

    long end = expected + row.forwardBytes;
    if (codeBytes < end + row.inverseBytes) {
      return false;
    }

    if (row.flags == 1) {
      if (row.parameters != 0) {
        return false;
      }
    } else {
      if (row.flags != 13) {
        if (row.inverse != NO_INVERSE) {
          return false;
        }

        return row.inverseBytes == 0;
      }
    }

    // A reversible body owns the next, equally long code window.
    if (row.inverse != end) {
      return false;
    }

    return row.inverseBytes == row.forwardBytes;
  }

  private boolean sameRelation(
    borrow byteview artifact,
    long forward,
    long inverse,
    long length
  ) {
    long cursor = 0;
    while (cursor < length) limit MAX_RESULT_RELATION_BYTES {
      if (artifact[forward + cursor] != artifact[inverse + cursor]) {
        return false;
      }

      cursor += 1;
    }

    return true;
  }

  private boolean sourceParameter(
    borrow byteview artifact,
    long start,
    long count,
    long type,
    long operand
  ) {
    long source = readSigned(artifact, operand);
    if (source < 0) {
      return false;
    }

    if (source < count) {
      return readUnsigned(artifact, start + source * 4, 4) == type;
    }

    return false;
  }

  private boolean validRelation(
    borrow byteview artifact,
    long code,
    Descriptor row,
    long types,
    long result
  ) {
    if (result != TYPE_SIGNED) {
      if (result != TYPE_BOOLEAN) {
        return false;
      }
    }

    // The final two locals hold occupancy and the value. Neither may alias
    // a parameter used to reconstruct the result during inverse execution.
    if (row.locals < row.parameters + 2) {
      return false;
    }

    long end = types + row.locals * 4;
    if (readUnsigned(artifact, end - 8, 4) != TYPE_BOOLEAN) {
      return false;
    }

    if (readUnsigned(artifact, end - 4, 4) != result) {
      return false;
    }

    long forward = code + row.forward;
    long opcode = readUnsigned(artifact, forward, 2);
    long length = readUnsigned(artifact, forward + 4, 4);
    if (length < 24) {
      return false;
    }

    if (MAX_RESULT_RELATION_BYTES < length) {
      return false;
    }

    if (row.forwardBytes < length) {
      return false;
    }

    if (row.flags == 13) {
      if (sameRelation(artifact, forward, code + row.inverse, length) == false) {
        return false;
      }
    }

    if (opcode == OPCODE_RESULT_FILL_CONSTANT) {
      if (result == TYPE_BOOLEAN) {
        long value = readSigned(artifact, forward + 16);
        if (value == 0) {
          return true;
        }

        return value == 1;
      }

      return true;
    }

    if (
      sourceParameter(artifact, types, row.parameters, result, forward + 16) == false
    ) {
      return false;
    }

    if (opcode == OPCODE_RESULT_FILL_SOURCE) {
      return true;
    }

    if (result != TYPE_SIGNED) {
      return false;
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY_SOURCES) {
      if (length != MAX_RESULT_RELATION_BYTES) {
        return false;
      }

      return sourceParameter(artifact, types, row.parameters, result, forward + 32);
    }

    return opcode == OPCODE_RESULT_FILL_BINARY;
  }

  private long verifyBody(
    borrow byteview artifact,
    FunctionTables tables,
    Descriptor row,
    long types,
    long result,
    long slot,
    long entry,
    long start,
    long length
  ) {
    BodyTypes body = new BodyTypes(row.locals, types, result, slot, entry);
    return verifiedInstructionCount(artifact, tables, body, tables.code + start, length);
  }

  private long verifyDescriptor(
    borrow byteview artifact,
    FunctionTables tables,
    Descriptor row,
    long types,
    long entry,
    long resultCount
  ) {
    long result = 0;
    if (resultCount == 1) {
      result = readUnsigned(artifact, types, 4);
      if (validResult(result, tables) == false) {
        return 0;
      }

      types += 4;
    }

    if (entry == 1) {
      if (row.flags != 0) {
        return 0;
      }

      if (validEntry(artifact, types, row.parameters) == false) {
        return 0;
      }
    }

    long local = 0;
    while (local < row.locals) limit INTERPRETER_LOCAL_WIDTH {
      if (validType(readUnsigned(artifact, types + local * 4, 4), tables) == false) {
        return 0;
      }

      local += 1;
    }

    long slot = 0;
    if (11 < row.flags) {
      if (validRelation(artifact, tables.code, row, types, result) == false) {
        return 0;
      }

      slot = 1;
    }

    long forward = verifyBody(
      artifact,
      tables,
      row,
      types,
      result,
      slot,
      entry,
      row.forward,
      row.forwardBytes
    );
    if (forward == 0) {
      return 0;
    }

    if (row.inverseBytes == 0) {
      return forward;
    }

    long inverse = verifyBody(
      artifact,
      tables,
      row,
      types,
      result,
      slot,
      0,
      row.inverse,
      row.inverseBytes
    );
    if (inverse == 0) {
      return 0;
    }

    return forward + inverse;
  }

  private long resultWidth(long flags) {
    if (flags < 2) {
      return 0;
    }

    if (flags == 4) {
      return 1;
    }

    if (flags == 12) {
      return 1;
    }

    if (flags == 13) {
      return 1;
    }

    return -1;
  }

  // Prove every window before reading a single call. An earlier body can
  // refer to the last descriptor and its serialized result prefix.
  private long verifyWindows(borrow byteview artifact, FunctionTables tables, long length) {
    if (tables.count < 1) {
      return 0;
    }

    if (MAX_CLOSURE_FUNCTIONS < tables.count) {
      return 0;
    }

    if (MAX_LINKED_CODE_BYTES < tables.codeBytes) {
      return 0;
    }

    if (tables.entry < 0) {
      return 0;
    }

    if (tables.count < tables.entry + 1) {
      return 0;
    }

    long descriptors = tables.functions + 4;
    long typeTable = descriptors + tables.count * DESCRIPTOR_BYTES;
    long end = tables.functions + length;
    if (end < typeTable) {
      return 0;
    }

    long nextCode = 0;
    long nextType = 0;
    long function = 0;
    while (function < tables.count) limit MAX_CLOSURE_FUNCTIONS {
      long start = descriptors + function * DESCRIPTOR_BYTES;
      if (readUnsigned(artifact, start, 4) != function) {
        return 0;
      }

      if (tables.strings < readUnsigned(artifact, start + 4, 4) + 1) {
        return 0;
      }

      Descriptor row = readDescriptor(artifact, start);
      if (validCodeRange(row, nextCode, tables.codeBytes) == false) {
        return 0;
      }

      if (INTERPRETER_LOCAL_WIDTH < row.locals) {
        return 0;
      }

      if (row.locals < row.parameters) {
        return 0;
      }

      // Only the serialized type table includes a result prefix.
      long width = resultWidth(row.flags);
      if (width < 0) {
        return 0;
      }

      if (row.firstType != nextType) {
        return 0;
      }

      nextType += width + row.locals;
      nextCode += row.forwardBytes + row.inverseBytes;
      function += 1;
    }

    if (MAX_CLOSURE_LOCAL_TYPES < nextType) {
      return 0;
    }

    if (nextCode != tables.codeBytes) {
      return 0;
    }

    if (typeTable + nextType * 4 != end) {
      return 0;
    }

    return 1;
  }

  /// Checks every forward and inverse body against the complete table.
  /// Both profiles share frame, call, and result-slot rules.
  public long verifyFunctions(borrow byteview artifact, FunctionTables tables, long length) {
    if (verifyWindows(artifact, tables, length) == 0) {
      return 0;
    }

    long descriptors = tables.functions + 4;
    long typeTable = descriptors + tables.count * DESCRIPTOR_BYTES;
    long instructions = 0;
    long function = 0;
    while (function < tables.count) limit MAX_CLOSURE_FUNCTIONS {
      Descriptor row = readDescriptor(artifact, descriptors + function * DESCRIPTOR_BYTES);
      long types = typeTable + row.firstType * 4;
      long width = resultWidth(row.flags);
      long entry = 0;
      if (function == tables.entry) {
        entry = 1;
      }

      long count = verifyDescriptor(artifact, tables, row, types, entry, width);
      if (count == 0) {
        return 0;
      }

      instructions += count;
      if (MAX_CLOSURE_INSTRUCTIONS < instructions) {
        return 0;
      }

      function += 1;
    }

    return 1;
  }
}
