//! Lowers root Boolean assertions through shared scalar locations and atomic type/code windows.

module wheeler.compiler.closure.direct_assertion_products;

import wheeler.compiler.closure.direct_global_literal_assertions;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.source_global_assertion_profile;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.type_codes;

classical class DirectAssertionProducts {
  /// Reports complete instruction and type extents, or an unchanged rejected batch.
  public record DirectAssertionProduct(
    long next,
    long instructionCount,
    long typeCount,
    boolean valid
  ) {}

  private DirectAssertionProduct invalidAssertion() {
    return new DirectAssertionProduct(0, 0, 0, false);
  }

  private boolean predicate(DirectScalarRelationProduct value) {
    if (value.valid == false) {
      return false;
    }

    if (directRelationResultType(value.operation, value.leftType) != TYPE_BOOLEAN) {
      return false;
    }

    return directScalarTypesValid(
      0,
      value.kind,
      value.operation,
      value.leftType,
      value.rightType
    );
  }

  // A global compared with a literal uses EXPECT_EQ and needs no locals.
  // Other predicates must agree with the frame width reserved from syntax
  // before the shared encoder checks and writes the complete instruction run.
  private DirectAssertionProduct emit(
    SourceReversibleResultRelation syntax,
    DirectScalarRelationProduct value,
    long global,
    long owner,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    if (predicate(value) == false) {
      return invalidAssertion();
    }

    if (-1 < global) {
      DirectScalarExtent special = writeGlobalLiteralAssertion(
        output,
        cursor,
        global,
        syntax.immediate
      );
      if (special.valid == false) {
        return invalidAssertion();
      }

      return new DirectAssertionProduct(special.next, special.instructionCount, first, true);
    }

    long width = scalarRelationValueWidth(syntax.kind);
    if (width != scalarRelationValueWidth(value.kind)) {
      return invalidAssertion();
    }

    if (MAX_STATEMENTS - width < first) {
      return invalidAssertion();
    }

    DirectScalarExtent code = writeDirectScalarDestination(
      output,
      cursor,
      OPCODE_EXPECT_TRUE,
      0,
      value.kind,
      value.leftLoadOpcode,
      value.rightLoadOpcode,
      base,
      value.left,
      value.operation,
      value.right,
      value.immediate
    );
    if (code.valid == false) {
      return invalidAssertion();
    }

    assert(code.localCount == width);
    long end = appendDirectScalarTypes(value, TYPE_BOOLEAN, width, owner, base, types, first);
    return new DirectAssertionProduct(code.next, code.instructionCount, end, true);
  }

  /// Validates syntax, types, locations, and complete backing before the first caller write.
  public DirectAssertionProduct writeDirectAssertion(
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
    borrow mut words typeRows,
    long typeCount,
    borrow mut bytes output,
    long cursor,
    long localBase
  ) {
    assert(bufferLength(typeRows) == TYPE_ROWS);
    assert(bufferLength(output) == MAX_CODE_BYTES);
    if (owner < 0) {
      return invalidAssertion();
    }

    if (DIRECT_FUNCTIONS - 1 < owner) {
      return invalidAssertion();
    }

    if (typeCount < 0) {
      return invalidAssertion();
    }

    if (MAX_STATEMENTS < typeCount) {
      return invalidAssertion();
    }

    if (localBase < 0) {
      return invalidAssertion();
    }

    if (INTERPRETER_LOCAL_WIDTH < localBase) {
      return invalidAssertion();
    }

    SourceReversibleResultRelation syntax = sourceAssertionRelation(
      source,
      token,
      tokenCount,
      tokenKinds,
      tokenStarts,
      tokenLengths
    );
    if (syntax.valid == false) {
      return invalidAssertion();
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
      token + 2,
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
      PUNCTUATION_CLOSE_PAREN
    );
    long global = globalLiteralAssertionOrdinal(
      syntax,
      source,
      tokenStarts,
      tokenLengths,
      globalNames,
      globalCount,
      globalProductStart,
      globals
    );
    return emit(
      syntax,
      value,
      global,
      owner,
      typeRows,
      typeCount,
      output,
      cursor,
      localBase
    );
  }
}
