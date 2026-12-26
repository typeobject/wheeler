//! Emits bounded scalar relations from exact source products.

module wheeler.compiler.closure.direct_scalar_encoding;

import wheeler.compiler.backend_scalar_encoding;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.constant_product_schema;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_identifier_ranges;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectScalarEncoding {
  private const long MAX_CODE_BYTES = 262144;
  private const long U64 = ENCODING_WIDTH_U64;
  private const long MAX_FRAME_LOCALS = 256;
  private const long SOURCE_LOAD_BYTES = ENCODING_INSTRUCTION_HEADER_BYTES + INSTRUCTION_FORM_BINARY
    * U64;
  private const long RESULT_OPERATION_BYTES = ENCODING_INSTRUCTION_HEADER_BYTES
    + INSTRUCTION_FORM_TERNARY * U64;
  private const long RETURN_BYTES = ENCODING_INSTRUCTION_HEADER_BYTES + INSTRUCTION_FORM_UNARY
    * U64;
  private const long BINARY_VALUE_BYTES = SOURCE_LOAD_BYTES * 2 + RESULT_OPERATION_BYTES;
  private const long BINARY_DECLARATION_BYTES = BINARY_VALUE_BYTES + SOURCE_LOAD_BYTES;

  /// Keeps the declared type even when a Boolean and a long have equal bits.
  public record DirectReturnConstant(long value, long sourceType, boolean found, boolean valid) {}

  /// Reports the exact code, instruction, and local extent of one scalar relation.
  public record DirectScalarExtent(
    long next,
    long instructionCount,
    long localCount,
    boolean valid
  ) {}

  private boolean scalarLoadValid(long opcode, long operand) {
    if (operand < 0) {
      return false;
    }

    if (opcode == OPCODE_LOCAL_MOVE) {
      return operand < MAX_FRAME_LOCALS;
    }

    if (opcode == OPCODE_LOCAL_LOAD_GLOBAL) {
      return operand < MAX_SOURCE_GLOBALS;
    }

    return false;
  }

  private boolean comparisonOperation(long operation) {
    if (operation == OPCODE_LOCAL_EQ) {
      return true;
    }

    return operation == OPCODE_LOCAL_LT;
  }

  private boolean returnOperation(long operation) {
    if (comparisonOperation(operation)) {
      return true;
    }

    if (operation == OPCODE_LOCAL_ADD) {
      return true;
    }

    if (operation == OPCODE_LOCAL_SUB) {
      return true;
    }

    if (operation == OPCODE_LOCAL_MUL) {
      return true;
    }

    if (operation == OPCODE_LOCAL_DIV) {
      return true;
    }

    if (operation == OPCODE_LOCAL_MOD) {
      return true;
    }

    if (operation == OPCODE_LOCAL_XOR) {
      return true;
    }

    return operation == OPCODE_LOCAL_AND;
  }

  private boolean materializedReturn(long kind) {
    if (kind == RESULT_RELATION_CONSTANT) {
      return true;
    }

    return kind == RESULT_RELATION_LITERAL;
  }

  /// Resolves one constant against its packed name bytes, not a source-use coordinate.
  public DirectReturnConstant resolveDirectReturnConstant(
    borrow utf8 source,
    borrow byteview symbolNames,
    long moduleOwner,
    long tokenStart,
    long tokenLength,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved
  ) {
    assert(-1 < moduleOwner);
    assert(-1 < tokenStart);
    assert(0 < tokenLength);
    assert(tokenLength < 257);
    assert(-1 < symbolCount);
    assert(symbolCount < 16385);
    assert(bufferLength(symbolOwners) == 16384);
    assert(bufferLength(symbolStarts) == 16384);
    assert(bufferLength(symbolLengths) == 16384);
    assert(bufferLength(symbolTypes) == 16384);
    assert(bufferLength(symbolValues) == 16384);
    assert(bufferLength(symbolResolved) == 16384);

    long matches = 0;
    long selected = 0;
    long type = TOKEN_LONG;
    boolean valid = true;
    long symbol = 0;
    while (symbol < symbolCount) limit 16384 {
      if (symbolOwners[symbol] == moduleOwner) {
        if (
          matchesSourceIdentifier(
            source,
            tokenStart,
            tokenLength,
            symbolNames,
            symbolStarts[symbol],
            symbolLengths[symbol]
          )
        ) {
          matches += 1;
          selected = symbolValues[symbol];
          if (symbolResolved[symbol] != 1) {
            valid = false;
          }

          if (symbolTypes[symbol] == CONSTANT_BOOLEAN) {
            type = TOKEN_BOOLEAN;
            if (selected != 0) {
              if (selected != 1) {
                valid = false;
              }
            }
          } else {
            if (symbolTypes[symbol] != CONSTANT_SIGNED) {
              valid = false;
            }
          }
        }
      }

      symbol += 1;
    }

    if (matches == 0) {
      return new DirectReturnConstant(0, 0, false, true);
    }

    if (matches != 1) {
      valid = false;
    }

    return new DirectReturnConstant(selected, type, true, valid);
  }

  /// Maps one source scalar to its canonical local type.
  public long directReturnType(long sourceType) {
    if (sourceType == TOKEN_LONG) {
      return TYPE_SIGNED;
    }

    if (sourceType == TOKEN_BOOLEAN) {
      return TYPE_BOOLEAN;
    }

    return -1;
  }

  /// Returns one relation result type from its operand type and operation.
  public long directRelationResultType(long operation, long leftType) {
    if (comparisonOperation(operation)) {
      return TYPE_BOOLEAN;
    }

    return directReturnType(leftType);
  }

  /// Checks operand types before an ordinary scalar destination or reversible result emits.
  public boolean directScalarTypesValid(
    long reversibleCallableCount,
    long kind,
    long operation,
    long leftType,
    long rightType
  ) {
    if (leftType != TOKEN_LONG) {
      if (leftType != TOKEN_BOOLEAN) {
        return false;
      }
    }

    if (kind == RESULT_RELATION_SOURCE) {
      return true;
    }

    if (materializedReturn(kind)) {
      return operation == 0;
    }

    if (kind == RESULT_RELATION_LEFT_LITERAL) {
      if (reversibleCallableCount != 0) {
        return false;
      }

      if (leftType != TOKEN_LONG) {
        return false;
      }

      if (rightType != TOKEN_LONG) {
        return false;
      }

      return comparisonOperation(operation);
    }

    if (returnOperation(operation) == false) {
      return false;
    }

    if (kind != RESULT_RELATION_BINARY) {
      if (kind != RESULT_RELATION_BINARY_SOURCES) {
        return false;
      }
    }

    if (rightType != leftType) {
      return false;
    }

    // Immediate and named operands follow the same type rules. Only
    // signed arithmetic can fill a reversible binary result slot.
    if (0 < reversibleCallableCount) {
      if (comparisonOperation(operation)) {
        return false;
      }

      return leftType == TOKEN_LONG;
    }

    if (leftType == TOKEN_BOOLEAN) {
      if (operation == OPCODE_LOCAL_EQ) {
        return true;
      }

      return operation == OPCODE_LOCAL_XOR;
    }

    return true;
  }

  /// Writes one binary relation followed by its named destination move.
  public DirectScalarExtent writeDirectScalarDeclaration(
    borrow mut bytes output,
    long cursor,
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long localBase,
    long left,
    long leftType,
    long operation,
    long right,
    long rightType,
    long resultType,
    long immediate
  ) {
    assert(bufferLength(output) == MAX_CODE_BYTES);
    if (kind != RESULT_RELATION_BINARY) {
      if (kind != RESULT_RELATION_BINARY_SOURCES) {
        return rejected();
      }
    }

    if (
      validInputs(kind, leftLoadOpcode, rightLoadOpcode, left, operation, right) == false
    ) {
      return rejected();
    }

    if (cursor < 0) {
      return rejected();
    }

    if (directRelationResultType(operation, leftType) != resultType) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    if (directScalarTypesValid(0, kind, operation, leftType, rightType) == false) {
      return rejected();
    }

    if (localBase < 0) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    if (252 < localBase) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    if (MAX_CODE_BYTES - BINARY_DECLARATION_BYTES < cursor) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    DirectScalarExtent resultPlan = new DirectScalarExtent(
      cursor + BINARY_DECLARATION_BYTES,
      4,
      4,
      true
    );
    if (kind == RESULT_RELATION_BINARY) {
      rightLoadOpcode = OPCODE_LOCAL_CONST;
      right = immediate;
    }

    long next = writeScalarPair(
      output,
      cursor,
      localBase,
      leftLoadOpcode,
      left,
      rightLoadOpcode,
      right,
      operation
    );
    next = writeBinary(output, next, OPCODE_LOCAL_MOVE, localBase + 3, localBase + 2);
    assert(next == resultPlan.next);
    return resultPlan;
  }

  private boolean update(long opcode) {
    if (opcode == OPCODE_LOCAL_ADD) {
      return true;
    }

    if (opcode == OPCODE_LOCAL_SUB) {
      return true;
    }

    return opcode == OPCODE_LOCAL_XOR;
  }

  private DirectScalarExtent rejected() {
    return new DirectScalarExtent(0, 0, 0, false);
  }

  private boolean validInputs(
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long left,
    long operation,
    long right
  ) {
    if (kind == RESULT_RELATION_LEFT_LITERAL) {
      if (left != 0) {
        return false;
      }

      if (leftLoadOpcode != OPCODE_LOCAL_MOVE) {
        return false;
      }
    } else {
      if (materializedReturn(kind)) {
        if (leftLoadOpcode != OPCODE_LOCAL_MOVE) {
          return false;
        }
      } else {
        if (scalarLoadValid(leftLoadOpcode, left) == false) {
          return false;
        }
      }
    }

    boolean namedRight = kind == RESULT_RELATION_BINARY_SOURCES;
    if (kind == RESULT_RELATION_LEFT_LITERAL) {
      namedRight = true;
    }

    if (namedRight) {
      if (scalarLoadValid(rightLoadOpcode, right) == false) {
        return false;
      }
    } else {
      if (rightLoadOpcode != OPCODE_LOCAL_MOVE) {
        return false;
      }
    }

    if (scalarRelationValueWidth(kind) == 3) {
      return returnOperation(operation);
    }

    return scalarRelationValueWidth(kind) == 1;
  }

  /// Preflights the complete scalar operand and destination window without publishing bytes.
  public DirectScalarExtent measureDirectScalarDestination(
    long cursor,
    long destinationOpcode,
    long destinationOperand,
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long destination,
    long left,
    long operation,
    long right
  ) {
    if (cursor < 0) {
      return rejected();
    }

    if (destination < 0) {
      return rejected();
    }

    if (
      validInputs(kind, leftLoadOpcode, rightLoadOpcode, left, operation, right) == false
    ) {
      return rejected();
    }

    // A single operand takes one load. A binary expression takes two
    // loads and an operation. Both leave their value in the last local.
    long locals = scalarRelationValueWidth(kind);
    long instructions = locals + 1;
    long length = SOURCE_LOAD_BYTES;
    if (locals == 3) {
      length = BINARY_VALUE_BYTES;
    }

    boolean store = destinationOpcode == OPCODE_LOCAL_STORE_GLOBAL;
    if (update(destinationOpcode)) {
      store = true;
      locals += 1;
      instructions += 2;
      length += SOURCE_LOAD_BYTES + RESULT_OPERATION_BYTES;
    }

    if (destinationOpcode == OPCODE_JUMP_IF_ZERO) {
      if (destinationOperand < 0) {
        return rejected();
      }

      if (32767 < destinationOperand) {
        return rejected();
      }

      length += SOURCE_LOAD_BYTES;
    } else {
      if (store) {
        if (destinationOperand < 0) {
          return rejected();
        }

        if (MAX_SOURCE_GLOBALS - 1 < destinationOperand) {
          return rejected();
        }

        length += SOURCE_LOAD_BYTES;
      } else {
        if (destinationOpcode != OPCODE_RETURN_VALUE) {
          if (destinationOpcode != OPCODE_EXPECT_TRUE) {
            return rejected();
          }
        }

        if (destinationOperand != 0) {
          return rejected();
        }

        length += RETURN_BYTES;
      }
    }

    if (MAX_FRAME_LOCALS - locals < destination) {
      return rejected();
    }

    if (MAX_CODE_BYTES - length < cursor) {
      return rejected();
    }

    return new DirectScalarExtent(cursor + length, instructions, locals, true);
  }

  // Keep operand order independent of the destination. A relation leaves
  // its result in the last temporary, even when one side is a literal.
  private long writeValue(
    borrow mut bytes output,
    long cursor,
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long destination,
    long left,
    long operation,
    long right,
    long immediate
  ) {
    if (materializedReturn(kind)) {
      leftLoadOpcode = OPCODE_LOCAL_CONST;
    }

    if (kind == RESULT_RELATION_LEFT_LITERAL) {
      leftLoadOpcode = OPCODE_LOCAL_CONST;
      left = immediate;
    }

    if (kind == RESULT_RELATION_BINARY) {
      rightLoadOpcode = OPCODE_LOCAL_CONST;
      right = immediate;
    }

    if (scalarRelationValueWidth(kind) == 1) {
      return writeBinary(output, cursor, leftLoadOpcode, destination, left);
    }

    return writeScalarPair(
      output,
      cursor,
      destination,
      leftLoadOpcode,
      left,
      rightLoadOpcode,
      right,
      operation
    );
  }

  /// An assignment reuses an earlier slot. Check the complete expression
  /// and the final move or update before writing the first operand.
  public DirectScalarExtent writeDirectLocalAssignment(
    borrow mut bytes output,
    long cursor,
    long target,
    long opcode,
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long base,
    long left,
    long operation,
    long right,
    long immediate
  ) {
    assert(bufferLength(output) == MAX_CODE_BYTES);
    if (cursor < 0) {
      return rejected();
    }

    if (target < 0) {
      return rejected();
    }

    if (base < 1) {
      return rejected();
    }

    if (base - 1 < target) {
      return rejected();
    }

    if (
      validInputs(kind, leftLoadOpcode, rightLoadOpcode, left, operation, right) == false
    ) {
      return rejected();
    }

    long width = scalarRelationValueWidth(kind);
    if (MAX_FRAME_LOCALS - width < base) {
      return rejected();
    }

    long length = SOURCE_LOAD_BYTES;
    if (width == 3) {
      length = BINARY_VALUE_BYTES;
    }

    if (opcode == OPCODE_LOCAL_MOVE) {
      length += SOURCE_LOAD_BYTES;
    } else {
      if (update(opcode) == false) {
        return rejected();
      }

      length += RESULT_OPERATION_BYTES;
    }

    if (MAX_CODE_BYTES - length < cursor) {
      return rejected();
    }

    long next = writeValue(
      output,
      cursor,
      kind,
      leftLoadOpcode,
      rightLoadOpcode,
      base,
      left,
      operation,
      right,
      immediate
    );
    long value = base + width - 1;
    if (opcode == OPCODE_LOCAL_MOVE) {
      next = writeBinary(output, next, opcode, target, value);
    } else {
      next = writeTernary(output, next, opcode, target, target, value);
    }

    assert(next == cursor + length);
    return new DirectScalarExtent(next, width + 1, width, true);
  }

  /// Writes the operand run and its return, branch, store or assertion.
  public DirectScalarExtent writeDirectScalarDestination(
    borrow mut bytes output,
    long cursor,
    long destinationOpcode,
    long destinationOperand,
    long kind,
    long leftLoadOpcode,
    long rightLoadOpcode,
    long destination,
    long left,
    long operation,
    long right,
    long immediate
  ) {
    assert(bufferLength(output) == MAX_CODE_BYTES);
    DirectScalarExtent resultPlan = measureDirectScalarDestination(
      cursor,
      destinationOpcode,
      destinationOperand,
      kind,
      leftLoadOpcode,
      rightLoadOpcode,
      destination,
      left,
      operation,
      right
    );
    if (resultPlan.valid == false) {
      return resultPlan;
    }

    cursor = writeValue(
      output,
      cursor,
      kind,
      leftLoadOpcode,
      rightLoadOpcode,
      destination,
      left,
      operation,
      right,
      immediate
    );
    long value = destination + scalarRelationValueWidth(kind) - 1;

    boolean unary = destinationOpcode == OPCODE_RETURN_VALUE;
    if (destinationOpcode == OPCODE_EXPECT_TRUE) {
      unary = true;
    }

    if (unary) {
      cursor = writeUnary(output, cursor, destinationOpcode, value);
    } else {
      if (destinationOpcode == OPCODE_JUMP_IF_ZERO) {
        cursor = writeBinary(output, cursor, destinationOpcode, value, destinationOperand);
      } else {
        cursor = writeScalarStore(output, cursor, destinationOperand, value, destinationOpcode);
      }
    }

    assert(cursor == resultPlan.next);
    return resultPlan;
  }
}
