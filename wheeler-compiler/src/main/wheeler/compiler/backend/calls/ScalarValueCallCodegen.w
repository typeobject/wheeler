//! Evaluates helper arguments and transfers them to the call window.

module wheeler.compiler.scalar_value_call_codegen;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.call_argument_sources;
import wheeler.compiler.call_arguments;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.one_argument_calls;
import wheeler.compiler.opcodes;
import wheeler.compiler.two_argument_call_kinds;
import wheeler.compiler.type_codes;
import wheeler.compiler.wide_local_calls;

classical class ScalarValueCallCodegen {
  /// Evaluated values precede a contiguous argument window. Only this second
  /// transfer reborrows storage, after all arguments have been evaluated.
  public long writeCallTransfers(
    borrow mut bytes output,
    long cursor,
    long base,
    long arity,
    long first,
    long second,
    long third,
    long fourth,
    long fifth,
    long sixth,
    long seventh
  ) {
    long argument = 0;
    while (argument < arity) limit MAX_WIDE_LOCAL_CALL_ARGUMENTS {
      long type = callSourceType(
        argument,
        first,
        second,
        third,
        fourth,
        fifth,
        sixth,
        seventh
      );
      long source = base + argument;
      cursor = writeBinary(output, cursor, callArgumentOpcode(type), source + arity, source);
      argument += 1;
    }

    return cursor;
  }

  /// A zero-argument call has no argument window. Its result still occupies
  /// the first free local in the caller.
  public long writeValueCall(
    borrow mut bytes output,
    long cursor,
    long function,
    long base,
    long arity
  ) {
    long arguments = 0;
    if (0 < arity) {
      arguments = base + arity;
    }

    return writeQuaternary(
      output,
      cursor,
      OPCODE_CALL_VALUE,
      function,
      arguments,
      arity,
      base + arity * 2
    );
  }

  private long evaluateArguments(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondary,
    long base,
    long arity
  ) {
    // Only the first two arities can carry literal arguments. Wider calls
    // share the same source decoder as signature checking.
    if (arity == 1) {
      return writeBinary(
        output,
        cursor,
        scalarLoad(oneArgumentCallNamed(opcode)),
        base,
        operand
      );
    }

    if (arity == 2) {
      long left = scalarLoad(twoArgumentCallFirstNamed(opcode));
      long right = scalarLoad(twoArgumentCallSecondNamed(opcode));
      cursor = writeBinary(output, cursor, left, base, operand);
      return writeBinary(output, cursor, right, base + 1, secondary);
    }

    long argument = 0;
    while (argument < arity) limit MAX_WIDE_LOCAL_CALL_ARGUMENTS {
      long source = wideLocalCallSource(opcode, operand, secondary, argument);
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + argument, source);
      argument += 1;
    }

    return cursor;
  }

  /// Writes a helper call that initializes a local, or reports another statement.
  public long writeScalarValueCallStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long callFunction,
    long firstSourceType,
    long secondSourceType,
    long thirdSourceType,
    long fourthSourceType,
    long fifthSourceType,
    long sixthSourceType,
    long seventhSourceType
  ) {
    long arity = scalarCallArity(opcode);
    if (arity < 0) {
      return -1;
    }

    cursor = evaluateArguments(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase,
      arity
    );
    cursor = writeCallTransfers(
      output,
      cursor,
      localBase,
      arity,
      firstSourceType,
      secondSourceType,
      thirdSourceType,
      fourthSourceType,
      fifthSourceType,
      sixthSourceType,
      seventhSourceType
    );
    cursor = writeValueCall(output, cursor, callFunction, localBase, arity);

    long result = localBase + arity * 2;
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, result + 1, result);
  }

  /// Entry calls without declared sources use signed argument types.
  public long writeSignedScalarValueCallStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long secondaryOperand,
    long localBase,
    long callFunction
  ) {
    return writeScalarValueCallStatement(
      output,
      cursor,
      opcode,
      operand,
      secondaryOperand,
      localBase,
      callFunction,
      TYPE_SIGNED,
      TYPE_SIGNED,
      TYPE_SIGNED,
      TYPE_SIGNED,
      TYPE_SIGNED,
      TYPE_SIGNED,
      TYPE_SIGNED
    );
  }
}
