//! Resolves scalar assignment targets before choosing a local or global write.

module wheeler.compiler.closure.direct_scalar_stores;

import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_locations;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.type_codes;

classical class DirectScalarStores {
  /// Bind the destination independently of the expression. A compound
  /// update reads the old value only after evaluating the right side.
  public DirectScalarExtent writeDirectStore(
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
    borrow mut words types,
    long firstType,
    borrow mut bytes output,
    long cursor,
    long localBase
  ) {
    long operation = sourceStoreOperation(source, token, tokenCount, tokenKinds, tokenStarts);
    if (operation < 0) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    DirectScalarLocation destination = resolveDirectScalarLocation(
      source,
      tokenStarts[token],
      tokenLengths[token],
      globalNames,
      globalCount,
      globalProductStart,
      globals,
      owner,
      ordinal,
      statementCount,
      statementRows,
      statementLocalRows,
      statementPhysicalStarts,
      valueCount,
      valueRows,
      tokenCount,
      tokenStarts,
      tokenLengths
    );
    if (destination.valid == false) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    long first = token + 2;
    if (operation != OPCODE_LOCAL_STORE_GLOBAL) {
      first += 1;
    }

    DirectScalarRelationProduct value = resolveDirectScalarValue(
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      globalCount,
      globalProductStart,
      globals,
      first,
      tokenCount,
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
      PUNCTUATION_SEMICOLON
    );
    return writeStore(
      output,
      cursor,
      localBase,
      operation,
      destination,
      value,
      owner,
      types,
      firstType
    );
  }

  private DirectScalarExtent writeStore(
    borrow mut bytes output,
    long cursor,
    long localBase,
    long operation,
    DirectScalarLocation destination,
    DirectScalarRelationProduct value,
    long owner,
    borrow mut words types,
    long first
  ) {
    if (value.valid == false) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    long type = directReturnType(destination.sourceType);
    if (directRelationResultType(value.operation, value.leftType) != type) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    if (
      directScalarTypesValid(0, value.kind, value.operation, value.leftType, value.rightType)
        == false
    ) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    long width = scalarRelationValueWidth(value.kind);
    boolean global = destination.loadOpcode == OPCODE_LOCAL_LOAD_GLOBAL;
    if (operation != OPCODE_LOCAL_STORE_GLOBAL) {
      if (global) {
        width += 1;
      }

      if (type != TYPE_SIGNED) {
        if (operation != OPCODE_LOCAL_XOR) {
          return new DirectScalarExtent(0, 0, 0, false);
        }
      }
    }

    assert(bufferLength(types) == TYPE_ROWS);
    if (first < 0) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    if (MAX_STATEMENTS - width < first) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    DirectScalarExtent code = new DirectScalarExtent(0, 0, 0, false);
    if (global) {
      code = writeDirectScalarDestination(
        output,
        cursor,
        operation,
        destination.operand,
        value.kind,
        value.leftLoadOpcode,
        value.rightLoadOpcode,
        localBase,
        value.left,
        value.operation,
        value.right,
        value.immediate
      );
    } else {
      if (operation == OPCODE_LOCAL_STORE_GLOBAL) {
        operation = OPCODE_LOCAL_MOVE;
      }

      code = writeDirectLocalAssignment(
        output,
        cursor,
        destination.operand,
        operation,
        value.kind,
        value.leftLoadOpcode,
        value.rightLoadOpcode,
        localBase,
        value.left,
        value.operation,
        value.right,
        value.immediate
      );
    }

    if (code.valid) {
      assert(code.localCount == width);
      long end = appendDirectScalarTypes(value, type, width, owner, localBase, types, first);
      assert(end == first + width);
    }

    return code;
  }
}
