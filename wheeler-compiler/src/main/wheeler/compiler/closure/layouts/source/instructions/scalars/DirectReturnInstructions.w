//! Emits ordinary scalar returns and reversible result slots.

module wheeler.compiler.closure.direct_return_instructions;

import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.result_slot_codegen;

classical class DirectReturnInstructions {
  private const long MAX_FRAME_LOCALS = 256;
  private const long RESULT_INSTRUCTIONS = 2;

  private DirectScalarExtent rejected() {
    return new DirectScalarExtent(0, 0, 0, false);
  }

  private boolean local(long id) {
    if (id < 0) {
      return false;
    }

    return id < MAX_FRAME_LOCALS;
  }

  // An inverse can reconstruct a result from a literal or a preserved
  // parameter. A global load would read the state at the time of reversal.
  private long fillOpcode(DirectScalarRelationProduct value) {
    if (value.leftLoadOpcode != OPCODE_LOCAL_MOVE) {
      return -1;
    }

    if (value.rightLoadOpcode != OPCODE_LOCAL_MOVE) {
      return -1;
    }

    boolean constant = value.kind == RESULT_RELATION_LITERAL;
    if (value.kind == RESULT_RELATION_CONSTANT) {
      constant = true;
    }

    if (constant) {
      if (value.leftType == TOKEN_BOOLEAN) {
        if (value.left != 0) {
          if (value.left != 1) {
            return -1;
          }
        }
      }

      return OPCODE_RESULT_FILL_CONSTANT;
    }

    if (local(value.left) == false) {
      return -1;
    }

    if (value.kind == RESULT_RELATION_SOURCE) {
      return OPCODE_RESULT_FILL_SOURCE;
    }

    if (value.kind == RESULT_RELATION_BINARY) {
      return OPCODE_RESULT_FILL_BINARY;
    }

    if (value.kind == RESULT_RELATION_BINARY_SOURCES) {
      if (local(value.right)) {
        return OPCODE_RESULT_FILL_BINARY_SOURCES;
      }
    }

    return -1;
  }

  private long writeFill(
    borrow mut bytes output,
    long cursor,
    long destination,
    long opcode,
    DirectScalarRelationProduct value
  ) {
    if (opcode == OPCODE_RESULT_FILL_CONSTANT) {
      return writeResultSlotBody(output, cursor, destination, value.left);
    }

    if (opcode == OPCODE_RESULT_FILL_SOURCE) {
      return writeResultSlotSourceBody(output, cursor, destination, value.left);
    }

    if (opcode == OPCODE_RESULT_FILL_BINARY) {
      return writeResultSlotBinaryBody(
        output,
        cursor,
        destination,
        value.left,
        value.operation,
        value.immediate
      );
    }

    return writeResultSlotBinarySourcesBody(
      output,
      cursor,
      destination,
      value.left,
      value.operation,
      value.right
    );
  }

  /// Measure both slot instructions before writing either one. The ordinary
  /// writer measures its own operand copies and return in the same way.
  public DirectScalarExtent writeDirectReturnInstructions(
    DirectScalarRelationProduct relation,
    long effect,
    borrow mut bytes output,
    long cursor,
    long destination
  ) {
    assert(bufferLength(output) == MAX_CODE_BYTES);
    assert(-1 < effect);
    assert(effect < DIRECT_FUNCTIONS + 1);
    if (relation.valid == false) {
      return rejected();
    }

    if (
      directScalarTypesValid(
        effect,
        relation.kind,
        relation.operation,
        relation.leftType,
        relation.rightType
      ) == false
    ) {
      return rejected();
    }

    if (effect == 0) {
      return writeDirectScalarDestination(
        output,
        cursor,
        OPCODE_RETURN_VALUE,
        0,
        relation.kind,
        relation.leftLoadOpcode,
        relation.rightLoadOpcode,
        destination,
        relation.left,
        relation.operation,
        relation.right,
        relation.immediate
      );
    }

    if (local(destination) == false) {
      return rejected();
    }

    long opcode = fillOpcode(relation);
    if (opcode < 0) {
      return rejected();
    }

    long operands = expectedOperandCount(opcode) + expectedOperandCount(OPCODE_RETURN_RESULT_SLOT);
    long length = RESULT_INSTRUCTIONS * ENCODING_INSTRUCTION_HEADER_BYTES + operands
      * ENCODING_WIDTH_U64;
    if (cursor < 0) {
      return rejected();
    }

    if (MAX_CODE_BYTES - length < cursor) {
      return rejected();
    }

    long next = writeFill(output, cursor, destination, opcode, relation);
    assert(next == cursor + length);
    return new DirectScalarExtent(next, RESULT_INSTRUCTIONS, 1, true);
  }
}
