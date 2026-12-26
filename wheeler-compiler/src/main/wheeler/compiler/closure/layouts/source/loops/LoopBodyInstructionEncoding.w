//! Measures and emits resolved statements inside structured loops.

module wheeler.compiler.closure.loop_body_instruction_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.closure.loop_arithmetic_instruction_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_offset_instruction_encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.mutation_codegen;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_local_assignments;
import wheeler.compiler.resolved_local_copy_kinds;
import wheeler.compiler.resolved_local_updates;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.storage_opcodes;

classical class LoopBodyInstructionEncoding {
  private const long OPERAND_LOCAL = 1;

  // Loop products have their own Boolean assignment range. Translate only
  // that range. Every other mutation uses the ordinary statement identity.
  private long mutation(long opcode) {
    if (resolvedLocalUpdate(opcode)) {
      return opcode;
    }

    if (STATEMENT_LOCAL_ASSIGN_SIGNED_LITERAL_BASE - 1 < opcode) {
      if (opcode < STATEMENT_LOCAL_ASSIGN_SIGNED_LOCAL_BASE + 256) {
        return opcode;
      }
    }

    if (BODY_ASSIGN_BOOLEAN_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_ASSIGN_BOOLEAN_LOCAL_BASE + 256) {
        return STATEMENT_LOCAL_ASSIGN_BOOLEAN_LITERAL_BASE + (
          opcode - BODY_ASSIGN_BOOLEAN_LITERAL_BASE
        );
      }
    }

    return -1;
  }

  private boolean comparisonAssertion(long opcode) {
    if (BODY_ASSERT_EQ_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_ASSERT_LT_LITERAL_BASE + 256) {
        return true;
      }
    }

    if (BODY_ASSERT_LITERAL_LT_BASE - 1 < opcode) {
      return opcode < BODY_ASSERT_LOCAL_LT_BASE + 256;
    }

    return false;
  }

  private long projection(long opcode) {
    if (opcode == BODY_UTF8_SCALAR) {
      return OPCODE_UTF8_SCALAR;
    }

    if (opcode == BODY_UTF8_WIDTH) {
      return OPCODE_UTF8_WIDTH;
    }

    if (BODY_BOOLEAN_EQ_LITERAL_BASE - 1 < opcode) {
      if (opcode < BODY_BOOLEAN_EQ_LITERAL_BASE + 256) {
        return OPCODE_LOCAL_EQ;
      }
    }

    return -1;
  }

  private boolean simpleDeclaration(long opcode) {
    if (opcode == STATEMENT_LOCAL_LONG) {
      return true;
    }

    if (opcode == BODY_BOOLEAN_LITERAL) {
      return true;
    }

    return resolvedLocalLongCopy(opcode);
  }

  /// Measures locals and code together. A gap between two opcode ranges
  /// must fail before the surrounding block assigns any jump targets.
  private LoopBodyInstructionExtent loopBodyInstructionExtent(long opcode, long operand) {
    if (simpleDeclaration(opcode)) {
      return new LoopBodyInstructionExtent(2, 2, 48, true);
    }

    if (opcode == BODY_ASSERT_BOOLEAN) {
      return new LoopBodyInstructionExtent(1, 2, 40, true);
    }

    if (comparisonAssertion(opcode)) {
      return new LoopBodyInstructionExtent(3, 4, 96, true);
    }

    if (-1 < projection(opcode)) {
      return new LoopBodyInstructionExtent(4, 4, 104, true);
    }

    if (arithmeticBodyOpcode(opcode)) {
      return new LoopBodyInstructionExtent(4, 4, 104, true);
    }

    long statement = mutation(opcode);
    if (-1 < statement) {
      if (resolvedLocalUpdate(statement)) {
        return new LoopBodyInstructionExtent(1, 2, 56, true);
      }

      return new LoopBodyInstructionExtent(1, 2, 48, true);
    }

    return loopBufferExtent(opcode, operand);
  }

  /// Returns minus one when the statement has no instruction plan.
  public long loopBodyLocalCount(long opcode, long operand) {
    LoopBodyInstructionExtent extent = loopBodyInstructionExtent(opcode, operand);
    return extent.localCount;
  }

  private long writeDeclaration(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long operand
  ) {
    long load = OPCODE_LOCAL_CONST;
    if (resolvedLocalLongCopy(opcode)) {
      load = OPCODE_LOCAL_MOVE;
      operand = opcode - STATEMENT_LOCAL_LONG_COPY_BASE;
    }

    cursor = writeBinary(output, cursor, load, base, operand);
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, base);
  }

  private long writeProjection(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long operand,
    long operation
  ) {
    long left = operand / 256;
    long right = operand % 256;
    long load = OPCODE_LOCAL_MOVE;
    if (operation == OPCODE_LOCAL_EQ) {
      left = opcode - BODY_BOOLEAN_EQ_LITERAL_BASE;
      right = operand;
      load = OPCODE_LOCAL_CONST;
    }

    cursor = writeScalarPair(
      output,
      cursor,
      base,
      OPCODE_LOCAL_MOVE,
      left,
      load,
      right,
      operation
    );
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 3, base + 2);
  }

  private long writeAssertion(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long kind,
    long operand
  ) {
    // The opcode holds one local. Preserve the order of a literal on the
    // left of a less-than expression since exchanging the operands changes it.
    long local = opcode % 256;
    if (BODY_ASSERT_LITERAL_LT_BASE - 1 < opcode) {
      if (opcode < BODY_ASSERT_LOCAL_LT_BASE) {
        return writeScalarAssertion(
          output,
          cursor,
          base,
          OPCODE_LOCAL_CONST,
          operand,
          OPCODE_LOCAL_MOVE,
          local,
          OPCODE_LOCAL_LT
        );
      }
    }

    long comparison = OPCODE_LOCAL_LT;
    if (opcode < BODY_ASSERT_LT_LITERAL_BASE) {
      comparison = OPCODE_LOCAL_EQ;
    }

    return writeScalarAssertion(
      output,
      cursor,
      base,
      OPCODE_LOCAL_MOVE,
      local,
      scalarLoad(kind == OPERAND_LOCAL),
      operand,
      comparison
    );
  }

  private long writeBody(
    borrow mut bytes output,
    long cursor,
    long base,
    long opcode,
    long kind,
    long operand
  ) {
    if (simpleDeclaration(opcode)) {
      return writeDeclaration(output, cursor, base, opcode, operand);
    }

    if (opcode == BODY_ASSERT_BOOLEAN) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, operand);
      return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, base);
    }

    if (comparisonAssertion(opcode)) {
      return writeAssertion(output, cursor, base, opcode, kind, operand);
    }

    long operation = projection(opcode);
    if (-1 < operation) {
      return writeProjection(output, cursor, base, opcode, operand, operation);
    }

    if (arithmeticBodyOpcode(opcode)) {
      return writeArithmeticBodyInstruction(output, cursor, base, opcode, kind, operand);
    }

    long statement = mutation(opcode);
    if (-1 < statement) {
      return writeMutationStatement(output, cursor, statement, operand, base);
    }

    return writeLoopBufferInstruction(output, cursor, base, opcode, operand);
  }

  /// The low byte selects a local only for these instruction families.
  /// In particular, a UTF-8 projection carries both locals in its operand.
  public boolean loopOpcodeHasLocal(long opcode) {
    if (resolvedLocalLongCopy(opcode)) {
      return true;
    }

    if (-1 < mutation(opcode)) {
      return true;
    }

    if (comparisonAssertion(opcode)) {
      return true;
    }

    if (arithmeticBodyOpcode(opcode)) {
      return true;
    }

    return projection(opcode) == OPCODE_LOCAL_EQ;
  }

  /// Validate the operand before either remapping or encoding the row.
  public boolean validLoopOperand(long opcode, long kind, long operand) {
    if (kind == OPERAND_LOCAL) {
      if (operand < 0) {
        return false;
      }

      if (255 < operand) {
        return false;
      }

      if (0 < loopTupleScale(opcode)) {
        return false;
      }
    } else {
      if (kind != 0) {
        return false;
      }
    }

    long statement = mutation(opcode);
    if (-1 < statement) {
      if (resolvedLocalUpdate(statement)) {
        return resolvedLocalUpdateNamed(statement) == (kind == OPERAND_LOCAL);
      }

      return resolvedLocalAssignmentNamed(statement) == (kind == OPERAND_LOCAL);
    }

    if (arithmeticBodyOpcode(opcode)) {
      return(BODY_LONG_ADD_LOCAL_BASE - 1 < opcode) == (kind == OPERAND_LOCAL);
    }

    if (opcode == BODY_ASSERT_BOOLEAN) {
      return kind == OPERAND_LOCAL;
    }

    if (comparisonAssertion(opcode)) {
      return(BODY_ASSERT_LOCAL_LT_BASE - 1 < opcode) == (kind == OPERAND_LOCAL);
    }

    if (opcode == BODY_BOOLEAN_LITERAL) {
      if (operand != 0) {
        return operand == 1;
      }
    }

    boolean utf8 = opcode == BODY_UTF8_SCALAR;
    if (opcode == BODY_UTF8_WIDTH) {
      utf8 = true;
    }

    if (utf8) {
      if (operand < 0) {
        return false;
      }

      return operand < 65536;
    }

    return true;
  }

  /// Both passes check the physical operands. The second pass must fill
  /// precisely the space reserved by the first.
  public LoopBodyInstructionExtent writeLoopBodyInstructionProduct(
    borrow mut bytes output,
    long cursor,
    long body,
    borrow mut words bodyRows,
    boolean publish
  ) {
    long base = bodyRows[BODY_LOCAL_BASE_ROW + body];
    long opcode = bodyRows[BODY_OPCODE_ROW + body];
    long kind = bodyRows[BODY_OPERAND_KIND_ROW + body];
    long operand = bodyRows[BODY_OPERAND_ROW + body];
    LoopBodyInstructionExtent extent = loopBodyInstructionExtent(opcode, operand);
    if (extent.valid == false) {
      return extent;
    }

    if (base < 0) {
      return new LoopBodyInstructionExtent(-1, 0, 0, false);
    }

    if (256 - extent.localCount < base) {
      return new LoopBodyInstructionExtent(-1, 0, 0, false);
    }

    if (validLoopOperand(opcode, kind, operand) == false) {
      return new LoopBodyInstructionExtent(-1, 0, 0, false);
    }

    if (cursor < 0) {
      return new LoopBodyInstructionExtent(-1, 0, 0, false);
    }

    if (bufferLength(output) - extent.length < cursor) {
      return new LoopBodyInstructionExtent(-1, 0, 0, false);
    }

    if (publish) {
      long end = writeBody(output, cursor, base, opcode, kind, operand);
      assert(end == cursor + extent.length);
    }

    return extent;
  }
}
