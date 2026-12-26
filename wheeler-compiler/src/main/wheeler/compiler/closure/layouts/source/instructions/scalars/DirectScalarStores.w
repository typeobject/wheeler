//! Resolves scalar assignment targets before choosing a local or global write.

module wheeler.compiler.closure.direct_scalar_stores;

import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_locations;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.opcodes;
import wheeler.compiler.type_codes;

classical class DirectScalarStores {
  /// Bind the destination independently of the expression. A compound
  /// update reads the old value only after evaluating the right side.
  public DirectScalarExtent writeDirectStore(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    long operation,
    DirectScalarRelationProduct value,
    borrow utf8 source,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words types,
    borrow mut bytes output
  ) {

    DirectScalarLocation destination = resolveDirectScalarLocation(
      source,
      starts[root.token],
      lengths[root.token],
      globalNames,
      window.globalCount,
      window.globalStart,
      globals,
      root.owner,
      root.ordinal,
      window.statementCount,
      statements,
      locals,
      physical,
      window.valueCount,
      values,
      window.tokenCount,
      starts,
      lengths
    );
    if (destination.valid == false) {
      return new DirectScalarExtent(0, 0, 0, false);
    }

    return writeStore(
      output,
      prefix.length,
      root.base,
      operation,
      destination,
      value,
      root.owner,
      types,
      prefix.typeCount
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
