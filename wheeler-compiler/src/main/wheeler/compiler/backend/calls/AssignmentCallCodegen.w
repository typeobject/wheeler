//! Encodes typed helper calls assigned into existing signed locals or class state.

module wheeler.compiler.assignment_call_codegen;

import wheeler.compiler.assignment_call_arities;
import wheeler.compiler.assignment_call_identities;
import wheeler.compiler.assignment_call_kinds;
import wheeler.compiler.assignment_call_operands;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.scalar_value_call_codegen;

classical class AssignmentCallCodegen {
  /// Writes one resolved call assignment, or reports no matching identity.
  public long writeAssignmentCallStatement(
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
    if (assignmentCallStatement(opcode) == false) {
      return -1;
    }

    long arity = assignmentCallArity(opcode);
    if (arity < 0) {
      return -1;
    }

    long argument = 0;
    while (argument < arity) limit MAX_ASSIGNMENT_CALL_ARGUMENTS {
      long source = assignmentCallSource(opcode, operand, secondaryOperand, argument);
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
    cursor = writeValueCall(output, cursor, function, localBase, arity);

    long result = localBase + arity * 2;
    long store = OPCODE_LOCAL_MOVE;
    if (globalAssignmentCallStatement(opcode)) {
      store = OPCODE_LOCAL_STORE_GLOBAL;
    }

    return writeBinary(output, cursor, store, assignmentCallTarget(opcode), result);
  }
}
