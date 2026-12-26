//! Emits helper bodies in function order followed by the entry statements.

module wheeler.compiler.program_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.codegen;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_source_types;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.ir;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_local_result_kinds;
import wheeler.compiler.resolved_local_returns;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.result_slot_codegen;

classical class ProgramCodegen {
  private const long MAX_ENTRY_HELPER_CALLS = 2;

  private long statementTarget(HelperBody body, long statement, long fallback) {
    // A guarded call can forward a second call as its result. The guard
    // comes first in source order and occupies the high part of the pair.
    long target = -1;
    long call = 0;
    while (call < body.callCount) limit MAX_SCALAR_HELPER_CALLS {
      if (statement == body.callStatements[call]) {
        if (-1 < target) {
          return target * MAX_SCALAR_HELPERS + body.callFunctions[call];
        }

        target = body.callFunctions[call];
      }

      call += 1;
    }

    if (target < 0) {
      return fallback;
    }

    return target;
  }

  private long writeTypedStatement(
    borrow mut bytes output,
    long cursor,
    HelperBody body,
    long index,
    long localBase,
    long instructionBase,
    long target
  ) {
    long opcode = body.opcodes[index];
    long operand = body.operands[index];
    long secondary = body.secondaryOperands[index];
    return writeHelperStatement(
      output,
      cursor,
      opcode,
      operand,
      secondary,
      localBase,
      instructionBase,
      target,
      helperSourceType(opcode, operand, secondary, 0, body),
      helperSourceType(opcode, operand, secondary, 1, body),
      helperSourceType(opcode, operand, secondary, 2, body),
      helperSourceType(opcode, operand, secondary, 3, body),
      helperSourceType(opcode, operand, secondary, 4, body),
      helperSourceType(opcode, operand, secondary, 5, body),
      helperSourceType(opcode, operand, secondary, 6, body)
    );
  }

  private long writeSequence(
    borrow mut bytes output,
    long cursor,
    HelperBody body,
    long localBase,
    boolean helper,
    boolean resolveEntrySources,
    long fallback
  ) {
    long index = 0;
    long instructionBase = 0;
    while (index < body.statementCount) limit MAX_MINIMAL_STATEMENTS {
      long opcode = body.opcodes[index];
      long target = statementTarget(body, index, fallback);
      boolean typed = helper;
      if (resolveEntrySources) {
        typed = statementUsesDeclaredSources(body, index);
      }

      if (typed) {
        cursor = writeTypedStatement(
          output,
          cursor,
          body,
          index,
          localBase,
          instructionBase,
          target
        );
      } else {
        cursor = writeStatement(
          output,
          cursor,
          opcode,
          body.operands[index],
          body.secondaryOperands[index],
          localBase,
          instructionBase,
          target
        );
      }

      localBase += statementLocalCount(opcode);
      instructionBase += statementInstructionCount(opcode);
      index += 1;
    }

    return cursor;
  }

  private long writeReversibleHelper(borrow mut bytes output, long cursor, HelperBody body) {
    long index = 0;
    while (index < body.statementCount) limit MAX_MINIMAL_STATEMENTS {
      cursor = writeGlobalUpdate(output, cursor, body.opcodes[index], body.operands[index]);
      index += 1;
    }

    cursor = writeInstructionHeader(output, cursor, OPCODE_RETURN, INSTRUCTION_FORM_NULLARY);
    while (0 < index) limit MAX_MINIMAL_STATEMENTS {
      index -= 1;
      cursor = writeInverseGlobalUpdate(
        output,
        cursor,
        body.opcodes[index],
        body.operands[index]
      );
    }

    return writeInstructionHeader(output, cursor, OPCODE_RETURN, INSTRUCTION_FORM_NULLARY);
  }

  private long writeResultExpression(
    borrow mut bytes output,
    long cursor,
    HelperBody body,
    long slot
  ) {
    // A checked prelude names its source in the declaration opcode. A direct
    // binary return stores the left source in the secondary operand column.
    long index = body.resultStatement;
    long opcode = body.opcodes[index];
    long right = body.operands[index];
    if (resolvedLocalLongPair(opcode)) {
      return writeResultSlotBinarySourcesBody(
        output,
        cursor,
        slot,
        resolvedLocalLongPairSource(opcode),
        resultPreludeOperation(opcode),
        right
      );
    }

    if (resolvedLocalLongBinary(opcode)) {
      return writeResultSlotBinaryBody(
        output,
        cursor,
        slot,
        resolvedLocalLongBinarySource(opcode),
        resultPreludeOperation(opcode),
        right
      );
    }

    if (resolvedSignedLocalReturn(opcode)) {
      return writeResultSlotSourceBody(output, cursor, slot, resolvedLocalReturnSource(opcode));
    }

    long left = body.secondaryOperands[index];
    if (returnLocalPairStatement(opcode)) {
      return writeResultSlotBinarySourcesBody(
        output,
        cursor,
        slot,
        left,
        resultBinaryOperation(opcode),
        right
      );
    }

    if (returnLocalBinaryStatement(opcode)) {
      return writeResultSlotBinaryBody(
        output,
        cursor,
        slot,
        left,
        resultBinaryOperation(opcode),
        right
      );
    }

    return writeResultSlotBody(output, cursor, slot, right);
  }

  private long writeHelperBody(
    borrow mut bytes output,
    long cursor,
    HelperBody body,
    long localBase,
    boolean resultSlot
  ) {
    if (resultSlot) {
      // The result exchange is its own inverse. Both descriptor windows must
      // contain the complete expression followed by the slot return.
      cursor = writeResultExpression(output, cursor, body, localBase);
      return writeResultExpression(output, cursor, body, localBase);
    }

    if (body.kind == HELPER_REVERSIBLE) {
      return writeReversibleHelper(output, cursor, body);
    }

    cursor = writeSequence(output, cursor, body, localBase, true, false, -1);
    if (body.kind == HELPER_VOID) {
      return writeInstructionHeader(output, cursor, OPCODE_RETURN, INSTRUCTION_FORM_NULLARY);
    }

    return cursor;
  }

  private long writeVoidHelperEntry(borrow mut bytes output, long cursor, MinimalProgram program) {
    long instructionBase = 0;
    long helperCall = 0;
    while (helperCall < program.helperCallCount) limit MAX_ENTRY_HELPER_CALLS {
      cursor = writeUnary(output, cursor, OPCODE_CALL, 0);
      helperCall += 1;
      instructionBase += 1;
    }

    long localBase = 0;
    if (program.preReverseStatementCount == 1) {
      cursor = writeStatement(
        output,
        cursor,
        program.statementOpcodes[0],
        program.statementOperands[0],
        program.statementSecondaryOperands[0],
        0,
        instructionBase,
        -1
      );
      instructionBase += statementInstructionCount(program.statementOpcodes[0]);
      localBase = statementLocalCount(program.statementOpcodes[0]);
    }

    if (helperAt(program, 0).kind == HELPER_REVERSIBLE) {
      while (0 < helperCall) limit MAX_ENTRY_HELPER_CALLS {
        cursor = writeUnary(output, cursor, OPCODE_UNCALL, 0);
        helperCall -= 1;
        instructionBase += 1;
      }
    }

    long next = program.preReverseStatementCount;
    if (next < program.statementCount) {
      return writeStatement(
        output,
        cursor,
        program.statementOpcodes[next],
        program.statementOperands[next],
        program.statementSecondaryOperands[next],
        localBase,
        instructionBase,
        -1
      );
    }

    return cursor;
  }

  /// Writes the code section up to the entry halt.
  public long writeProgramCode(
    borrow mut bytes output,
    long cursor,
    MinimalProgram program,
    long helperLocalBase,
    boolean resultSlotProgram
  ) {
    long helper = 0;
    while (helper < program.helperCount) limit MAX_SCALAR_HELPERS {
      HelperBody body = helperAt(program, helper);
      long base = body.parameterCount;
      if (helper == 0) {
        base = helperLocalBase;
      }

      cursor = writeHelperBody(output, cursor, body, base, resultSlotProgram);
      helper += 1;
    }

    if (program.library) {
      return cursor;
    }

    if (resultSlotProgram) {
      return writeResultSlotEntrySequence(
        output,
        cursor,
        program.statementOpcodes,
        program.statementOperands,
        program.statementSecondaryOperands,
        program.statementCount
      );
    }

    long fallback = -1;
    if (program.helperCount == 1) {
      if (0 < program.helperCallCount) {
        return writeVoidHelperEntry(output, cursor, program);
      }

      fallback = 0;
    }

    return writeSequence(
      output,
      cursor,
      entryBody(program),
      0,
      false,
      0 < program.helperCount,
      fallback
    );
  }
}
