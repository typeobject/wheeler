//! Emits canonical bytecode for bounded local loops.

module wheeler.compiler.loop_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.loop_kinds;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_local_loop_forms;
import wheeler.compiler.resolved_local_loop_operands;
import wheeler.compiler.statement_kinds;

classical class LoopCodegen {
  private const long LOOP_SOURCE_FORM_COUNT = 2;
  private const long LOOP_UPDATE_FORM_WIDTH = 4;

  /// Emits one resolved signed-local while loop.
  public long writeLocalWhile(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long instructionBase
  ) {
    long target = resolvedLocalWhileTarget(opcode);
    long form = resolvedLocalWhileForm(opcode);
    long limitOpcode = OPCODE_LOCAL_CONST;
    if (localWhileLimitPair(form) % LOOP_SOURCE_FORM_COUNT == 1) {
      limitOpcode = OPCODE_LOCAL_MOVE;
    }

    cursor = writeBinary(output, cursor, limitOpcode, localBase, secondaryOperand);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, localBase + 1, 0);

    long leftOpcode = OPCODE_LOCAL_MOVE;
    long leftOperand = target;
    long conditionOpcode = OPCODE_LOCAL_CONST;
    long conditionOperand = operand;
    if (localWhileConditionBit(form) == STATEMENT_LOCAL_WHILE_CONDITION_NAMED) {
      conditionOpcode = OPCODE_LOCAL_MOVE;
    }

    if (localWhileReversed(form)) {
      leftOpcode = OPCODE_LOCAL_CONST;
      leftOperand = operand;
      conditionOpcode = OPCODE_LOCAL_MOVE;
      conditionOperand = target;
    }

    cursor = writeBinary(output, cursor, leftOpcode, localBase + 2, leftOperand);
    cursor = writeBinary(output, cursor, conditionOpcode, localBase + 3, conditionOperand);
    cursor = writeTernary(
      output,
      cursor,
      OPCODE_LOCAL_LT,
      localBase + 4,
      localBase + 2,
      localBase + 3
    );
    cursor = writeBinary(
      output,
      cursor,
      OPCODE_JUMP_IF_ZERO,
      localBase + 4,
      instructionBase + 10
    );
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_LOOP_CHECK, localBase + 1, localBase);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, localBase + 5, 1);

    long updateForm = localWhileUpdateBits(form) / LOOP_UPDATE_FORM_WIDTH * LOOP_UPDATE_FORM_WIDTH;
    long updateOpcode = OPCODE_LOCAL_ADD;
    if (updateForm == STATEMENT_LOCAL_WHILE_SUB_FORM) {
      updateOpcode = OPCODE_LOCAL_SUB;
    }

    if (updateForm == STATEMENT_LOCAL_WHILE_XOR_FORM) {
      updateOpcode = OPCODE_LOCAL_XOR;
    }

    cursor = writeTernary(output, cursor, updateOpcode, target, target, localBase + 5);
    return writeUnary(output, cursor, OPCODE_JUMP, instructionBase + 2);
  }
}
