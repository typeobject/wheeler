//! Publishes canonical local types for resolved direct loop products.

module wheeler.compiler.closure.loop_local_type_products;

import wheeler.compiler.closure.loop_body_instruction_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.closure.loop_nested_loop_products;
import wheeler.compiler.closure.loop_offset_instruction_encoding;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.type_codes;

classical class LoopLocalTypeProducts {
  private const long BODY_COUNT_LIMIT = 4096;
  private const long LOOP_BODY_STATEMENT_COUNT_ROW = 1792;
  private const long LOOP_COUNT_LIMIT = 256;
  private const long LOOP_DEPTH_ROW = 2048;
  private const long LOOP_FIRST_BODY_STATEMENT_ROW = 1536;
  private const long LOOP_ROWS = 2304;
  private const long MAX_LOCALS = 256;
  private const long MAX_STATEMENTS = 4096;
  private const long STATEMENT_BLOCK_ROW = 4096;
  private const long STATEMENT_FIRST_CHILD_ROW = 20480;
  private const long TYPE_ROWS = 12288;
  private const long TYPE_LOCAL_ROW = 4096;
  private const long TYPE_CODE_ROW = 8192;

  /// Reports one complete loop-local type extent.
  public record LoopLocalTypePlan(long typeCount, boolean valid) {}

  private long bodyLocalType(long opcode, long operand, long offset) {
    if (opcode == BODY_BOOLEAN_LITERAL) {
      return TYPE_BOOLEAN;
    }

    if (opcode == BODY_ASSERT_BOOLEAN) {
      return TYPE_BOOLEAN;
    }

    if (BODY_ASSIGN_BOOLEAN_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_ASSIGN_BOOLEAN_LOCAL_BASE + MAX_LOCALS) {
        return TYPE_BOOLEAN;
      }
    }

    // Comparisons use signed operands. The result and its declaration
    // copy are Boolean. An assertion has only the result local.
    if (1 < offset) {
      if (BODY_ASSERT_EQ_LITERAL_BASE - 1 < opcode) {
        if (opcode < BODY_BOOLEAN_LITERAL) {
          return TYPE_BOOLEAN;
        }
      }

      if (BODY_BOOLEAN_EQ_LITERAL_BASE - 1 < opcode) {
        if (opcode < BODY_ASSERT_LOCAL_LT_BASE + MAX_LOCALS) {
          return TYPE_BOOLEAN;
        }
      }
    }

    if (offset == 0) {
      if (opcode == BODY_UTF8_SCALAR) {
        return TYPE_UTF8_BORROW;
      }

      if (opcode == BODY_UTF8_WIDTH) {
        return TYPE_UTF8_BORROW;
      }
    }

    return loopBufferLocalType(opcode, operand, offset);
  }

  private void writeType(borrow mut words rows, long row, long owner, long local, long code) {
    set(rows, row, owner);
    set(rows, TYPE_LOCAL_ROW + row, local);
    set(rows, TYPE_CODE_ROW + row, code);
  }

  private boolean fits(long row, long base, long count) {
    if (row < 0) {
      return false;
    }

    if (base < 0) {
      return false;
    }

    if (count < 0) {
      return false;
    }

    if (MAX_LOCALS - count < base) {
      return false;
    }

    return row < TYPE_LOCAL_ROW - count + 1;
  }

  private long directTypes(
    long row,
    long owner,
    long statement,
    LoopInputs inputs,
    borrow mut words bodies,
    borrow mut words calls,
    borrow mut words positions,
    borrow mut words types
  ) {
    long body = loopStatementRow(statement, inputs.bodies, bodies);
    if (body == -1) {
      // The call product owns its argument and result locals.
      if (-1 < loopStatementRow(statement, inputs.calls, calls)) {
        return row;
      }

      return -1;
    }

    if (body < 0) {
      return -1;
    }

    long opcode = bodies[BODY_OPCODE_ROW + body];
    long operand = bodies[BODY_OPERAND_ROW + body];
    long count = loopBodyLocalCount(opcode, operand);
    long base = positions[statement];
    if (fits(row, base, count) == false) {
      return -1;
    }

    long offset = 0;
    while (offset < count) limit 7 {
      writeType(
        types,
        row + offset,
        owner,
        base + offset,
        bodyLocalType(opcode, operand, offset)
      );
      offset += 1;
    }

    return row + count;
  }

  private long guardTypes(
    long row,
    long owner,
    long statement,
    LoopInputs inputs,
    borrow mut words statements,
    borrow mut words bodies,
    borrow mut words calls,
    borrow mut words guards,
    borrow mut words positions,
    borrow mut words types
  ) {
    long guard = loopStatementRow(statement, inputs.nested, guards);
    if (guard < 0) {
      return -1;
    }

    long kind = guards[NESTED_KIND_ROW + guard];
    long count = 3;
    if (kind == CONDITION_BOOLEAN) {
      count = 1;
    }

    long base = positions[statement];
    if (fits(row, base, count) == false) {
      return -1;
    }

    if (count == 3) {
      long operand = TYPE_SIGNED;
      if (kind == CONDITION_BOOLEAN_LITERAL) {
        operand = TYPE_BOOLEAN;
      }

      writeType(types, row, owner, base, operand);
      writeType(types, row + 1, owner, base + 1, operand);
    }

    writeType(types, row + count - 1, owner, base + count - 1, TYPE_BOOLEAN);
    row += count;

    long block = statements[STATEMENT_FIRST_CHILD_ROW + statement];
    long child = 0;
    while (child < inputs.statements) limit MAX_STATEMENTS {
      if (statements[STATEMENT_BLOCK_ROW + child] == block) {
        row = directTypes(row, owner, child, inputs, bodies, calls, positions, types);
        if (row < 0) {
          return -1;
        }
      }

      child += 1;
    }

    return row;
  }

  private long loopTypes(
    long row,
    long loop,
    LoopInputs inputs,
    borrow mut words loops,
    borrow mut words statements,
    borrow mut words bodies,
    borrow mut words calls,
    borrow mut words guards,
    borrow mut words bases,
    borrow mut words positions,
    borrow mut words types
  ) {
    long owner = loops[loop];
    long depth = loops[LOOP_DEPTH_ROW + loop];
    if (depth < 1) {
      return -1;
    }

    if (4 < depth) {
      return -1;
    }

    if (owner < 0) {
      return -1;
    }

    if (63 < owner) {
      return -1;
    }

    long base = bases[loop];
    if (fits(row, base, 5) == false) {
      return -1;
    }

    long offset = 0;
    while (offset < 4) limit 4 {
      writeType(types, row + offset, owner, base + offset, TYPE_SIGNED);
      offset += 1;
    }

    writeType(types, row + 4, owner, base + 4, TYPE_BOOLEAN);
    row += 5;
    long count = loops[LOOP_BODY_STATEMENT_COUNT_ROW + loop];
    if (count == 0) {
      return row;
    }

    if (count < 0) {
      return -1;
    }

    if (64 < count) {
      return -1;
    }

    long first = loops[LOOP_FIRST_BODY_STATEMENT_ROW + loop];
    if (first < 0) {
      return -1;
    }

    if (inputs.statements - count < first) {
      return -1;
    }

    // A nested loop gets its own frame when its loop row is visited.
    // Only a guard contributes additional child rows to this loop.
    offset = 0;
    while (offset < count) limit 64 {
      long statement = first + offset;
      if (statements[LOOP_STATEMENT_CHILD_COUNT_ROW + statement] == 0) {
        row = directTypes(row, owner, statement, inputs, bodies, calls, positions, types);
      } else {
        long child = loopRowAtStatement(statement, inputs.loops, loops, statements);
        if (child == -2) {
          return -1;
        }

        if (child == -1) {
          row = guardTypes(
            row,
            owner,
            statement,
            inputs,
            statements,
            bodies,
            calls,
            guards,
            positions,
            types
          );
        }
      }

      if (row < 0) {
        return -1;
      }

      offset += 1;
    }

    return row;
  }

  /// Publishes exact loop-frame and direct-body local types after complete validation.
  public LoopLocalTypePlan materializeLoopLocalTypeProducts(
    long loopCount,
    borrow mut words loopRows,
    long statementCount,
    borrow mut words statementRows,
    long bodyCount,
    borrow mut words bodyRows,
    long callCount,
    borrow mut words callStatements,
    long nestedCount,
    borrow mut words nestedRows,
    borrow mut words loopLocalBases,
    borrow mut words statementPhysicalStarts,
    borrow mut words typeRows
  ) {
    assert(-1 < loopCount);
    assert(loopCount < LOOP_COUNT_LIMIT + 1);
    assert(bufferLength(loopRows) == LOOP_ROWS);
    assert(-1 < statementCount);
    assert(statementCount < MAX_STATEMENTS + 1);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(-1 < bodyCount);
    assert(bodyCount < BODY_COUNT_LIMIT + 1);
    assert(bufferLength(bodyRows) == BODY_ROWS);
    assert(-1 < callCount);
    assert(callCount < 257);
    assert(bufferLength(callStatements) == 256);
    assert(-1 < nestedCount);
    assert(nestedCount < BODY_COUNT_LIMIT + 1);
    assert(bufferLength(nestedRows) == NESTED_ROWS);
    assert(bufferLength(loopLocalBases) == LOOP_COUNT_LIMIT);
    assert(bufferLength(statementPhysicalStarts) == MAX_STATEMENTS);
    assert(bufferLength(typeRows) == TYPE_ROWS);

    LoopInputs inputs = new LoopInputs(
      statementCount,
      0,
      bodyCount,
      callCount,
      loopCount,
      nestedCount,
      true
    );
    region staging = new region(/* bytes= */ 98304, /* allocations= */ 1);
    words stagedTypes = allocate(staging, TYPE_ROWS);
    long count = 0;
    long loop = 0;
    while (loop < loopCount) limit LOOP_COUNT_LIMIT {
      count = loopTypes(
        count,
        loop,
        inputs,
        loopRows,
        statementRows,
        bodyRows,
        callStatements,
        nestedRows,
        loopLocalBases,
        statementPhysicalStarts,
        stagedTypes
      );
      if (count < 0) {
        drop(stagedTypes);
        drop(staging);
        return new LoopLocalTypePlan(0, false);
      }

      loop += 1;
    }

    LoopLocalTypePlan plan = new LoopLocalTypePlan(count, true);
    long column = 0;
    while (column < 3) limit 3 {
      long row = 0;
      while (row < count) limit TYPE_LOCAL_ROW {
        long cell = column * TYPE_LOCAL_ROW + row;
        set(typeRows, cell, stagedTypes[cell]);
        row += 1;
      }

      column += 1;
    }

    drop(stagedTypes);
    drop(staging);
    return plan;
  }
}
