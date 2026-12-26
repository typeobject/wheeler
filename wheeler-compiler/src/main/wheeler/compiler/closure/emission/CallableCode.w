//! Places each root window at its final instruction and byte positions.

module wheeler.compiler.closure.callable_code;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.structured_source_coordinates;
import wheeler.compiler.encoding;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.core.encoding.binary;

classical class CallableCode {
  private const long STATEMENTS = 4096;
  private const long CALLABLES = 64;
  private const long CODE_BYTES = 262144;
  private const long HEADER = ENCODING_INSTRUCTION_HEADER_BYTES;
  private const long OPERAND = ENCODING_WIDTH_U64;
  private const long CALL_ROW = STATEMENTS;
  private const long ORIGIN_ROW = STATEMENTS * 2;

  /// Counts code through the last complete callable. A negative cursor
  /// means a product failed before the caller published any bytes.
  public record CallableCodePlan(long instructions, long next) {}

  private record Window(long start, long length, long count) {}

  private CallableCodePlan invalid() {
    return new CallableCodePlan(0, -1);
  }

  // The first two columns hold the statement order and the call index.
  // Give each remaining root one origin. Positive references select a
  // direct window. Negative references select a completed loop body.
  private boolean indexRoots(
    long owners,
    long count,
    borrow mut words statements,
    long directCount,
    borrow mut words direct,
    long loopCount,
    borrow mut words loops,
    borrow mut words ends,
    borrow mut words work
  ) {
    long row = 0;
    while (row < directCount) limit STATEMENTS {
      long statement = direct[row];
      if (statement < 0) {
        return false;
      }

      if (count - 1 < statement) {
        return false;
      }

      if (statements[statement] != direct[STATEMENTS + row]) {
        return false;
      }

      if (work[ORIGIN_ROW + statement] != 0) {
        return false;
      }

      set(work, ORIGIN_ROW + statement, row + 1);
      row += 1;
    }

    // A root loop already includes its descendants. Its ordinal addresses
    // the schedule, even when a nested loop occupies an earlier table row.
    row = 0;
    while (row < loopCount) limit 256 {
      if (loops[2048 + row] == 1) {
        long owner = loops[row];
        if (owner < 0) {
          return false;
        }

        if (owners - 1 < owner) {
          return false;
        }

        long start = 0;
        if (0 < owner) {
          start = ends[owner - 1];
        }

        long ordinal = loops[512 + row];
        if (ordinal < 0) {
          return false;
        }

        if (ends[owner] - start - 1 < ordinal) {
          return false;
        }

        long parent = work[start + ordinal] - 1;
        if (statements[LOOP_STATEMENT_CHILD_COUNT_ROW + parent] != 1) {
          return false;
        }

        if (work[ORIGIN_ROW + parent] != 0) {
          return false;
        }

        set(work, ORIGIN_ROW + parent, -1 - row);
      }

      row += 1;
    }

    return true;
  }

  // The direct writer encodes both exits relative to the start of the
  // guard. Find the conditional operand by walking instruction boundaries.
  // A literal may contain the same bytes as a jump header.
  private long guardExit(borrow byteview code, Window window) {
    long cursor = window.start;
    long end = cursor + window.length;
    long exit = -1;
    long row = 0;
    while (row < window.count) limit 32768 {
      if (end - HEADER < cursor) {
        return -1;
      }

      long opcode = readUnsigned(code, cursor, ENCODING_WIDTH_U16);
      long arity = expectedOperandCount(opcode);
      if (readUnsigned(code, cursor + 2, ENCODING_WIDTH_U16) != arity) {
        return -1;
      }

      long bytes = HEADER + arity * OPERAND;
      if (end - cursor < bytes) {
        return -1;
      }

      if (readUnsigned(code, cursor + 4, ENCODING_WIDTH_U32) != bytes) {
        return -1;
      }

      cursor += bytes;
      row += 1;
      if (row == window.count - 1) {
        if (opcode != OPCODE_RETURN_VALUE) {
          return -1;
        }
      }

      if (opcode == OPCODE_JUMP_IF_ZERO) {
        if (row < 2) {
          return -1;
        }

        if (window.count - 3 < row) {
          return -1;
        }

        if (-1 < exit) {
          return -1;
        }

        exit = cursor - OPERAND;
        if (readSigned(code, exit) != window.count) {
          return -1;
        }
      }

      if (opcode == OPCODE_JUMP) {
        if (cursor != end) {
          return -1;
        }

        if (row != window.count) {
          return -1;
        }

        if (readSigned(code, cursor - OPERAND) != window.count) {
          return -1;
        }

        return exit;
      }
    }

    return -1;
  }

  private CallableCodePlan append(
    CallableCodePlan prefix,
    Window window,
    boolean guarded,
    borrow byteview code,
    borrow mut bytes output
  ) {
    if (window.start < 0) {
      return invalid();
    }

    if (window.length < HEADER) {
      return invalid();
    }

    if (CODE_BYTES - window.start < window.length) {
      return invalid();
    }

    if (CODE_BYTES - prefix.next < window.length) {
      return invalid();
    }

    if (window.count < 1) {
      return invalid();
    }

    if (window.length / HEADER < window.count) {
      return invalid();
    }

    long next = prefix.next + window.length;
    long target = prefix.instructions + window.count;
    long index = 0;
    while (index < window.length) limit CODE_BYTES {
      setByte(output, prefix.next + index, code[window.start + index]);
      index += 1;
    }

    // Only the private copy changes. Reusing the input for another
    // placement must never add the first placement's prefix twice.
    if (guarded) {
      long exit = guardExit(code, window);
      if (exit < 0) {
        return invalid();
      }

      if (32767 < target) {
        return invalid();
      }

      long offset = prefix.next + exit - window.start;
      assert(writeUnsignedLittleEndian(output, offset, target, OPERAND) == offset + OPERAND);
      assert(writeUnsignedLittleEndian(output, next - OPERAND, target, OPERAND) == next);
    }

    return new CallableCodePlan(target, next);
  }

  private Window codeWindow(long row, borrow mut words windows) {
    return new Window(windows[row], windows[512 + row], windows[256 + row]);
  }

  private CallableCodePlan body(
    long start,
    long end,
    long cursor,
    long root,
    borrow mut words work,
    borrow mut words statements,
    borrow mut words direct,
    borrow byteview directCode,
    borrow mut words calls,
    borrow byteview callCode,
    borrow mut words loops,
    borrow byteview loopCode,
    borrow mut bytes output
  ) {
    CallableCodePlan prefix = new CallableCodePlan(0, cursor);
    long prior = -1;
    long position = start;
    while (position < end) limit STATEMENTS {
      long statement = work[position] - 1;
      long source = statements[LOOP_STATEMENT_START_ROW + statement];
      if (prior < source) {
        prior = source;
      } else {
        return invalid();
      }

      long block = statements[STATEMENTS + statement];
      if (block < 0) {
        return invalid();
      }

      if (1023 < block) {
        return invalid();
      }

      long origin = work[ORIGIN_ROW + statement];
      if (block == root) {
        long call = work[CALL_ROW + statement] - 1;
        if (-1 < call) {
          if (origin != 0) {
            return invalid();
          }

          prefix = append(prefix, codeWindow(call, calls), false, callCode, output);
        } else {
          if (origin == 0) {
            return invalid();
          }

          if (origin < 0) {
            prefix = append(prefix, codeWindow(-1 - origin, loops), false, loopCode, output);
          } else {
            long row = origin - 1;
            Window run = new Window(
              direct[12288 + row],
              direct[16384 + row],
              direct[8192 + row]
            );
            long children = statements[LOOP_STATEMENT_CHILD_COUNT_ROW + statement];
            if (children != 0) {
              if (children != 1) {
                return invalid();
              }
            }

            prefix = append(prefix, run, children == 1, directCode, output);
          }
        }

        if (prefix.next < 0) {
          return invalid();
        }
      } else {
        // The enclosing loop already copied nested calls. No direct
        // product or root loop can claim an additional nested window.
        if (origin != 0) {
          return invalid();
        }
      }

      position += 1;
    }

    return prefix;
  }

  private CallableCodePlan finish(
    long owner,
    long entry,
    long start,
    CallableCodePlan prefix,
    borrow mut words results,
    borrow mut words returns,
    borrow mut bytes output
  ) {
    if (results[owner] != 0) {
      if (returns[owner] != 0) {
        return invalid();
      }

      if (returns[64 + owner] != -1) {
        return invalid();
      }

      if (returns[128 + owner] != -1) {
        return invalid();
      }

      return prefix;
    }

    if (returns[owner] != 1) {
      return invalid();
    }

    if (returns[64 + owner] != prefix.instructions) {
      return invalid();
    }

    if (returns[128 + owner] != prefix.next - start) {
      return invalid();
    }

    if (CODE_BYTES - HEADER < prefix.next) {
      return invalid();
    }

    long opcode = OPCODE_RETURN;
    if (owner == entry) {
      opcode = OPCODE_HALT;
    }

    long next = writeInstructionHeader(output, prefix.next, opcode, INSTRUCTION_FORM_NULLARY);
    return new CallableCodePlan(prefix.instructions + 1, next);
  }

  /// Use the private callable and type tables for the schedule. Each
  /// callable's code start replaces its end index after its last read.
  public CallableCodePlan stageCallableCode(
    long entry,
    long owners,
    long count,
    borrow mut words statements,
    long directCount,
    borrow mut words direct,
    borrow byteview directCode,
    long callCount,
    borrow mut words callStatements,
    borrow mut words calls,
    borrow byteview callCode,
    long loopCount,
    borrow mut words loopRows,
    borrow mut words loops,
    borrow byteview loopCode,
    borrow mut words results,
    borrow mut words returns,
    borrow mut words functions,
    borrow mut words work,
    borrow mut bytes output
  ) {
    if (
      scheduleSourceStatements(
        owners,
        count,
        statements,
        callCount,
        callStatements,
        functions,
        work
      ) == false
    ) {
      return invalid();
    }

    if (
      indexRoots(
        owners,
        count,
        statements,
        directCount,
        direct,
        loopCount,
        loopRows,
        functions,
        work
      ) == false
    ) {
      return invalid();
    }

    long position = 0;
    long cursor = 0;
    long instructions = 0;
    long owner = 0;
    while (owner < owners) limit CALLABLES {
      long end = functions[owner];
      long root = loopBodyRootBlockForOwner(owner, count, statements);
      CallableCodePlan run = body(
        position,
        end,
        cursor,
        root,
        work,
        statements,
        direct,
        directCode,
        calls,
        callCode,
        loops,
        loopCode,
        output
      );
      if (run.next < 0) {
        return invalid();
      }

      run = finish(owner, entry, cursor, run, results, returns, output);
      if (run.next < 0) {
        return invalid();
      }

      set(functions, owner, cursor);
      set(functions, 64 + owner, run.next - cursor);
      set(functions, 128 + owner, run.instructions);
      instructions += run.instructions;
      cursor = run.next;
      position = end;
      owner += 1;
    }

    return new CallableCodePlan(instructions, cursor);
  }
}
