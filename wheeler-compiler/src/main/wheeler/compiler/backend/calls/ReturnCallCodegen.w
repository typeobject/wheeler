//! Emits bounded final scalar-result forwarding without an arity staircase.

module wheeler.compiler.return_call_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_return_call_kinds;
import wheeler.compiler.scalar_value_call_codegen;
import wheeler.compiler.wide_return_sources;

classical class ReturnCallCodegen {
  private long callSource(long opcode, long operand, long secondaryOperand, long index) {
    if (4 < returnHelperCallArity(opcode)) {
      if (index == 0) {
        return wideReturnFirstSource(operand);
      }

      if (index == 1) {
        return wideReturnSecondSource(operand);
      }

      if (index == 2) {
        return wideReturnThirdSource(operand);
      }

      if (index == 3) {
        return wideReturnFourthSource(operand);
      }

      if (index == 4) {
        return wideReturnFifthSource(secondaryOperand);
      }

      if (index == 5) {
        return wideReturnSixthSource(secondaryOperand);
      }

      return wideReturnSeventhSource(secondaryOperand);
    }

    if (index == 0) {
      long source = returnHelperCallFirstSource(opcode);
      if (returnHelperCallArity(opcode) == 2) {
        source -= RETURN_HELPER_CALL_TWO_SOURCE_OFFSET;
      }

      return source;
    }

    if (index == 1) {
      return returnHelperCallSecondSource(opcode);
    }

    if (index == 2) {
      return returnHelperCallThirdSource(opcode);
    }

    return returnHelperCallFourthSource(opcode);
  }

  /// Writes one zero- through seven-argument final helper call, or reports another owner.
  public long writeReturnCall(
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
    long arity = returnHelperCallArity(opcode);
    if (arity < 0) {
      return -1;
    }

    assert(-1 < callFunction);
    long argument = 0;
    while (argument < arity) limit MAX_FORWARDED_SCALAR_ARGUMENTS {
      long source = callSource(opcode, operand, secondaryOperand, argument);
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, localBase + argument, source);
      argument += 1;
    }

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
    return writeUnary(output, cursor, OPCODE_RETURN_VALUE, localBase + arity * 2);
  }
}
