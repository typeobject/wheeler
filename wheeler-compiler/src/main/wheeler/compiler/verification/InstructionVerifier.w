//! Checks instruction framing, calls, local types and branch targets.

module wheeler.compiler.instruction_verifier;

import wheeler.compiler.aggregate_verifier;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcode_kinds;
import wheeler.compiler.opcodes;
import wheeler.compiler.result_slot_verifier;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.storage_verifier;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class InstructionVerifier {
  private const long DESCRIPTOR_BYTES = 40;

  /// Coordinates shared by every body. A call may name a later function,
  /// so the descriptor pass checks all type windows before reading code.
  public record FunctionTables(
    long functions,
    long types,
    long variants,
    long arrayTable,
    long code,
    long codeBytes,
    long globals,
    long records,
    long cases,
    long arrays,
    long slices,
    long count,
    long entry,
    long strings,
    boolean linked
  ) {}

  /// The local type window excludes the function's serialized result prefix.
  public record BodyTypes(
    long locals,
    long types,
    long result,
    long slot,
    long entry,
    long flags
  ) {}

  /// A void inverse takes no arguments. Bit one marks the subset a
  /// circuit can lift. Bit zero must still name an inverse stream.
  public boolean reversibleVoid(long flags) {
    if (flags == 1) {
      return true;
    }

    return flags == 3;
  }

  private boolean coherentInstruction(long opcode) {
    if (opcode == OPCODE_RETURN) {
      return true;
    }

    if (opcode == OPCODE_CALL) {
      return true;
    }

    if (opcode == OPCODE_UNCALL) {
      return true;
    }

    return isGlobalConstantOpcode(opcode);
  }

  private long typeAt(borrow byteview artifact, BodyTypes body, long operand) {
    return operandType(artifact, body.types, body.locals, operand);
  }

  private boolean argumentsMatch(
    borrow byteview artifact,
    BodyTypes body,
    long base,
    long count,
    long targetTypes
  ) {
    long index = 0;
    while (index < count) limit INTERPRETER_LOCAL_WIDTH {
      long source = readUnsigned(artifact, body.types + (base + index) * 4, 4);
      if (source != readUnsigned(artifact, targetTypes + index * 4, 4)) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  private boolean validDestination(
    borrow byteview artifact,
    BodyTypes body,
    long start,
    long flags,
    long result,
    long base,
    long count,
    long opcode
  ) {
    long local = indexOperand(artifact, start);
    if (local < 0) {
      return false;
    }

    if (opcode == OPCODE_CALL_VALUE) {
      if (flags != 4) {
        return false;
      }

      return typeAt(artifact, body, start) == result;
    }

    if (flags != 13) {
      return false;
    }

    if (body.locals < local + 2) {
      return false;
    }

    // A result slot owns the occupancy bit and its payload together.
    if (0 < count) {
      if (base < local + 2) {
        if (local < base + count) {
          return false;
        }
      }
    }

    long types = body.types + local * 4;
    if (readUnsigned(artifact, types, 4) != TYPE_BOOLEAN) {
      return false;
    }

    return readUnsigned(artifact, types + 4, 4) == result;
  }

  private boolean validCall(
    borrow byteview artifact,
    FunctionTables tables,
    BodyTypes body,
    long cursor,
    long opcode
  ) {
    long target = indexOperand(artifact, cursor + 8);
    if (target < 0) {
      return false;
    }

    if (tables.count < target + 1) {
      return false;
    }

    long descriptor = tables.functions + 4 + target * DESCRIPTOR_BYTES;
    long flags = readUnsigned(artifact, descriptor + 8, 4);
    long count = readUnsigned(artifact, descriptor + 28, 4);
    if (body.flags == 3) {
      // The caller can lift a chain only if every edge stays coherent.
      // The instruction pass already excluded argument windows here.
      return flags == 3;
    }

    if (opcode == OPCODE_CALL) {
      if (count == 0) {
        return flags < 4;
      }

      return false;
    }

    if (opcode == OPCODE_UNCALL) {
      return reversibleVoid(flags);
    }

    long base = indexOperand(artifact, cursor + 16);
    if (base < 0) {
      return false;
    }

    if (body.locals < base + count) {
      return false;
    }

    if (indexOperand(artifact, cursor + 24) != count) {
      return false;
    }

    long offset = readUnsigned(artifact, descriptor + 36, 4);
    long types = tables.functions + 4 + tables.count * DESCRIPTOR_BYTES + offset * 4;
    if (opcode == OPCODE_CALL_VOID) {
      if (3 < flags) {
        return false;
      }
    } else {
      if (flags < 4) {
        return false;
      }

      long result = readUnsigned(artifact, types, 4);
      if (
        validDestination(artifact, body, cursor + 32, flags, result, base, count, opcode) == false
      ) {
        return false;
      }

      types += 4;
    }

    return argumentsMatch(artifact, body, base, count, types);
  }

  private boolean validSlot(
    borrow byteview artifact,
    BodyTypes body,
    long cursor,
    long opcode,
    long index
  ) {
    // The descriptor pass checked the preserved parameters, payload type
    // and equality of inverse bytes. The fill must precede the sole return.
    if (index == 0) {
      if (isResultFillOpcode(opcode) == false) {
        return false;
      }
    } else {
      if (index != 1) {
        return false;
      }

      if (opcode != OPCODE_RETURN_RESULT_SLOT) {
        return false;
      }
    }

    if (indexOperand(artifact, cursor + 8) != body.locals - 2) {
      return false;
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY) {
      return isResultBinaryOperation(indexOperand(artifact, cursor + 24));
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY_SOURCES) {
      return isResultBinaryOperation(indexOperand(artifact, cursor + 24));
    }

    return true;
  }

  private boolean validMath(
    borrow byteview artifact,
    BodyTypes body,
    long cursor,
    long opcode,
    long destination
  ) {
    long left = typeAt(artifact, body, cursor + 16);
    if (left == 0) {
      return false;
    }

    if (typeAt(artifact, body, cursor + 24) != left) {
      return false;
    }

    if (opcode == OPCODE_LOCAL_EQ) {
      if (ownedType(left)) {
        return false;
      }

      return destination == TYPE_BOOLEAN;
    }

    if (opcode == OPCODE_LOCAL_LT) {
      if (left == TYPE_SIGNED) {
        return destination == TYPE_BOOLEAN;
      }

      return false;
    }

    if (isLocalMathOpcode(opcode) == false) {
      return false;
    }

    if (left != destination) {
      return false;
    }

    if (opcode == OPCODE_LOCAL_XOR) {
      if (left == TYPE_BOOLEAN) {
        return true;
      }
    }

    return left == TYPE_SIGNED;
  }

  private boolean validLocal(
    borrow byteview artifact,
    FunctionTables tables,
    BodyTypes body,
    long cursor,
    long opcode,
    long arity
  ) {
    long first = typeAt(artifact, body, cursor + 8);
    if (first == 0) {
      return false;
    }

    if (arity == 3) {
      return validMath(artifact, body, cursor, opcode, first);
    }

    if (opcode == OPCODE_EXPECT_TRUE) {
      return first == TYPE_BOOLEAN;
    }

    if (opcode == OPCODE_LOCAL_CONST) {
      // Signed literals admit every bit pattern, including Long.MIN_VALUE.
      if (first == TYPE_SIGNED) {
        return true;
      }

      long value = indexOperand(artifact, cursor + 16);
      if (first == TYPE_BOOLEAN) {
        if (value == 1) {
          return true;
        }

        return value == 0;
      }

      if (first == TYPE_DONE) {
        return value == 0;
      }

      return false;
    }

    if (opcode == OPCODE_LOCAL_LOAD_GLOBAL) {
      long global = indexOperand(artifact, cursor + 16);
      if (global < 0) {
        return false;
      }

      if (global < tables.globals) {
        return first == TYPE_SIGNED;
      }

      return false;
    }

    long second = typeAt(artifact, body, cursor + 16);
    if (opcode == OPCODE_LOCAL_MOVE) {
      if (ownedType(first)) {
        return false;
      }

      return first == second;
    }

    if (opcode == OPCODE_LOCAL_LOOP_CHECK) {
      if (first == TYPE_SIGNED) {
        return second == TYPE_SIGNED;
      }
    }

    return false;
  }

  private boolean validOperands(
    borrow byteview artifact,
    FunctionTables tables,
    BodyTypes body,
    long cursor,
    long opcode,
    long arity
  ) {
    if (opcode == OPCODE_HALT) {
      return body.entry == 1;
    }

    if (opcode == OPCODE_RETURN) {
      if (body.entry == 0) {
        return body.result == 0;
      }

      return false;
    }

    if (opcode == OPCODE_CHECKPOINT) {
      return true;
    }

    // A barrier cannot appear in either stream of a reversible function,
    // even when no theorem asks the proof checker to compare the streams.
    if (opcode == OPCODE_COMMIT) {
      return body.flags % 2 == 0;
    }

    if (opcode == OPCODE_RETURN_VALUE) {
      if (0 < body.result) {
        return typeAt(artifact, body, cursor + 8) == body.result;
      }

      return false;
    }

    if (OPCODE_CALL - 1 < opcode) {
      if (opcode < OPCODE_RESULT_FILL_CONSTANT) {
        return validCall(artifact, tables, body, cursor, opcode);
      }
    }

    if (opcode == OPCODE_OUTPUT_LENGTH) {
      if (tables.linked == false) {
        return false;
      }

      if (body.entry != 1) {
        return false;
      }

      if (typeAt(artifact, body, cursor + 8) != TYPE_BYTES_BORROW) {
        return false;
      }

      return typeAt(artifact, body, cursor + 16) == TYPE_SIGNED;
    }

    if (OPCODE_OWNED_MOVE - 1 < opcode) {
      return storageOperandsValid(
        artifact,
        cursor,
        opcode,
        arity,
        body.locals,
        body.types,
        tables.linked
      );
    }

    if (OPCODE_RECORD_NEW - 1 < opcode) {
      return aggregateOperandsValid(
        artifact,
        cursor,
        opcode,
        tables.types + 8 + tables.globals * 16,
        tables.variants + 4,
        tables.arrayTable,
        tables.arrays,
        body.locals,
        body.types
      );
    }

    if (opcode == OPCODE_LOCAL_STORE_GLOBAL) {
      if (typeAt(artifact, body, cursor + 16) != TYPE_SIGNED) {
        return false;
      }
    } else {
      if (opcode != OPCODE_EXPECT_EQ) {
        if (isGlobalConstantOpcode(opcode) == false) {
          if (opcode < OPCODE_EXPECT_EQ) {
            return false;
          }

          return validLocal(artifact, tables, body, cursor, opcode, arity);
        }
      }
    }

    long global = indexOperand(artifact, cursor + 8);
    if (global < 0) {
      return false;
    }

    return global < tables.globals;
  }

  private long terminator(BodyTypes body) {
    if (body.entry == 1) {
      return OPCODE_HALT;
    }

    if (body.slot == 1) {
      return OPCODE_RETURN_RESULT_SLOT;
    }

    if (0 < body.result) {
      return OPCODE_RETURN_VALUE;
    }

    return OPCODE_RETURN;
  }

  private long branchTarget(borrow byteview artifact, BodyTypes body, long cursor, long opcode) {
    if (opcode == OPCODE_JUMP_IF_ZERO) {
      if (typeAt(artifact, body, cursor + 8) != TYPE_BOOLEAN) {
        return -1;
      }

      return indexOperand(artifact, cursor + 16);
    }

    return indexOperand(artifact, cursor + 8);
  }

  /// Returns zero for an invalid body. A valid one always has a terminator.
  public long verifiedInstructionCount(
    borrow byteview artifact,
    FunctionTables tables,
    BodyTypes body,
    long start,
    long length
  ) {
    long cursor = start;
    long end = start + length;
    long last = -1;
    long maximumTarget = -1;
    long count = 0;
    while (cursor < end) limit MAX_CODE_INSTRUCTIONS {
      if (end - cursor < 8) {
        return 0;
      }

      long opcode = readUnsigned(artifact, cursor, 2);
      long arity = expectedOperandCount(opcode);
      if (readUnsigned(artifact, cursor + 2, 2) != arity) {
        return 0;
      }

      long width = 8 + arity * 8;
      if (readUnsigned(artifact, cursor + 4, 4) != width) {
        return 0;
      }

      if (end - cursor < width) {
        return 0;
      }

      // Check both streams before dispatch. Branches otherwise bypass
      // operand validation and could escape the coherent instruction set.
      if (body.flags == 3) {
        if (coherentInstruction(opcode) == false) {
          return 0;
        }
      }

      boolean branch = opcode == OPCODE_JUMP;
      if (opcode == OPCODE_JUMP_IF_ZERO) {
        branch = true;
      }

      if (resultSlotBodyValid(body.slot)) {
        if (validSlot(artifact, body, cursor, opcode, count) == false) {
          return 0;
        }
      } else {
        if (branch) {
          // Instruction indices form a dense interval. Checking the largest
          // target at the end avoids a full rescan for each forward branch.
          long target = branchTarget(artifact, body, cursor, opcode);
          if (target < 0) {
            return 0;
          }

          if (maximumTarget < target) {
            maximumTarget = target;
          }
        } else {
          if (validOperands(artifact, tables, body, cursor, opcode, arity) == false) {
            return 0;
          }
        }
      }

      cursor += width;
      if (opcode == OPCODE_HALT) {
        if (cursor != end) {
          return 0;
        }
      }

      last = opcode;
      count += 1;
      if (count == MAX_CODE_INSTRUCTIONS) {
        if (cursor != end) {
          return 0;
        }
      }
    }

    if (count < maximumTarget + 1) {
      return 0;
    }

    if (last != terminator(body)) {
      return 0;
    }

    return count;
  }
}
