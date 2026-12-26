//! Shares initializer binding and frame layout for signed and Boolean declarations.

module wheeler.compiler.closure.direct_scalar_declarations;

import wheeler.compiler.closure.direct_buffer_declarations;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectScalarDeclarations {
  private DirectScalarExtent rejected() {
    return new DirectScalarExtent(0, 0, 0, false);
  }

  private long declarationType(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long owner,
    long ordinal,
    long valueCount,
    borrow mut words values
  ) {
    if (token < 0) {
      return -1;
    }

    if (count - 5 < token) {
      return -1;
    }

    if (kinds[token + 1] != 1) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, token + 2, PUNCTUATION_ASSIGN) == false) {
      return -1;
    }

    // The destination enters scope after the initializer. Its operands
    // still resolve at the preceding ordinal.
    LoopBodyValue destination = resolveLoopBodyValue(
      source,
      starts[token + 1],
      lengths[token + 1],
      owner,
      ordinal + 1,
      valueCount,
      values
    );
    if (destination.valid == false) {
      return -1;
    }

    return directReturnType(sourceTokenCode(source, starts, lengths, token));
  }

  private DirectScalarExtent initializerCode(
    DirectScalarRelationProduct value,
    long declared,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    if (value.valid == false) {
      return rejected();
    }

    if (directRelationResultType(value.operation, value.leftType) != declared) {
      return rejected();
    }

    if (
      directScalarTypesValid(0, value.kind, value.operation, value.leftType, value.rightType)
        == false
    ) {
      return rejected();
    }

    if (scalarRelationValueWidth(value.kind) == 3) {
      return writeDirectScalarDeclaration(
        output,
        cursor,
        value.kind,
        value.leftLoadOpcode,
        value.rightLoadOpcode,
        base,
        value.left,
        value.leftType,
        value.operation,
        value.right,
        value.rightType,
        declared,
        value.immediate
      );
    }

    if (254 < base) {
      return rejected();
    }

    if (MAX_CODE_BYTES - 48 < cursor) {
      return rejected();
    }

    long load = OPCODE_LOCAL_CONST;
    if (value.kind == RESULT_RELATION_SOURCE) {
      load = value.leftLoadOpcode;
    }

    cursor = writeBinary(output, cursor, load, base, value.left);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, base);
    return new DirectScalarExtent(cursor, 2, 2, true);
  }

  private DirectScalarExtent scalar(
    DirectScalarRelationProduct value,
    long declared,
    long owner,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    long width = scalarRelationValueWidth(value.kind) + 1;
    if (MAX_STATEMENTS - width < first) {
      return rejected();
    }

    DirectScalarExtent code = initializerCode(value, declared, output, cursor, base);
    if (code.valid == false) {
      return rejected();
    }

    long end = appendDirectScalarTypes(value, declared, width, owner, base, types, first);
    assert(end == first + code.localCount);

    return code;
  }

  /// Emits one complete declaration into private statement storage. Keep
  /// buffer reads separate because their temporaries carry owner types.
  public DirectScalarExtent writeDirectDeclaration(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long moduleOwner,
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long valueCount,
    borrow mut words values,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    assert(bufferLength(types) == TYPE_ROWS);
    assert(bufferLength(output) == MAX_CODE_BYTES);
    assert(-1 < first);
    assert(-1 < cursor);
    assert(-1 < base);

    long declared = declarationType(
      source,
      token,
      count,
      kinds,
      starts,
      lengths,
      owner,
      ordinal,
      valueCount,
      values
    );
    if (declared < 0) {
      return rejected();
    }

    long start = token + 3;
    boolean buffer = punctuationAt(source, kinds, starts, start + 1, PUNCTUATION_OPEN_SQUARE);
    if (punctuationAt(source, kinds, starts, start + 1, PUNCTUATION_OPEN_PAREN)) {
      buffer = true;
    }

    if (buffer) {
      if (declared != TYPE_SIGNED) {
        return rejected();
      }

      if (MAX_STATEMENTS - 4 < first) {
        return rejected();
      }

      return writeBufferInitializer(
        source,
        start,
        count,
        kinds,
        starts,
        lengths,
        owner,
        ordinal,
        statementCount,
        statements,
        locals,
        physical,
        valueCount,
        values,
        types,
        first,
        output,
        cursor,
        base
      );
    }

    DirectScalarRelationProduct value = resolveDirectScalarValue(
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      globalCount,
      globalStart,
      globals,
      start,
      count,
      kinds,
      starts,
      lengths,
      moduleOwner,
      owner,
      ordinal,
      statementCount,
      statements,
      locals,
      physical,
      valueCount,
      values,
      symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      PUNCTUATION_SEMICOLON
    );
    return scalar(value, declared, owner, types, first, output, cursor, base);
  }
}
