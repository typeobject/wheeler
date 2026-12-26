//! Inserts presence and payload locals for reversible value returns.

module wheeler.compiler.closure.reversible_result_composition;

import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class ReversibleResultComposition {
  private const long MAX_CALLABLES = 64;
  private const long MAX_CODE_BYTES = 262144;
  private const long MAX_LOCAL_TYPES = 4096;
  private const long MAX_LOCALS = 256;
  private const long RETURN_BYTES = 16;

  /// Reports the complete type extent after inserting result slots.
  public record ReversibleResultCompositionPlan(long typeCount, boolean valid) {}

  private void writeOpcode(long opcode, borrow mut bytes code, long start) {
    setByte(code, start, opcode % 256);
    setByte(code, start + 1, opcode / 256);
  }

  private boolean validRelation(long opcode, long resultType) {
    if (opcode == OPCODE_RESULT_FILL_SOURCE) {
      return true;
    }

    if (opcode == OPCODE_RESULT_FILL_CONSTANT) {
      return true;
    }

    if (resultType != TYPE_SIGNED) {
      return false;
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY) {
      return true;
    }

    return opcode == OPCODE_RESULT_FILL_BINARY_SOURCES;
  }

  // The final two instructions must agree on the return local. Existing
  // relations already use the right form. A plain move has the exact width
  // of a result fill, so changing both opcodes preserves branch coordinates.
  private long relationStart(
    borrow byteview code,
    long start,
    long end,
    long count,
    long resultType,
    long local
  ) {
    if (count < 2) {
      return -1;
    }

    long cursor = start;
    long previous = -1;
    long instruction = 0;
    while (instruction < count - 1) limit 32768 {
      if (end - cursor < 8) {
        return -1;
      }

      long length = readUnsigned(code, cursor + 4, 4);
      if (length < 8) {
        return -1;
      }

      previous = cursor;
      cursor += length;
      instruction += 1;
    }

    if (end - cursor != RETURN_BYTES) {
      return -1;
    }

    if (readUnsigned(code, cursor + 2, 2) != 1) {
      return -1;
    }

    if (readUnsigned(code, cursor + 4, 4) != RETURN_BYTES) {
      return -1;
    }

    long opcode = readUnsigned(code, previous, 2);
    long terminal = readUnsigned(code, cursor, 2);
    if (terminal == OPCODE_RETURN_RESULT_SLOT) {
      if (validRelation(opcode, resultType) == false) {
        return -1;
      }
    } else {
      if (terminal != OPCODE_RETURN_VALUE) {
        return -1;
      }

      if (opcode != OPCODE_LOCAL_MOVE) {
        return -1;
      }
    }

    long operands = expectedOperandCount(opcode);
    if (readUnsigned(code, previous + 2, 2) != operands) {
      return -1;
    }

    if (cursor - previous != 8 + operands * 8) {
      return -1;
    }

    if (readUnsigned(code, previous + 8, 8) != local) {
      return -1;
    }

    if (readUnsigned(code, cursor + 8, 8) != local) {
      return -1;
    }

    return previous;
  }

  private boolean validLocals(borrow mut words types, long first, long count, long owner) {
    long local = 0;
    while (local < count) limit MAX_LOCALS {
      if (types[first + local] != owner) {
        return false;
      }

      if (types[4096 + first + local] != local) {
        return false;
      }

      local += 1;
    }

    return true;
  }

  private long measure(
    long count,
    borrow mut words effects,
    borrow mut words results,
    borrow mut words callables,
    borrow mut words types,
    long typeCount,
    borrow byteview code,
    long codeLength,
    borrow mut words relations
  ) {
    long extra = 0;
    long first = 0;
    long cursor = 0;
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      long width = callables[64 + row];
      long steps = callables[128 + row];
      long locals = callables[256 + row];
      if (callables[row] != cursor) {
        return -1;
      }

      if (steps < 1) {
        return -1;
      }

      if (width / 8 < steps) {
        return -1;
      }

      if (codeLength - cursor < width) {
        return -1;
      }

      if (callables[192 + row] != first) {
        return -1;
      }

      if (locals < 0) {
        return -1;
      }

      if (MAX_LOCALS < locals) {
        return -1;
      }

      if (typeCount - first < locals) {
        return -1;
      }

      if (validLocals(types, first, locals, row) == false) {
        return -1;
      }

      set(relations, row, -1);
      if (effects[row] == MEMBER_REV) {
        long result = results[row];
        if (result != 0) {
          if (result != TYPE_SIGNED) {
            if (result != TYPE_BOOLEAN) {
              return -1;
            }
          }

          if (locals == 0) {
            return -1;
          }

          if (locals == MAX_LOCALS) {
            return -1;
          }

          if (types[8192 + first + locals - 1] != result) {
            return -1;
          }

          long relation = relationStart(
            code,
            cursor,
            cursor + width,
            steps,
            result,
            locals - 1
          );
          if (relation < 0) {
            return -1;
          }

          set(relations, row, relation);
          extra += 1;
        }
      } else {
        if (effects[row] != 0) {
          return -1;
        }
      }

      first += locals;
      cursor += width;
      row += 1;
    }

    if (first != typeCount) {
      return -1;
    }

    if (cursor != codeLength) {
      return -1;
    }

    if (MAX_LOCAL_TYPES - typeCount < extra) {
      return -1;
    }

    return typeCount + extra;
  }

  // Every destination is at or after its original row. Walk backwards to
  // leave unread type words intact, including those of ordinary neighbours.
  private void expand(
    long count,
    borrow mut words callables,
    borrow mut words types,
    borrow mut bytes code,
    borrow mut words relations,
    long end
  ) {
    long row = count;
    while (0 < row) limit MAX_CALLABLES {
      row -= 1;
      long locals = callables[256 + row];
      long first = callables[192 + row];
      long relation = relations[row];
      if (-1 < relation) {
        if (readUnsigned(code, relation, 2) == OPCODE_LOCAL_MOVE) {
          writeOpcode(OPCODE_RESULT_FILL_SOURCE, code, relation);
          writeOpcode(OPCODE_RETURN_RESULT_SLOT, code, relation + 24);
        }

        end -= 1;
        set(types, end, row);
        set(types, 4096 + end, locals);
        set(types, 8192 + end, types[8192 + first + locals - 1]);
        set(types, 8192 + first + locals - 1, TYPE_BOOLEAN);
        set(callables, 256 + row, locals + 1);
      }

      long local = locals;
      while (0 < local) limit MAX_LOCALS {
        local -= 1;
        end -= 1;
        set(types, end, row);
        set(types, 4096 + end, local);
        set(types, 8192 + end, types[8192 + first + local]);
      }

      set(callables, 192 + row, end);
    }
  }

  /// Checks all functions before changing any type, instruction, or descriptor.
  public ReversibleResultCompositionPlan materializeReversibleResultCompositionProducts(
    long callableCount,
    borrow mut words effects,
    borrow mut words functionResultTypes,
    borrow mut words composedCallables,
    borrow mut words composedTypes,
    long typeCount,
    borrow mut bytes composedCode,
    long codeLength
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(callableCount < bufferLength(effects) + 1);
    assert(bufferLength(functionResultTypes) == MAX_CALLABLES);
    assert(bufferLength(composedCallables) == 5 * MAX_CALLABLES);
    assert(bufferLength(composedTypes) == 3 * MAX_LOCAL_TYPES);
    assert(-1 < typeCount);
    assert(typeCount < MAX_LOCAL_TYPES + 1);
    assert(bufferLength(composedCode) == MAX_CODE_BYTES);
    assert(-1 < codeLength);
    assert(codeLength < MAX_CODE_BYTES + 1);

    region work = new region(/* bytes= */ 512, /* allocations= */ 1);
    words relations = allocate(work, MAX_CALLABLES);
    long end = measure(
      callableCount,
      effects,
      functionResultTypes,
      composedCallables,
      composedTypes,
      typeCount,
      composedCode,
      codeLength,
      relations
    );
    if (-1 < end) {
      expand(callableCount, composedCallables, composedTypes, composedCode, relations, end);
    }

    drop(relations);
    drop(work);
    if (end < 0) {
      return new ReversibleResultCompositionPlan(0, false);
    }

    return new ReversibleResultCompositionPlan(end, true);
  }
}
