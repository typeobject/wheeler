//! Emits a scalar predicate and the one return it guards.

module wheeler.compiler.closure.direct_conditional_return_products;

import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.guarded_returns;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.type_codes;

classical class DirectConditionalReturnProducts {
  private const long JUMP_BYTES = ENCODING_INSTRUCTION_HEADER_BYTES + ENCODING_WIDTH_U64;
  private const long MAX_INSTRUCTIONS = 32768;

  /// Reports one complete root conditional and its consumed child statement.
  public record DirectConditionalReturnProduct(
    long next,
    long childStatement,
    long instructionCount,
    long typeCount,
    long resultType,
    long failureCode,
    boolean valid
  ) {}

  private DirectConditionalReturnProduct invalid(long failureCode) {
    return new DirectConditionalReturnProduct(0, 0, 0, 0, 0, failureCode, false);
  }

  private DirectScalarExtent measure(
    DirectScalarRelationProduct value,
    long cursor,
    long opcode,
    long target,
    long base
  ) {
    return measureDirectScalarDestination(
      cursor,
      opcode,
      target,
      value.kind,
      value.leftLoadOpcode,
      value.rightLoadOpcode,
      base,
      value.left,
      value.operation,
      value.right
    );
  }

  private long emit(
    DirectScalarRelationProduct value,
    borrow mut bytes output,
    long cursor,
    long opcode,
    long target,
    long base
  ) {
    DirectScalarExtent written = writeDirectScalarDestination(
      output,
      cursor,
      opcode,
      target,
      value.kind,
      value.leftLoadOpcode,
      value.rightLoadOpcode,
      base,
      value.left,
      value.operation,
      value.right,
      value.immediate
    );
    assert(written.valid);
    return written.next;
  }

  private long resultType(DirectScalarRelationProduct value) {
    if (value.valid == false) {
      return -1;
    }

    if (
      directScalarTypesValid(0, value.kind, value.operation, value.leftType, value.rightType)
        == false
    ) {
      return -1;
    }

    return directRelationResultType(value.operation, value.leftType);
  }

  // A predicate and a return each end with one instruction after the
  // scalar loads and operation. The final jump is part of the canonical
  // one-arm layout even when its preceding instruction returns.
  private DirectConditionalReturnProduct writeGuard(
    DirectScalarRelationProduct condition,
    DirectScalarRelationProduct value,
    long owner,
    long parent,
    long child,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long instructionStart
  ) {
    if (resultType(condition) != TYPE_BOOLEAN) {
      return invalid(7);
    }

    long type = resultType(value);
    if (type < 0) {
      return invalid(36);
    }

    long guardWidth = scalarRelationValueWidth(condition.kind);
    long resultWidth = scalarRelationValueWidth(value.kind);
    if (
      guardedFrameValid(parent, child, guardWidth, resultWidth, locals, physical) == false
    ) {
      return invalid(25);
    }

    long width = guardWidth + resultWidth;
    if (MAX_STATEMENTS - width < first) {
      return invalid(27);
    }

    if (instructionStart < 0) {
      return invalid(28);
    }

    long instructions = width + 3;
    if (MAX_INSTRUCTIONS - instructions - 1 < instructionStart) {
      return invalid(29);
    }

    // Both branches target the next statement in this callable. Check
    // both instruction runs and the jump before writing the predicate.
    long target = instructionStart + instructions;
    long base = physical[parent];
    long childBase = physical[child];
    DirectScalarExtent test = measure(condition, cursor, OPCODE_JUMP_IF_ZERO, target, base);
    if (test.valid == false) {
      return invalid(30);
    }

    DirectScalarExtent result = measure(value, test.next, OPCODE_RETURN_VALUE, 0, childBase);
    if (result.valid == false) {
      return invalid(38);
    }

    if (MAX_CODE_BYTES - JUMP_BYTES < result.next) {
      return invalid(30);
    }

    long next = emit(condition, output, cursor, OPCODE_JUMP_IF_ZERO, target, base);
    next = emit(value, output, next, OPCODE_RETURN_VALUE, 0, childBase);
    next = writeUnary(output, next, OPCODE_JUMP, target);
    assert(next == result.next + JUMP_BYTES);

    long end = appendDirectScalarTypes(
      condition,
      TYPE_BOOLEAN,
      guardWidth,
      owner,
      base,
      types,
      first
    );
    end = appendDirectScalarTypes(value, type, resultWidth, owner, childBase, types, end);
    return new DirectConditionalReturnProduct(next, child, instructions, end, type, 0, true);
  }

  /// Resolve the predicate at the parent ordinal and the result at its
  /// own ordinal. Neither pass may read beyond its closing token.
  public DirectConditionalReturnProduct writeDirectConditionalReturn(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long token,
    long tokenCount,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long moduleOwner,
    long owner,
    long ordinal,
    long statement,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words statementLocalRows,
    borrow mut words statementPhysicalStarts,
    long valueCount,
    borrow mut words valueRows,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words typeRows,
    long typeCount,
    borrow mut bytes output,
    long cursor,
    long instructionStart
  ) {
    assert(bufferLength(typeRows) == TYPE_ROWS);
    assert(-1 < typeCount);
    assert(bufferLength(output) == MAX_CODE_BYTES);

    GuardedReturn guard = guardedReturn(
      source,
      token,
      tokenCount,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      owner,
      statement,
      statementCount,
      statementRows
    );
    if (guard.child < 0) {
      return invalid(17);
    }

    long start = token + 2;
    long end = guard.close;
    long terminator = PUNCTUATION_CLOSE_PAREN;
    SourceReversibleResultRelation syntax = sourceScalarRelation(
      source,
      start,
      end + 1,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      terminator
    );
    if (syntax.endToken != end) {
      return invalid(15);
    }

    DirectScalarRelationProduct condition = new DirectScalarRelationProduct(
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      false
    );
    DirectScalarRelationProduct value = condition;
    long side = 0;
    while (side < 2) limit 2 {
      value = resolveDirectScalarValue(
        source,
        constantNames,
        constants,
        symbolNames,
        globalNames,
        globalCount,
        globalProductStart,
        globals,
        start,
        end + 1,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        moduleOwner,
        owner,
        ordinal,
        statementCount,
        statementRows,
        statementLocalRows,
        statementPhysicalStarts,
        valueCount,
        valueRows,
        symbolCount,
        symbolOwners,
        symbolStarts,
        symbolLengths,
        symbolTypes,
        symbolValues,
        symbolResolved,
        terminator
      );
      if (value.valid == false) {
        return invalid(21);
      }

      if (side == 0) {
        condition = value;
        ordinal = statementRows[LOOP_STATEMENT_ORDINAL_ROW + guard.child];
        start = guard.result;
        end = guard.semicolon;
        terminator = PUNCTUATION_SEMICOLON;
      }

      side += 1;
    }

    return writeGuard(
      condition,
      value,
      owner,
      statement,
      guard.child,
      statementLocalRows,
      statementPhysicalStarts,
      typeRows,
      typeCount,
      output,
      cursor,
      instructionStart
    );
  }
}
