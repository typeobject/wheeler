//! Emits canonical root and nested loop windows from resolved source products.

module wheeler.compiler.closure.loop_instruction_products;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_buffer_operands;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.closure.loop_nested_loop_products;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.resolved_statements;

classical class LoopInstructionProducts {
  private const long LOOP_BODY_STATEMENT_COUNT_ROW = 1792;
  private const long LOOP_DEPTH_ROW = 2048;
  private const long LOOP_FIRST_BODY_STATEMENT_ROW = 1536;
  private const long LOOP_FRAME_LOCAL_COUNT = 5;
  private const long LOOP_ORDINAL_ROW = 512;
  private const long MAX_CODE_BYTES = 262144;
  private const long OPERAND_LOCAL = 1;
  // Body columns, source offsets, loop starts, call starts and owner biases.
  private const long STAGING_BYTES = (BODY_ROWS + 256 * 3 + 64) * 8;
  private const long STATEMENT_BLOCK_ROW = 4096;

  /// Reports one complete canonical loop code extent.
  public record LoopInstructionProductPlan(long instructionCount, long length, boolean valid) {}

  private boolean localOpcode(long opcode) {
    if (STATEMENT_LOCAL_LONG_COPY_BASE - 1 < opcode) {
      if (opcode < STATEMENT_LOCAL_LONG_COPY_BASE + 256) {
        return true;
      }
    }

    if (STATEMENT_LOCAL_UPDATE_ADD_LITERAL_BASE - 1 < opcode) {
      if (opcode < STATEMENT_LOCAL_ASSIGN_BOOLEAN_LOCAL_BASE + 256) {
        return true;
      }
    }

    if (BODY_ASSERT_EQ_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_BOOLEAN_LITERAL) {
        return true;
      }
    }

    if (BODY_ASSIGN_BOOLEAN_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_ASSIGN_BOOLEAN_LOCAL_BASE + 256) {
        return true;
      }
    }

    if (BODY_BOOLEAN_EQ_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_ASSERT_LOCAL_LT_BASE + 256) {
        return true;
      }
    }

    if (BODY_LONG_MUL_LITERAL_BASE - 1 < opcode) {
      return opcode < BODY_LONG_ADD_LOCAL_BASE + 256;
    }

    return false;
  }

  private long shifted(long local, long boundary) {
    if (local < boundary) {
      return local;
    }

    return local + LOOP_FRAME_LOCAL_COUNT;
  }

  private boolean rebaseBody(long body, long boundary, borrow mut words rows) {
    long base = rows[BODY_LOCAL_BASE_ROW + body];
    set(rows, BODY_LOCAL_BASE_ROW + body, base + LOOP_FRAME_LOCAL_COUNT);
    long opcode = rows[BODY_OPCODE_ROW + body];
    if (localOpcode(opcode)) {
      long local = shifted(opcode % 256, boundary);
      if (255 < local) {
        return false;
      }

      set(rows, BODY_OPCODE_ROW + body, opcode / 256 * 256 + local);
    }

    long operand = rows[BODY_OPERAND_ROW + body];
    boolean text = opcode == BODY_UTF8_SCALAR;
    if (opcode == BODY_UTF8_WIDTH) {
      text = true;
    }

    if (text) {
      long owner = shifted(operand / 256, boundary);
      long index = shifted(operand % 256, boundary);
      if (255 < index) {
        return false;
      }

      operand = owner * 256 + index;
    } else {
      if (rows[BODY_OPERAND_KIND_ROW + body] == OPERAND_LOCAL) {
        operand = shifted(operand, boundary);
      } else {
        // The tuple decoder leaves scalar literals alone.
        operand = rebaseLoopBufferOperand(opcode, operand, boundary, LOOP_FRAME_LOCAL_COUNT);
      }
    }

    set(rows, BODY_OPERAND_ROW + body, operand);
    return true;
  }

  private long sourceStatement(
    long loop,
    LoopInputs inputs,
    borrow mut words loops,
    borrow mut words statements
  ) {
    long selected = -1;
    long candidate = 0;
    while (candidate < inputs.statements) limit 4096 {
      if (statements[candidate] == loops[loop]) {
        if (
          statements[LOOP_STATEMENT_ORDINAL_ROW + candidate] == loops[LOOP_ORDINAL_ROW + loop]
        ) {
          if (-1 < selected) {
            return -1;
          }

          selected = candidate;
        }
      }

      candidate += 1;
    }

    return selected;
  }

  private boolean validLoop(
    long loop,
    LoopInputs inputs,
    borrow mut words loops,
    borrow mut words statements,
    borrow mut words bases,
    borrow mut words starts
  ) {
    long owner = loops[loop];
    if (owner < 0) {
      return false;
    }

    if (63 < owner) {
      return false;
    }

    long depth = loops[LOOP_DEPTH_ROW + loop];
    if (depth < 1) {
      return false;
    }

    if (4 < depth) {
      return false;
    }

    if (bases[loop] < 0) {
      return false;
    }

    if (256 - LOOP_FRAME_LOCAL_COUNT < bases[loop]) {
      return false;
    }

    if (starts[loop] < 0) {
      return false;
    }

    long count = loops[LOOP_BODY_STATEMENT_COUNT_ROW + loop];
    if (count == 0) {
      return true;
    }

    if (count < 0) {
      return false;
    }

    if (64 < count) {
      return false;
    }

    long first = loops[LOOP_FIRST_BODY_STATEMENT_ROW + loop];
    if (first < 0) {
      return false;
    }

    if (inputs.statements - count < first) {
      return false;
    }

    long block = statements[STATEMENT_BLOCK_ROW + first];
    if (block < 0) {
      return false;
    }

    return block < inputs.blocks;
  }

  private boolean rebaseFollowingBodies(
    LoopInputs inputs,
    long start,
    long owner,
    long boundary,
    borrow mut words statements,
    borrow mut words bodies
  ) {
    long body = 0;
    while (body < inputs.bodies) limit 4096 {
      long statement = bodies[body];
      if (statement < 0) {
        return false;
      }

      if (inputs.statements - 1 < statement) {
        return false;
      }

      if (statements[statement] == owner) {
        if (start < statements[LOOP_STATEMENT_START_ROW + statement]) {
          if (rebaseBody(body, boundary, bodies) == false) {
            return false;
          }
        }
      }

      body += 1;
    }

    return true;
  }

  // A loop row need not follow source order. Keep its source offset in a
  // separate column so both walks agree without searching statements again.
  private long prepareLoops(
    LoopInputs inputs,
    borrow mut words loops,
    borrow mut words statements,
    borrow mut words bases,
    borrow mut words starts,
    borrow mut words bodies,
    borrow mut words sourceStarts
  ) {
    long roots = 0;
    long loop = 0;
    while (loop < inputs.loops) limit 256 {
      if (validLoop(loop, inputs, loops, statements, bases, starts) == false) {
        return -1;
      }

      long statement = sourceStatement(loop, inputs, loops, statements);
      if (statement < 0) {
        return -1;
      }

      long start = statements[LOOP_STATEMENT_START_ROW + statement];
      set(sourceStarts, loop, start);
      if (loops[LOOP_DEPTH_ROW + loop] == 1) {
        roots += 1;
      }

      if (inputs.physical == false) {
        if (0 < loops[LOOP_BODY_STATEMENT_COUNT_ROW + loop]) {
          if (
            rebaseFollowingBodies(
              inputs,
              start,
              loops[loop],
              bases[loop],
              statements,
              bodies
            ) == false
          ) {
            return -1;
          }
        }
      }

      loop += 1;
    }

    if (roots == 0) {
      if (0 < inputs.loops) {
        return -1;
      }
    }

    return roots;
  }

  private long nextRoot(
    long previous,
    long count,
    borrow mut words loops,
    borrow mut words sourceStarts
  ) {
    long selected = -1;
    long start = 2147483647;
    long loop = 0;
    while (loop < count) limit 256 {
      if (loops[LOOP_DEPTH_ROW + loop] == 1) {
        long candidate = sourceStarts[loop];
        if (previous < candidate) {
          if (candidate < start) {
            start = candidate;
            selected = loop;
          } else {
            if (candidate == start) {
              selected = -1;
            }
          }
        }
      }

      loop += 1;
    }

    return selected;
  }

  private LoopInstructionProductPlan walkRoots(
    boolean publish,
    long roots,
    LoopInputs inputs,
    borrow mut words sourceStarts,
    borrow mut words loops,
    borrow mut words conditions,
    borrow mut words statements,
    borrow mut words blocks,
    borrow mut words bodies,
    borrow mut words callStatements,
    borrow mut words callWindows,
    borrow mut words callStarts,
    borrow byteview callCode,
    borrow mut words guards,
    borrow mut words bases,
    borrow mut words starts,
    borrow mut words biases,
    borrow mut words windows,
    borrow mut bytes output
  ) {
    long previous = -1;
    long cursor = 0;
    long instructions = 0;
    long index = 0;
    while (index < roots) limit 256 {
      long loop = nextRoot(previous, inputs.loops, loops, sourceStarts);
      if (loop < 0) {
        return new LoopInstructionProductPlan(0, 0, false);
      }

      previous = sourceStarts[loop];
      long owner = loops[loop];
      long position = starts[loop];
      if (publish == false) {
        position += biases[owner];
        set(starts, loop, position);
      }

      LoopSite site = new LoopSite(position, cursor, publish);
      LoopNestedBlockPlan plan = writeNestedLoopInstructionProduct(
        loop,
        1,
        inputs,
        site,
        loops,
        conditions,
        statements,
        blocks,
        bodies,
        callStatements,
        callWindows,
        callStarts,
        callCode,
        guards,
        bases,
        windows,
        output
      );
      if (plan.valid == false) {
        return new LoopInstructionProductPlan(0, 0, false);
      }

      if (publish == false) {
        set(biases, owner, biases[owner] + plan.instructionCount);
      }

      cursor += plan.length;
      instructions += plan.instructionCount;
      index += 1;
    }

    return new LoopInstructionProductPlan(instructions, cursor, true);
  }

  private void copyColumns(
    long columns,
    long stride,
    long count,
    borrow mut words source,
    borrow mut words target
  ) {
    long column = 0;
    while (column < columns) limit 5 {
      long row = 0;
      while (row < count) limit 4096 {
        long cell = column * stride + row;
        set(target, cell, source[cell]);
        row += 1;
      }

      column += 1;
    }
  }

  private LoopInstructionProductPlan compileRoots(
    LoopInputs inputs,
    borrow mut words sourceStarts,
    borrow mut words loops,
    borrow mut words conditions,
    borrow mut words statements,
    borrow mut words blocks,
    borrow mut words bodies,
    borrow mut words callStatements,
    borrow mut words callWindows,
    borrow mut words callStarts,
    borrow byteview callCode,
    borrow mut words guards,
    borrow mut words bases,
    borrow mut words starts,
    borrow mut words biases,
    borrow mut words windows,
    borrow mut bytes output
  ) {
    long roots = prepareLoops(inputs, loops, statements, bases, starts, bodies, sourceStarts);
    if (roots < 0) {
      return new LoopInstructionProductPlan(0, 0, false);
    }

    LoopInstructionProductPlan measured = walkRoots(
      false,
      roots,
      inputs,
      sourceStarts,
      loops,
      conditions,
      statements,
      blocks,
      bodies,
      callStatements,
      callWindows,
      callStarts,
      callCode,
      guards,
      bases,
      starts,
      biases,
      windows,
      output
    );
    if (measured.valid == false) {
      return measured;
    }

    LoopInstructionProductPlan emitted = walkRoots(
      true,
      roots,
      inputs,
      sourceStarts,
      loops,
      conditions,
      statements,
      blocks,
      bodies,
      callStatements,
      callWindows,
      callStarts,
      callCode,
      guards,
      bases,
      starts,
      biases,
      windows,
      output
    );
    assert(emitted.valid);
    assert(emitted.length == measured.length);
    assert(emitted.instructionCount == measured.instructionCount);
    return emitted;
  }

  private void requireInputs(
    LoopInputs inputs,
    borrow mut words conditions,
    borrow mut words loops,
    borrow mut words statements,
    borrow mut words blocks,
    borrow mut words bodies,
    borrow mut words callStatements,
    borrow mut words callWindows,
    borrow mut words callStarts,
    borrow byteview callCode,
    borrow mut words guards,
    borrow mut words bases,
    borrow mut words starts,
    borrow mut words windows,
    borrow mut bytes output
  ) {
    assert(-1 < inputs.loops);
    assert(inputs.loops < 257);
    assert(bufferLength(conditions) == 1536);
    assert(bufferLength(loops) == 2304);
    assert(-1 < inputs.statements);
    assert(inputs.statements < 4097);
    assert(bufferLength(statements) == LOOP_STATEMENT_ROWS);
    assert(-1 < inputs.blocks);
    assert(inputs.blocks < 1025);
    assert(bufferLength(blocks) == 6144);
    assert(-1 < inputs.bodies);
    assert(inputs.bodies < 4097);
    assert(bufferLength(bodies) == BODY_ROWS);
    assert(-1 < inputs.calls);
    assert(inputs.calls < 257);
    assert(bufferLength(callStatements) == 256);
    assert(bufferLength(callWindows) == 768);
    assert(bufferLength(callStarts) == 256);
    assert(bufferLength(callCode) == MAX_CODE_BYTES);
    assert(-1 < inputs.nested);
    assert(inputs.nested < 4097);
    assert(bufferLength(guards) == NESTED_ROWS);
    assert(bufferLength(bases) == 256);
    assert(bufferLength(starts) == 256);
    assert(bufferLength(windows) == 768);
    assert(bufferLength(output) == MAX_CODE_BYTES);
  }

  /// Measures the entire forest before emitting the first root. Conditions
  /// are read-only. Only logical body coordinates and instruction starts move.
  public LoopInstructionProductPlan writeLoopInstructionProducts(
    boolean bodyCoordinatesPhysical,
    long loopCount,
    borrow mut words conditionRows,
    borrow mut words loopRows,
    long statementCount,
    borrow mut words statementRows,
    long blockCount,
    borrow mut words blockRows,
    long bodyCount,
    borrow mut words bodyRows,
    long callCount,
    borrow mut words callStatements,
    borrow mut words callWindowRows,
    borrow mut words callInstructionStarts,
    borrow byteview callCode,
    long nestedCount,
    borrow mut words nestedRows,
    borrow mut words loopLocalBases,
    borrow mut words loopInstructionStarts,
    borrow mut words loopWindowRows,
    borrow mut bytes output
  ) {
    LoopInputs inputs = new LoopInputs(
      statementCount,
      blockCount,
      bodyCount,
      callCount,
      loopCount,
      nestedCount,
      bodyCoordinatesPhysical
    );
    requireInputs(
      inputs,
      conditionRows,
      loopRows,
      statementRows,
      blockRows,
      bodyRows,
      callStatements,
      callWindowRows,
      callInstructionStarts,
      callCode,
      nestedRows,
      loopLocalBases,
      loopInstructionStarts,
      loopWindowRows,
      output
    );

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 5);
    words bodies = allocate(staging, BODY_ROWS);
    words sourceStarts = allocate(staging, 256);
    words starts = allocate(staging, 256);
    words calls = allocate(staging, 256);
    words biases = allocate(staging, 64);
    copyColumns(5, 4096, bodyCount, bodyRows, bodies);
    copyColumns(1, 256, loopCount, loopInstructionStarts, starts);
    copyColumns(1, 256, callCount, callInstructionStarts, calls);

    LoopInstructionProductPlan plan = compileRoots(
      inputs,
      sourceStarts,
      loopRows,
      conditionRows,
      statementRows,
      blockRows,
      bodies,
      callStatements,
      callWindowRows,
      calls,
      callCode,
      nestedRows,
      loopLocalBases,
      starts,
      biases,
      loopWindowRows,
      output
    );
    if (plan.valid) {
      copyColumns(1, 256, loopCount, starts, loopInstructionStarts);
      copyColumns(1, 256, callCount, calls, callInstructionStarts);
    }

    drop(biases);
    drop(calls);
    drop(starts);
    drop(sourceStarts);
    drop(bodies);
    drop(staging);
    return plan;
  }
}
