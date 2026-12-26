//! Walks a loop and its nested controls in source order.

module wheeler.compiler.closure.loop_nested_loop_products;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;

classical class LoopNestedLoopProducts {
  private const long LOOP_CONDITION_ROW = 768;
  private const long LOOP_LIMIT_ROW = 1024;
  private const long LOOP_FIRST_BODY_STATEMENT_ROW = 1536;
  private const long LOOP_BODY_STATEMENT_COUNT_ROW = 1792;
  private const long LOOP_DEPTH_ROW = 2048;
  private const long LOOP_STATEMENT_ROW = 512;
  private const long CONDITION_LEFT_KIND_ROW = 256;
  private const long CONDITION_LEFT_OPERAND_ROW = 512;
  private const long CONDITION_RIGHT_KIND_ROW = 768;
  private const long CONDITION_RIGHT_OPERAND_ROW = 1024;
  private const long HEADER_LENGTH = 176;
  private const long HEADER_INSTRUCTIONS = 7;
  private const long MAX_CODE_BYTES = 262144;

  private LoopNestedBlockPlan invalidLoop() {
    return new LoopNestedBlockPlan(0, 0, 0, false);
  }

  /// Code and local types use the same owner and statement ordinal to
  /// distinguish a nested loop from a guarded block.
  public long loopRowAtStatement(
    long statement,
    long count,
    borrow mut words loops,
    borrow mut words statements
  ) {
    long owner = statements[statement];
    long ordinal = statements[LOOP_STATEMENT_ORDINAL_ROW + statement];
    long selected = -1;
    long loop = 0;
    while (loop < count) limit 256 {
      if (loops[loop] == owner) {
        if (loops[LOOP_STATEMENT_ROW + loop] == ordinal) {
          if (-1 < selected) {
            return -2;
          }

          selected = loop;
        }
      }

      loop += 1;
    }

    return selected;
  }

  private LoopGuard nestedGuard(
    long statement,
    long nested,
    LoopInputs inputs,
    borrow mut words loops,
    borrow mut words bases,
    borrow mut words statements,
    borrow mut words guards
  ) {
    long kind = guards[NESTED_KIND_ROW + nested];
    long left = guards[NESTED_CONDITION_LOCAL_ROW + nested];
    long right = guards[NESTED_CONDITION_LITERAL_ROW + nested];
    long base = guards[NESTED_LOCAL_BASE_ROW + nested];

    // Logical inputs omit the five temporaries of each preceding loop.
    // A local below the insertion point belongs to the enclosing frame.
    if (inputs.physical == false) {
      long ordinal = statements[LOOP_STATEMENT_ORDINAL_ROW + statement];
      long loop = 0;
      while (loop < inputs.loops) limit 256 {
        if (loops[loop] == statements[statement]) {
          if (loops[LOOP_STATEMENT_ROW + loop] < ordinal) {
            if (bases[loop] < left + 1) {
              left += 5;
            }

            if (localGuardOperand(kind)) {
              if (bases[loop] < right + 1) {
                right += 5;
              }
            }

            base += 5;
          }
        }

        loop += 1;
      }
    }

    return new LoopGuard(kind, left, right, base);
  }

  private boolean validConditionOperand(long kind, long operand) {
    if (kind == 0) {
      return true;
    }

    if (kind != 1) {
      return false;
    }

    if (operand < 0) {
      return false;
    }

    return operand < 256;
  }

  private boolean validCondition(long condition, long count, borrow mut words conditions) {
    if (condition < 0) {
      return false;
    }

    if (count - 1 < condition) {
      return false;
    }

    if (
      validConditionOperand(
        conditions[CONDITION_LEFT_KIND_ROW + condition],
        conditions[CONDITION_LEFT_OPERAND_ROW + condition]
      ) == false
    ) {
      return false;
    }

    return validConditionOperand(
      conditions[CONDITION_RIGHT_KIND_ROW + condition],
      conditions[CONDITION_RIGHT_OPERAND_ROW + condition]
    );
  }

  private void writeHeader(
    LoopSite site,
    long base,
    long limitValue,
    long condition,
    long target,
    borrow mut words conditions,
    borrow mut bytes output
  ) {
    long cursor = writeBinary(output, site.cursor, OPCODE_LOCAL_CONST, base, limitValue);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, base + 1, 0);

    // The back edge skips those initializers. Each visit reloads both
    // operands before testing the remaining iteration allowance.
    long left = scalarLoad(conditions[CONDITION_LEFT_KIND_ROW + condition] == 1);
    long right = scalarLoad(conditions[CONDITION_RIGHT_KIND_ROW + condition] == 1);
    cursor = writeScalarPair(
      output,
      cursor,
      base + 2,
      left,
      conditions[CONDITION_LEFT_OPERAND_ROW + condition],
      right,
      conditions[CONDITION_RIGHT_OPERAND_ROW + condition],
      OPCODE_LOCAL_LT
    );
    cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, base + 4, target);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_LOOP_CHECK, base + 1, base);
    assert(cursor == site.cursor + HEADER_LENGTH);
  }

  private LoopNestedBlockPlan walkStatement(
    long statement,
    long depth,
    LoopInputs inputs,
    LoopSite site,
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
    borrow mut words windows,
    borrow mut bytes output
  ) {
    if (statements[LOOP_STATEMENT_CHILD_COUNT_ROW + statement] == 0) {
      return writeLoopChild(
        statement,
        inputs,
        site,
        bodies,
        callStatements,
        callWindows,
        callStarts,
        callCode,
        output
      );
    }

    long child = loopRowAtStatement(statement, inputs.loops, loops, statements);
    if (-1 < child) {
      return writeNestedLoopInstructionProduct(
        child,
        depth + 1,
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
    }

    if (child != -1) {
      return invalidLoop();
    }

    long nested = loopStatementRow(statement, inputs.nested, guards);
    if (nested < 0) {
      return invalidLoop();
    }

    LoopGuard guard = nestedGuard(
      statement,
      nested,
      inputs,
      loops,
      bases,
      statements,
      guards
    );
    return walkLoopBlock(
      statement,
      inputs,
      guard,
      site,
      statements,
      blocks,
      bodies,
      callStatements,
      callWindows,
      callStarts,
      callCode,
      output
    );
  }

  /// The root driver measures every loop before calling this walk with
  /// publication enabled. Each child occupies the same window on both passes.
  public LoopNestedBlockPlan writeNestedLoopInstructionProduct(
    long loop,
    long depth,
    LoopInputs inputs,
    LoopSite site,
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
    borrow mut words windows,
    borrow mut bytes output
  ) {
    if (4 < depth) {
      return invalidLoop();
    }

    if (loops[LOOP_DEPTH_ROW + loop] != depth) {
      return invalidLoop();
    }

    long condition = loops[LOOP_CONDITION_ROW + loop];
    if (validCondition(condition, inputs.loops, conditions) == false) {
      return invalidLoop();
    }

    long first = loops[LOOP_FIRST_BODY_STATEMENT_ROW + loop];
    long children = loops[LOOP_BODY_STATEMENT_COUNT_ROW + loop];
    long length = HEADER_LENGTH;
    long count = HEADER_INSTRUCTIONS;
    long offset = 0;
    while (offset < children) limit 64 {
      LoopSite position = new LoopSite(
        site.instruction + count,
        site.cursor + length,
        site.publish
      );
      LoopNestedBlockPlan child = walkStatement(
        first + offset,
        depth,
        inputs,
        position,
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
      if (child.valid == false) {
        return invalidLoop();
      }

      count += child.instructionCount;
      length += child.length;
      offset += 1;
    }

    if (MAX_CODE_BYTES - length - 16 < site.cursor) {
      return invalidLoop();
    }

    if (site.publish) {
      writeHeader(
        site,
        bases[loop],
        loops[LOOP_LIMIT_ROW + loop],
        condition,
        site.instruction + count + 1,
        conditions,
        output
      );
      long end = writeUnary(output, site.cursor + length, OPCODE_JUMP, site.instruction + 2);
      assert(end == site.cursor + length + 16);
      set(windows, loop, site.cursor);
      set(windows, 256 + loop, count + 1);
      set(windows, 512 + loop, length + 16);
    }

    return new LoopNestedBlockPlan(count + 1, length + 16, children, true);
  }
}
