//! Places value copies, literal definitions and argument windows in one frame.

module wheeler.compiler.closure.packed_frame;

import wheeler.compiler.closure.body_frame;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.core.encoding.binary;

classical class PackedFrame {
  private const long LOCALS = INTERPRETER_LOCAL_WIDTH;
  private const long INSTRUCTIONS = 4096;
  private const long WRITES = 0;
  private const long DEFINITION = WRITES + LOCALS;
  private const long LAST = DEFINITION + LOCALS;
  private const long ORIGIN = LAST + LOCALS;
  private const long HOME = ORIGIN + LOCALS;
  private const long PIN = HOME + LOCALS;
  private const long LITERAL = PIN + LOCALS;
  private const long BITS = LITERAL + LOCALS;
  private const long SLOT = BITS + LOCALS;
  private const long START = SLOT + LOCALS + 1;
  private const long OP = START + INSTRUCTIONS;
  private const long MASK = OP + INSTRUCTIONS;
  private const long DEST = MASK + INSTRUCTIONS;
  private const long WINDOW = DEST + INSTRUCTIONS;
  private const long BRANCH = WINDOW + INSTRUCTIONS;
  private const long JOIN = BRANCH + INSTRUCTIONS;
  private const long BLOCK = JOIN + INSTRUCTIONS;
  private const long SKIP = BLOCK + INSTRUCTIONS;
  private const long NEW_PC = SKIP + INSTRUCTIONS;

  /// Reuse the plan across this module's ordinary functions.
  public const long PACKED_FRAME_ROWS = NEW_PC + INSTRUCTIONS;
  /// Even a five-operand instruction fits the source module's code window.
  public const long PACKED_SOURCE_BYTES = 48 * INSTRUCTIONS;

  private void reset(borrow mut words plan, long count, long locals, long parameters) {
    long local = 0;
    while (local < locals) limit LOCALS {
      long writes = 0;
      if (local < parameters) {
        writes = 1;
      }

      set(plan, WRITES + local, writes);
      set(plan, PIN + local, 0);
      set(plan, ORIGIN + local, local);
      set(plan, HOME + local, local);
      local += 1;
    }

    long pc = 0;
    while (pc < count) limit INSTRUCTIONS {
      set(plan, JOIN + pc, 0);
      set(plan, SKIP + pc, 0);
      pc += 1;
    }
  }

  // These bytes come straight from the typed writer. Its locals fit in
  // one byte and its function-relative instruction ordinals fit in two.
  private long pair(borrow byteview raw, long offset) {
    return raw[offset] + 256 * raw[offset + 1];
  }

  // Each set bit marks a local operand in an ordinary body. Bit zero
  // names the first operand. Calls and constructors need a separate pass
  // over consecutive argument slots so the cells stay adjacent.
  private long frameLocalMask(long code) {
    if (code == OPCODE_CALL_VALUE) {
      return 8;
    }

    if (code == OPCODE_CALL_RESULT_SLOT) {
      return 8;
    }

    if (code == OPCODE_UNCALL_RESULT_SLOT) {
      return 8;
    }

    if (code == OPCODE_RETURN_VALUE) {
      return 1;
    }

    if (code == OPCODE_EXPECT_TRUE) {
      return 1;
    }

    if (code == OPCODE_JUMP_IF_ZERO) {
      return 1;
    }

    if (code == OPCODE_JUMP) {
      return 0;
    }

    if (code < OPCODE_LOCAL_CONST) {
      // Global state, zero-argument calls and terminals name no locals.
      // Result fills belong to the separate reversible writer.
      assert(expectedOperandCount(code) != -1);
      return 0;
    }

    if (code == OPCODE_LOCAL_STORE_GLOBAL) {
      return 2;
    }

    if (code == OPCODE_LOCAL_LOAD_GLOBAL) {
      return 1;
    }

    if (code == OPCODE_LOCAL_CONST) {
      return 1;
    }

    if (code == OPCODE_RECORD_GET) {
      return 3;
    }

    if (code == OPCODE_VARIANT_GET) {
      return 3;
    }

    if (code == OPCODE_VARIANT_TAG_EQ) {
      return 3;
    }

    if (code == OPCODE_SLICE_NEW) {
      return 29;
    }

    if (code == OPCODE_REGION_NEW) {
      return 1;
    }

    if (0 < frameWindowOffset(code)) {
      return 1;
    }

    // Arithmetic, indexed reads, storage updates, loans and releases
    // take only local operands. Reject an unrecognized form here too.
    long width = expectedOperandCount(code);
    if (width == 1) {
      return 1;
    }

    if (width == 2) {
      return 3;
    }

    assert(width == 3);
    return 7;
  }

  // Byte offset of a consecutive local range. Its count follows the base.
  private long frameWindowOffset(long code) {
    if (code == OPCODE_CALL_VALUE) {
      return 16;
    }

    if (code == OPCODE_CALL_VOID) {
      return 16;
    }

    if (code == OPCODE_CALL_RESULT_SLOT) {
      return 16;
    }

    if (code == OPCODE_UNCALL_RESULT_SLOT) {
      return 16;
    }

    if (code == OPCODE_RECORD_NEW) {
      return 24;
    }

    if (code == OPCODE_ARRAY_NEW) {
      return 24;
    }

    if (code == OPCODE_VARIANT_NEW) {
      return 32;
    }

    return 0;
  }

  // Byte offset of the value defined by the instruction. The loop
  // counter is a read and a write. Result pairs have a separate lifetime.
  private long frameDestinationOffset(long code) {
    if (code == OPCODE_CALL_VALUE) {
      return 32;
    }

    if (code < OPCODE_LOCAL_CONST) {
      return 0;
    }

    if (code == OPCODE_LOCAL_STORE_GLOBAL) {
      return 0;
    }

    if (code == OPCODE_JUMP) {
      return 0;
    }

    if (code == OPCODE_JUMP_IF_ZERO) {
      return 0;
    }

    if (code == OPCODE_WORDS_SET) {
      return 0;
    }

    if (code == OPCODE_BYTES_SET) {
      return 0;
    }

    if (code == OPCODE_MAP_PUT) {
      return 0;
    }

    if (code == OPCODE_BUFFER_DROP) {
      return 0;
    }

    if (code == OPCODE_REGION_DROP) {
      return 0;
    }

    if (code == OPCODE_OUTPUT_LENGTH) {
      return 0;
    }

    return 8;
  }

  private void indexOperands(
    borrow mut words plan,
    borrow byteview raw,
    long pc,
    long start,
    long count
  ) {
    long op = pair(raw, start);
    set(plan, START + pc, start);
    set(plan, OP + pc, op);
    long mask = frameLocalMask(op);
    set(plan, MASK + pc, mask);
    long offset = start + 8;
    while (0 < mask) limit 5 {
      if (mask % 2 == 1) {
        set(plan, LAST + raw[offset], pc);
      }

      mask = mask / 2;
      offset += 8;
    }

    long result = -1;
    long write = frameDestinationOffset(op);
    if (0 < write) {
      result = raw[start + write];
      set(plan, WRITES + result, plan[WRITES + result] + 1);
      set(plan, DEFINITION + result, pc);
    }

    set(plan, DEST + pc, result);
    long target = 0;
    if (op == OPCODE_JUMP) {
      target = 8;
    }

    if (op == OPCODE_JUMP_IF_ZERO) {
      target = 16;
    }

    set(plan, BRANCH + pc, target);
    if (0 < target) {
      long next = pair(raw, start + target);
      assert(next < count);
      set(plan, JOIN + next, 1);
    }
  }

  private void indexWindow(borrow mut words plan, borrow byteview raw, long pc, long start) {
    long op = plan[OP + pc];
    long window = frameWindowOffset(op);
    set(plan, WINDOW + pc, window);
    if (0 < window) {
      long first = pair(raw, start + window);
      long count = pair(raw, start + window + 8);
      assert(first + count < LOCALS + 1);
      long index = 0;
      while (index < count) limit LOCALS {
        set(plan, PIN + first + index, 1);
        index += 1;
      }
    }

    if (op == OPCODE_LOCAL_LOOP_CHECK) {
      set(plan, PIN + raw[start + 8], 1);
    }

    if (op == OPCODE_CALL_RESULT_SLOT) {
      long base = raw[start + 32];
      set(plan, PIN + base, 1);
      set(plan, PIN + base + 1, 1);
    }
  }

  private boolean terminal(long op) {
    if (op == OPCODE_JUMP) {
      return true;
    }

    if (op == OPCODE_HALT) {
      return true;
    }

    if (op == OPCODE_RETURN_VALUE) {
      return true;
    }

    return op == OPCODE_RETURN;
  }

  // A read of a mutable value can only share its source until a write,
  // branch or join. Keep the final read in the block before the write.
  private void partition(borrow mut words plan, borrow byteview raw, long count) {
    long block = 0;
    long pc = 0;
    while (pc < count) limit INSTRUCTIONS {
      block += plan[JOIN + pc];
      set(plan, BLOCK + pc, block);
      long result = plan[DEST + pc];
      if (0 < plan[BRANCH + pc]) {
        block += 1;
      } else {
        if (-1 < result) {
          if (1 < plan[WRITES + result]) {
            block += 1;
          }
        }
      }

      if (plan[OP + pc] == OPCODE_JUMP) {
        if (pair(raw, plan[START + pc] + 8) == pc + 1) {
          set(plan, SKIP + pc, 1);
        } else {
          if (0 < pc) {
            if (plan[JOIN + pc] == 0) {
              if (terminal(plan[OP + pc - 1])) {
                set(plan, SKIP + pc, 1);
              }
            }
          }
        }
      }

      pc += 1;
    }
  }

  private long literal(
    borrow mut words plan,
    borrow mut words frame,
    long result,
    long value,
    long count
  ) {
    long index = 0;
    while (index < count) limit LOCALS {
      if (plan[BITS + index] == value) {
        long existing = plan[LITERAL + index];
        if (frame[LOCAL_TYPE + result] == frame[LOCAL_TYPE + existing]) {
          set(plan, ORIGIN + result, existing);
          return count;
        }
      }

      index += 1;
    }

    set(plan, BITS + count, value);
    set(plan, LITERAL + count, result);
    return count + 1;
  }

  private boolean shareMove(
    borrow mut words plan,
    long pc,
    long parameters,
    long result,
    long input
  ) {
    long source = plan[ORIGIN + input];
    if (0 < plan[PIN + source]) {
      return false;
    }

    if (plan[WRITES + result] == 1) {
      if (plan[WRITES + source] != 1) {
        if (plan[BLOCK + pc] != plan[BLOCK + plan[LAST + result]]) {
          return false;
        }
      }

      set(plan, ORIGIN + result, source);
      return true;
    }

    // Fold the final assignment into its adjacent producer. A jump to the
    // move, a shared read or a literal moved to entry needs its own store.
    if (pc == 0) {
      return false;
    }

    if (0 < plan[JOIN + pc] + plan[SKIP + pc - 1]) {
      return false;
    }

    if (source != input) {
      return false;
    }

    if (source < parameters) {
      return false;
    }

    if (plan[WRITES + source] != 1) {
      return false;
    }

    if (plan[DEFINITION + source] != pc - 1) {
      return false;
    }

    if (plan[LAST + source] != pc) {
      return false;
    }

    set(plan, ORIGIN + source, result);
    return true;
  }

  private long shareValues(
    borrow mut words plan,
    borrow mut words frame,
    borrow byteview raw,
    long parameters
  ) {
    long count = 0;
    long pc = 0;
    while (pc < frame[BODY_PC]) limit INSTRUCTIONS {
      long row = pc;
      pc += 1;
      long result = plan[DEST + row];
      if (result < 0) {
        continue;
      }

      if (0 < plan[PIN + result]) {
        continue;
      }

      long second = plan[START + row] + 16;
      if (plan[OP + row] == OPCODE_LOCAL_CONST) {
        if (plan[WRITES + result] == 1) {
          count = literal(plan, frame, result, readSigned(raw, second), count);
          set(plan, SKIP + row, 1);
        }
      }

      if (plan[OP + row] == OPCODE_LOCAL_MOVE) {
        if (shareMove(plan, row, parameters, result, raw[second])) {
          set(plan, SKIP + row, 1);
        }
      }
    }

    return count;
  }

  private long copied(borrow mut words plan, borrow byteview raw, long cell) {
    long pc = plan[DEFINITION + cell];
    if (plan[OP + pc] != OPCODE_LOCAL_MOVE) {
      return -1;
    }

    return plan[ORIGIN + raw[plan[START + pc] + 16]];
  }

  private boolean direct(
    borrow mut words plan,
    borrow byteview raw,
    long first,
    long count,
    long parameters
  ) {
    long source = copied(plan, raw, first);
    if (source < 0) {
      return false;
    }

    if (count == 1) {
      return true;
    }

    if (parameters < source + count) {
      return false;
    }

    long index = 1;
    while (index < count) limit LOCALS {
      if (copied(plan, raw, first + index) != source + index) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  // Each window is private to one instruction. Only a plain value may
  // acquire a permanent home there. Transfers and loans must still run.
  private void placeWindow(
    borrow mut words plan,
    borrow byteview raw,
    long offset,
    long parameters
  ) {
    long first = pair(raw, offset);
    long count = pair(raw, offset + 8);
    if (0 < count) {
      boolean ready = direct(plan, raw, first, count, parameters);
      long cell = first;
      while (cell < first + count) limit LOCALS {
        long source = copied(plan, raw, cell);
        if (ready) {
          set(plan, ORIGIN + cell, source);
          set(plan, SKIP + plan[DEFINITION + cell], 1);
        } else {
          if (parameters < source + 1) {
            if (plan[PIN + source] == 0) {
              if (plan[HOME + source] == source) {
                set(plan, HOME + source, cell);
                set(plan, SKIP + plan[DEFINITION + cell], 1);
              }
            }
          }
        }

        cell += 1;
      }
    }
  }

  private void number(borrow mut words plan, borrow mut words frame, long literals) {
    long next = 0;
    long local = 0;
    while (local < frame[LOCAL_END]) limit LOCALS {
      set(plan, SLOT + local, next);
      if (plan[ORIGIN + local] == local) {
        if (plan[HOME + local] == local) {
          set(frame, LOCAL_TYPE + next, frame[LOCAL_TYPE + local]);
          next += 1;
        }
      }

      local += 1;
    }

    set(plan, SLOT + local, next);
    set(frame, LOCAL_END, next);
    next = literals;
    long pc = 0;
    while (pc < frame[BODY_PC]) limit INSTRUCTIONS {
      set(plan, NEW_PC + pc, next);
      next += 1 - plan[SKIP + pc];
      pc += 1;
    }
  }

  private long physical(borrow mut words plan, long local) {
    return plan[SLOT + plan[HOME + plan[ORIGIN + local]]];
  }

  private long emit(
    borrow mut words plan,
    borrow byteview raw,
    borrow mut bytes code,
    long pc,
    long start
  ) {
    long source = plan[START + pc];
    long length = raw[source + 4];
    long offset = 0;
    while (offset < length) limit 48 {
      setByte(code, start + offset, raw[source + offset]);
      offset += 1;
    }

    long mask = plan[MASK + pc];
    offset = 8;
    while (0 < mask) limit 5 {
      if (mask % 2 == 1) {
        setByte(code, start + offset, physical(plan, raw[source + offset]));
      }

      offset += 8;
      mask = mask / 2;
    }

    long window = plan[WINDOW + pc];
    if (0 < window) {
      long first = pair(raw, source + window);
      long base = plan[SLOT + first];
      if (0 < pair(raw, source + window + 8)) {
        base = physical(plan, first);
      }

      setByte(code, start + window, base % 256);
      setByte(code, start + window + 1, base / 256);
    }

    long branch = plan[BRANCH + pc];
    if (0 < branch) {
      long target = plan[NEW_PC + pair(raw, source + branch)];
      setByte(code, start + branch, target % 256);
      setByte(code, start + branch + 1, target / 256);
    }

    return start + length;
  }

  /// Place definitions before every branch into the body. An edge to a
  /// removed copy lands on the next operation, past the literal prefix.
  public void packBodyFrame(
    borrow mut words plan,
    borrow mut words frame,
    borrow byteview raw,
    borrow mut bytes code,
    long start,
    long parameters
  ) {
    long count = frame[BODY_PC];
    assert(count < INSTRUCTIONS + 1);
    reset(plan, count, frame[LOCAL_END], parameters);
    long pc = 0;
    long cursor = 0;
    while (pc < count) limit INSTRUCTIONS {
      indexOperands(plan, raw, pc, cursor, count);
      indexWindow(plan, raw, pc, cursor);
      cursor += raw[cursor + 4];
      pc += 1;
    }

    assert(cursor == frame[CODE_END]);
    partition(plan, raw, count);
    long literals = shareValues(plan, frame, raw, parameters);
    pc = 0;
    while (pc < count) limit INSTRUCTIONS {
      if (0 < plan[WINDOW + pc]) {
        placeWindow(plan, raw, plan[START + pc] + plan[WINDOW + pc], parameters);
      }

      pc += 1;
    }

    number(plan, frame, literals);
    cursor = start;
    long index = 0;
    while (index < literals) limit LOCALS {
      long row = plan[DEFINITION + plan[LITERAL + index]];
      cursor = emit(plan, raw, code, row, cursor);
      index += 1;
    }

    pc = 0;
    while (pc < count) limit INSTRUCTIONS {
      if (plan[SKIP + pc] == 0) {
        cursor = emit(plan, raw, code, pc, cursor);
        index += 1;
      }

      pc += 1;
    }

    set(frame, BODY_PC, index);
    set(frame, CODE_END, cursor);
  }
}
