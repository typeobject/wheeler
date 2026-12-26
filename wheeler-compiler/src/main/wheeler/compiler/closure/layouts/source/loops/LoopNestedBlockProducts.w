//! Measures and emits one-arm guards and the direct statements they enclose.

module wheeler.compiler.closure.loop_nested_block_products;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.closure.loop_body_instruction_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_offset_instruction_encoding;
import wheeler.compiler.closure.nested_source_call_windows;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;

classical class LoopNestedBlockProducts {
  private const long BLOCK_PARENT_ROW = 1024;
  private const long CONDITION_EQ_LITERAL = 1;
  private const long CONDITION_LT_LITERAL = 2;
  private const long CONDITION_BOOLEAN = 3;
  private const long CONDITION_EQ_LOCAL = 5;
  private const long CONDITION_LT_LOCAL = 6;
  private const long MAX_CODE_BYTES = 262144;
  private const long STATEMENT_BLOCK_ROW = 4096;
  private const long STATEMENT_FIRST_CHILD_ROW = 20480;

  /// Active rows in the shared products stay fixed throughout both walks.
  public record LoopInputs(
    long statements,
    long blocks,
    long bodies,
    long calls,
    long loops,
    long nested,
    boolean physical
  ) {}

  /// Instruction positions are relative to the function. Byte positions
  /// refer to the code buffer shared by all functions in this module.
  public record LoopSite(long instruction, long cursor, boolean publish) {}

  /// A right operand can hold a signed literal or another local.
  public record LoopGuard(long kind, long left, long right, long base) {}

  /// Reports one complete one-arm branch and direct child-body extent.
  public record LoopNestedBlockPlan(
    long instructionCount,
    long length,
    long childBodyCount,
    boolean valid
  ) {}

  private LoopNestedBlockPlan invalidBlock() {
    return new LoopNestedBlockPlan(0, 0, 0, false);
  }

  /// Finds the unique row for one source statement. A duplicate cannot
  /// stand in for an absent body when looking up a nested call.
  public long loopStatementRow(long statement, long count, borrow mut words rows) {
    long selected = -1;
    long row = 0;
    while (row < count) limit 4096 {
      if (rows[row] == statement) {
        if (-1 < selected) {
          return -2;
        }

        selected = row;
      }

      row += 1;
    }

    return selected;
  }

  /// Direct children share the same layout and call coordinates whether
  /// their parent is a loop or a guard.
  public LoopNestedBlockPlan writeLoopChild(
    long statement,
    LoopInputs inputs,
    LoopSite site,
    borrow mut words bodies,
    borrow mut words callStatements,
    borrow mut words callWindows,
    borrow mut words callStarts,
    borrow byteview callCode,
    borrow mut bytes output
  ) {
    long body = loopStatementRow(statement, inputs.bodies, bodies);
    if (-1 < body) {
      LoopBodyInstructionExtent extent = writeLoopBodyInstructionProduct(
        output,
        site.cursor,
        body,
        bodies,
        site.publish
      );
      return new LoopNestedBlockPlan(extent.instructionCount, extent.length, 1, extent.valid);
    }

    if (body != -1) {
      return invalidBlock();
    }

    NestedSourceCallWindow call = resolveNestedSourceCallWindow(
      statement,
      inputs.calls,
      callStatements,
      callWindows
    );
    if (call.valid == false) {
      return invalidBlock();
    }

    if (MAX_CODE_BYTES - call.length < site.cursor) {
      return invalidBlock();
    }

    if (site.publish) {
      long end = writeNestedSourceCallWindow(
        call.call,
        callWindows,
        callCode,
        site.cursor,
        output
      );
      assert(end == site.cursor + call.length);
      set(callStarts, call.call, site.instruction);
    }

    return new LoopNestedBlockPlan(call.instructionCount, call.length, 1, true);
  }

  /// Returns true for comparisons whose right operand needs frame rebasing.
  public boolean localGuardOperand(long kind) {
    if (kind == CONDITION_EQ_LOCAL) {
      return true;
    }

    return kind == CONDITION_LT_LOCAL;
  }

  /// Check both operand slots and the complete predicate frame.
  public boolean validLoopGuard(LoopGuard guard) {
    if (guard.kind < CONDITION_EQ_LITERAL) {
      return false;
    }

    if (CONDITION_LT_LOCAL < guard.kind) {
      return false;
    }

    if (guard.left < 0) {
      return false;
    }

    if (255 < guard.left) {
      return false;
    }

    if (localGuardOperand(guard.kind)) {
      if (guard.right < 0) {
        return false;
      }

      if (255 < guard.right) {
        return false;
      }
    }

    if (guard.base < 0) {
      return false;
    }

    if (guard.kind == CONDITION_BOOLEAN) {
      return guard.base < 256;
    }

    return guard.base < 254;
  }

  private long writeGuard(borrow mut bytes output, long cursor, LoopGuard guard, long target) {
    long condition = guard.base;
    if (guard.kind == CONDITION_BOOLEAN) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, condition, guard.left);
    } else {
      long comparison = OPCODE_LOCAL_EQ;
      if (guard.kind == CONDITION_LT_LITERAL) {
        comparison = OPCODE_LOCAL_LT;
      }

      if (guard.kind == CONDITION_LT_LOCAL) {
        comparison = OPCODE_LOCAL_LT;
      }

      long right = scalarLoad(localGuardOperand(guard.kind));
      cursor = writeScalarPair(
        output,
        cursor,
        condition,
        OPCODE_LOCAL_MOVE,
        guard.left,
        right,
        guard.right,
        comparison
      );
      condition += 2;
    }

    return writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, condition, target);
  }

  /// Walks the children in statement order. Reserve the guard until the end
  /// of the walk so both branches name the instruction after the join.
  public LoopNestedBlockPlan walkLoopBlock(
    long parent,
    LoopInputs inputs,
    LoopGuard guard,
    LoopSite site,
    borrow mut words statements,
    borrow mut words blocks,
    borrow mut words bodies,
    borrow mut words callStatements,
    borrow mut words callWindows,
    borrow mut words callStarts,
    borrow byteview callCode,
    borrow mut bytes output
  ) {
    if (validLoopGuard(guard) == false) {
      return invalidBlock();
    }

    if (statements[LOOP_STATEMENT_CHILD_COUNT_ROW + parent] != 1) {
      return invalidBlock();
    }

    long child = statements[STATEMENT_FIRST_CHILD_ROW + parent];
    if (child < 0) {
      return invalidBlock();
    }

    if (inputs.blocks - 1 < child) {
      return invalidBlock();
    }

    if (blocks[BLOCK_PARENT_ROW + child] != statements[STATEMENT_BLOCK_ROW + parent]) {
      return invalidBlock();
    }

    long header = 104;
    long count = 4;
    if (guard.kind == CONDITION_BOOLEAN) {
      header = 48;
      count = 2;
    }

    long length = header;
    long children = 0;
    long statement = 0;
    while (statement < inputs.statements) limit 4096 {
      if (statements[STATEMENT_BLOCK_ROW + statement] == child) {
        if (statements[LOOP_STATEMENT_CHILD_COUNT_ROW + statement] != 0) {
          return invalidBlock();
        }

        if (children == 64) {
          return invalidBlock();
        }

        LoopSite position = new LoopSite(
          site.instruction + count,
          site.cursor + length,
          site.publish
        );
        LoopNestedBlockPlan plan = writeLoopChild(
          statement,
          inputs,
          position,
          bodies,
          callStatements,
          callWindows,
          callStarts,
          callCode,
          output
        );
        if (plan.valid == false) {
          return invalidBlock();
        }

        count += plan.instructionCount;
        length += plan.length;
        children += 1;
      }

      statement += 1;
    }

    if (children == 0) {
      return invalidBlock();
    }

    if (MAX_CODE_BYTES - length - 16 < site.cursor) {
      return invalidBlock();
    }

    if (site.publish) {
      long target = site.instruction + count + 1;
      long start = writeGuard(output, site.cursor, guard, target);
      assert(start == site.cursor + header);
      long end = writeUnary(output, site.cursor + length, OPCODE_JUMP, target);
      assert(end == site.cursor + length + 16);
    }

    return new LoopNestedBlockPlan(count + 1, length + 16, children, true);
  }

  /// A standalone guard needs its own measurement. The enclosing loop walk
  /// already visits every guard once before it publishes any code.
  public LoopNestedBlockPlan writeLoopNestedBlockProducts(
    long parentStatement,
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
    long conditionKind,
    long conditionLocal,
    long conditionLiteral,
    long conditionLocalBase,
    long instructionBase,
    boolean publish,
    long outputStart,
    borrow mut bytes output
  ) {
    assert(-1 < parentStatement);
    assert(parentStatement < statementCount);
    assert(statementCount < 4097);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(-1 < blockCount);
    assert(blockCount < 1025);
    assert(bufferLength(blockRows) == 6144);
    assert(-1 < bodyCount);
    assert(bodyCount < 4097);
    assert(bufferLength(bodyRows) == BODY_ROWS);
    assert(-1 < callCount);
    assert(callCount < 257);
    assert(bufferLength(callStatements) == 256);
    assert(bufferLength(callWindowRows) == 768);
    assert(bufferLength(callInstructionStarts) == 256);
    assert(bufferLength(callCode) == MAX_CODE_BYTES);
    assert(-1 < instructionBase);
    assert(-1 < outputStart);
    assert(outputStart < MAX_CODE_BYTES + 1);
    assert(bufferLength(output) == MAX_CODE_BYTES);

    LoopInputs inputs = new LoopInputs(
      statementCount,
      blockCount,
      bodyCount,
      callCount,
      0,
      0,
      true
    );
    LoopGuard guard = new LoopGuard(
      conditionKind,
      conditionLocal,
      conditionLiteral,
      conditionLocalBase
    );
    LoopNestedBlockPlan measured = walkLoopBlock(
      parentStatement,
      inputs,
      guard,
      new LoopSite(instructionBase, outputStart, false),
      statementRows,
      blockRows,
      bodyRows,
      callStatements,
      callWindowRows,
      callInstructionStarts,
      callCode,
      output
    );
    if (measured.valid == false) {
      return measured;
    }

    if (publish == false) {
      return measured;
    }

    return walkLoopBlock(
      parentStatement,
      inputs,
      guard,
      new LoopSite(instructionBase, outputStart, true),
      statementRows,
      blockRows,
      bodyRows,
      callStatements,
      callWindowRows,
      callInstructionStarts,
      callCode,
      output
    );
  }
}
