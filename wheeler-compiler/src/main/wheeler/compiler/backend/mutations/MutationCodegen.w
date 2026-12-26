//! Encodes resolved scalar local assignments and checked updates.

module wheeler.compiler.mutation_codegen;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_local_assignments;
import wheeler.compiler.resolved_local_updates;
import wheeler.compiler.resolved_statements;

classical class MutationCodegen {
  /// Writes one resolved local mutation, or reports no matching identity.
  public long writeMutationStatement(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long operand,
    long localBase
  ) {
    if (resolvedLocalAssignment(opcode)) {
      long rightOpcode = OPCODE_LOCAL_CONST;
      if (resolvedLocalAssignmentNamed(opcode)) {
        rightOpcode = OPCODE_LOCAL_MOVE;
      }

      cursor = writeBinary(output, cursor, rightOpcode, localBase, operand);
      return writeBinary(
        output,
        cursor,
        OPCODE_LOCAL_MOVE,
        resolvedLocalAssignmentTarget(opcode),
        localBase
      );
    }

    if (resolvedLocalUpdate(opcode)) {
      long target = resolvedLocalUpdateTarget(opcode);
      long updateRightOpcode = OPCODE_LOCAL_CONST;
      if (resolvedLocalUpdateNamed(opcode)) {
        updateRightOpcode = OPCODE_LOCAL_MOVE;
      }

      cursor = writeBinary(output, cursor, updateRightOpcode, localBase, operand);
      long updateOpcode = OPCODE_LOCAL_ADD;
      if (STATEMENT_LOCAL_UPDATE_SUB_LITERAL_BASE - 1 < opcode) {
        if (opcode < STATEMENT_LOCAL_UPDATE_XOR_LITERAL_BASE) {
          updateOpcode = OPCODE_LOCAL_SUB;
        }
      }

      if (STATEMENT_LOCAL_UPDATE_XOR_LITERAL_BASE - 1 < opcode) {
        updateOpcode = OPCODE_LOCAL_XOR;
      }

      return writeTernary(output, cursor, updateOpcode, target, target, localBase);
    }

    return -1;
  }
}
