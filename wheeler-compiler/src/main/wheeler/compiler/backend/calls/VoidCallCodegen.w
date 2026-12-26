//! Encodes ordinary void calls with typed argument reborrows.

module wheeler.compiler.void_call_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.scalar_value_call_codegen;
import wheeler.compiler.void_call_kinds;
import wheeler.compiler.void_call_operands;

classical class VoidCallCodegen {
  /// Writes a resolved void call. The zero-argument form names only its callee.
  public long writeVoidCallStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long function,
    long firstType,
    long secondType,
    long thirdType,
    long fourthType,
    long fifthType,
    long sixthType,
    long seventhType
  ) {
    long arity = voidCallArity(opcode);
    if (arity < 0) {
      return -1;
    }

    assert(-1 < function);
    if (arity == 0) {
      return writeUnary(output, cursor, OPCODE_CALL, function);
    }

    long argument = 0;
    while (argument < arity) limit MAX_VOID_CALL_ARGUMENTS {
      long source = voidCallSource(opcode, operand, secondaryOperand, argument);
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + argument, source);
      argument += 1;
    }

    cursor = writeCallTransfers(
      output,
      cursor,
      localBase,
      arity,
      firstType,
      secondType,
      thirdType,
      fourthType,
      fifthType,
      sixthType,
      seventhType
    );
    return writeTernary(output, cursor, OPCODE_CALL_VOID, function, localBase + arity, arity);
  }
}
