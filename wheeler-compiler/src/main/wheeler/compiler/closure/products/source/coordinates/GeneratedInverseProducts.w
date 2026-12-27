//! Generates inverse instruction windows from source-ordered callable coordinates.

module wheeler.compiler.closure.generated_inverse_products;

import wheeler.compiler.closure.generated_inverse_relocations;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_member_modifiers;
import wheeler.core.encoding.binary;

classical class GeneratedInverseProducts {
  private const long CALLABLE_ROWS = 320;
  private const long INVERSE_ROWS = 192;
  private const long MAX_CALLABLES = 64;
  private const long MAX_CODE_BYTES = 262144;
  private const long MAX_INSTRUCTIONS = 32768;

  /// Reports generated bodies only. Ordinary callables keep their row IDs.
  public record GeneratedInversePlan(
    long callableCount,
    long instructionCount,
    long codeLength,
    boolean valid
  ) {}

  /// Returns the inverse opcode shared by generation and proof checking.
  public long inverseGeneratedOpcode(long opcode) {
    if (opcode == OPCODE_ADD_CONST) {
      return OPCODE_SUB_CONST;
    }

    if (opcode == OPCODE_SUB_CONST) {
      return OPCODE_ADD_CONST;
    }

    if (opcode == OPCODE_CALL) {
      return OPCODE_UNCALL;
    }

    if (opcode == OPCODE_UNCALL) {
      return OPCODE_CALL;
    }

    if (opcode == OPCODE_XOR_CONST) {
      return opcode;
    }

    if (opcode == OPCODE_EXPECT_EQ) {
      return opcode;
    }

    if (opcode == OPCODE_CHECKPOINT) {
      return opcode;
    }

    if (opcode == OPCODE_EXPECT_TRUE) {
      return opcode;
    }

    if (opcode == OPCODE_RESULT_FILL_CONSTANT) {
      return opcode;
    }

    if (opcode == OPCODE_RESULT_FILL_SOURCE) {
      return opcode;
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY) {
      return opcode;
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY_SOURCES) {
      return opcode;
    }

    return -1;
  }

  private GeneratedInversePlan invalid() {
    return new GeneratedInversePlan(0, 0, 0, false);
  }

  // Find the terminal before writing backwards. It stays last even when
  // instructions have different widths. Check every header on the way.
  private long terminal(borrow byteview code, long start, long end, long count) {
    long cursor = start;
    long index = 0;
    while (index < count) limit MAX_INSTRUCTIONS {
      if (end - cursor < 8) {
        return -1;
      }

      long opcode = readUnsigned(code, cursor, 2);
      long operands = readUnsigned(code, cursor + 2, 2);
      long length = readUnsigned(code, cursor + 4, 4);
      if (expectedOperandCount(opcode) != operands) {
        return -1;
      }

      if (length != 8 + operands * 8) {
        return -1;
      }

      if (end - cursor < length) {
        return -1;
      }

      index += 1;
      if (index == count) {
        if (cursor + length != end) {
          return -1;
        }

        if (opcode == OPCODE_RETURN) {
          return cursor;
        }

        if (opcode == OPCODE_RETURN_RESULT_SLOT) {
          return cursor;
        }

        return -1;
      }

      if (inverseGeneratedOpcode(opcode) < 0) {
        return -1;
      }

      cursor += length;
    }

    return -1;
  }

  private void reverseBody(
    borrow byteview source,
    long start,
    long last,
    borrow mut bytes output,
    long base
  ) {
    long cursor = start;
    long target = base + last - start;
    while (cursor < last) limit MAX_INSTRUCTIONS {
      long length = readUnsigned(source, cursor + 4, 4);
      long opcode = inverseGeneratedOpcode(readUnsigned(source, cursor, 2));
      target -= length;
      setByte(output, target, opcode % 256);
      setByte(output, target + 1, opcode / 256);

      long offset = 2;
      while (offset < length) limit 40 {
        setByte(output, target + offset, source[cursor + offset]);
        offset += 1;
      }

      cursor += length;
    }

    assert(target == base);
    long width = readUnsigned(source, last + 4, 4);
    long copied = 0;
    while (copied < width) limit 16 {
      setByte(output, base + last - start + copied, source[last + copied]);
      copied += 1;
    }
  }

  /// The executable writer owns both adjacent ranges in one private code
  /// buffer. Check the entire forward stream before filling the second half.
  public long appendGeneratedInverse(borrow mut bytes code, long start, long end, long count) {
    assert(-1 < start);
    assert(start < end);
    assert(end < bufferLength(code) + 1);
    assert(end - start < bufferLength(code) - end + 1);
    assert(0 < count);
    assert(count < MAX_INSTRUCTIONS + 1);
    long last = terminal(code, start, end, count);
    assert(-1 < last);
    reverseBody(code, start, last, code, end);
    return end + end - start;
  }

  // Validate the whole forward partition before publishing a single byte.
  // Only reversible bodies contribute to the packed inverse stream.
  private GeneratedInversePlan measure(
    long count,
    borrow mut words effects,
    borrow mut words callables,
    borrow byteview code,
    long length,
    borrow mut words terminals
  ) {
    long functions = 0;
    long instructions = 0;
    long bytesUsed = 0;
    long cursor = 0;
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      long extent = callables[64 + row];
      long steps = callables[128 + row];
      if (callables[row] != cursor) {
        return invalid();
      }

      if (extent < 8) {
        return invalid();
      }

      if (length - cursor < extent) {
        return invalid();
      }

      if (steps < 1) {
        return invalid();
      }

      if (extent / 8 < steps) {
        return invalid();
      }

      if (effects[row] == MEMBER_REV) {
        long last = terminal(code, cursor, cursor + extent, steps);
        if (last < 0) {
          return invalid();
        }

        set(terminals, row, last);
        functions += 1;
        instructions += steps;
        bytesUsed += extent;
      } else {
        if (effects[row] != 0) {
          return invalid();
        }

        set(terminals, row, -1);
      }

      cursor += extent;
      row += 1;
    }

    if (cursor != length) {
      return invalid();
    }

    return new GeneratedInversePlan(functions, instructions, bytesUsed, true);
  }

  /// Keeps the correspondence with local descriptors, including empty rows
  /// for ordinary functions between two generated bodies.
  public GeneratedInversePlan materializeGeneratedInverseCompositionProducts(
    long callableCount,
    borrow mut words effects,
    borrow mut words composedCallables,
    borrow byteview forwardCode,
    long forwardCodeLength,
    borrow mut words inverseRows,
    borrow mut bytes inverseCode
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(callableCount < bufferLength(effects) + 1);
    assert(bufferLength(composedCallables) == CALLABLE_ROWS);
    assert(-1 < forwardCodeLength);
    assert(forwardCodeLength < MAX_CODE_BYTES + 1);
    assert(forwardCodeLength < bufferLength(forwardCode) + 1);
    assert(bufferLength(inverseRows) == INVERSE_ROWS);
    assert(bufferLength(inverseCode) == MAX_CODE_BYTES);

    region work = new region(/* bytes= */ 512, /* allocations= */ 1);
    words terminals = allocate(work, MAX_CALLABLES);
    GeneratedInversePlan result = measure(
      callableCount,
      effects,
      composedCallables,
      forwardCode,
      forwardCodeLength,
      terminals
    );
    if (result.valid) {
      long cursor = 0;
      long row = 0;
      while (row < callableCount) limit MAX_CALLABLES {
        long bytesUsed = 0;
        long steps = 0;
        if (-1 < terminals[row]) {
          reverseBody(
            forwardCode,
            composedCallables[row],
            terminals[row],
            inverseCode,
            cursor
          );
          bytesUsed = composedCallables[64 + row];
          steps = composedCallables[128 + row];
        }

        set(inverseRows, row, cursor);
        set(inverseRows, 64 + row, bytesUsed);
        set(inverseRows, 128 + row, steps);
        cursor += bytesUsed;
        row += 1;
      }
    }

    drop(terminals);
    drop(work);
    return result;
  }

  /// Converts an all-reversible source coordinate table to composed rows.
  public GeneratedInversePlan materializeGeneratedInverseProducts(
    long callableCount,
    borrow mut words callableRows,
    borrow byteview forwardCode,
    long forwardCodeLength,
    borrow mut words inverseRows,
    borrow mut bytes inverseCode
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(callableRows) == CALLABLE_ROWS);

    region work = new region(/* bytes= */ 3072, /* allocations= */ 2);
    words effects = allocate(work, MAX_CALLABLES);
    words composed = allocate(work, CALLABLE_ROWS);
    long row = 0;
    while (row < callableCount) limit MAX_CALLABLES {
      set(effects, row, MEMBER_REV);
      set(composed, row, callableRows[128 + row]);
      set(composed, 64 + row, callableRows[192 + row]);
      set(composed, 128 + row, callableRows[64 + row]);
      row += 1;
    }

    GeneratedInversePlan result = materializeGeneratedInverseCompositionProducts(
      callableCount,
      effects,
      composed,
      forwardCode,
      forwardCodeLength,
      inverseRows,
      inverseCode
    );
    drop(composed);
    drop(effects);
    drop(work);
    return result;
  }
}
