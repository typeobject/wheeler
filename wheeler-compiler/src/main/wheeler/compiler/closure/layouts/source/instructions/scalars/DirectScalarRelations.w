//! Binds a scalar expression once for declarations, stores, assertions and returns.

module wheeler.compiler.closure.direct_scalar_relations;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_locations;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.source_global_references;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.product_constant_lookup;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class DirectScalarRelations {
  /// Carries frame or global loads and the immediate selected by the expression kind.
  public record DirectScalarRelationProduct(
    long kind,
    long operation,
    long left,
    long right,
    long immediate,
    long leftType,
    long rightType,
    long leftLoadOpcode,
    long rightLoadOpcode,
    boolean valid
  ) {}

  /// Writes the types of a checked value and its optional destination.
  /// Three or four rows start with two operand copies. A reversible fill
  /// writes just the result slot, even when the relation reads two sources.
  public long appendDirectScalarTypes(
    DirectScalarRelationProduct value,
    long resultType,
    long width,
    long owner,
    long base,
    borrow mut words types,
    long first
  ) {
    assert(0 < width);
    assert(width < 5);
    assert(-1 < first);
    assert(first < MAX_STATEMENTS - width + 1);
    assert(bufferLength(types) == TYPE_ROWS);

    long offset = 0;
    while (offset < width) limit 4 {
      long type = resultType;
      if (2 < width) {
        if (offset == 0) {
          type = directReturnType(value.leftType);
        }

        if (offset == 1) {
          type = directReturnType(value.rightType);
        }
      }

      set(types, first + offset, owner);
      set(types, MAX_STATEMENTS + first + offset, base + offset);
      set(types, 2 * MAX_STATEMENTS + first + offset, type);
      offset += 1;
    }

    return first + width;
  }

  private DirectScalarRelationProduct invalidRelation() {
    return new DirectScalarRelationProduct(0, 0, 0, 0, 0, 0, 0, 0, 0, false);
  }

  private DirectScalarRelationProduct constant(long kind, long value, long type) {
    return new DirectScalarRelationProduct(
      kind,
      0,
      value,
      0,
      0,
      type,
      0,
      OPCODE_LOCAL_MOVE,
      OPCODE_LOCAL_MOVE,
      true
    );
  }

  private DirectScalarRelationProduct qualified(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    SourceReversibleResultRelation syntax,
    borrow byteview names,
    borrow mut words rows
  ) {
    ProductConstantExpression value = lookupQualifiedProductConstant(
      source,
      starts,
      lengths,
      syntax.leftToken,
      syntax.endToken,
      names,
      rows
    );
    if (value.valid == false) {
      return invalidRelation();
    }

    if (value.next != syntax.endToken) {
      return invalidRelation();
    }

    long type = TOKEN_BOOLEAN;
    if (value.signed) {
      type = TOKEN_LONG;
    }

    return constant(RESULT_RELATION_CONSTANT, value.value, type);
  }

  private void requireWindow(
    long token,
    long count,
    long moduleOwner,
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long valueCount,
    borrow mut words values
  ) {
    assert(-1 < token);
    assert(-1 < count);
    assert(count < MAX_COMPILER_TOKENS + 1);
    assert(-1 < moduleOwner);
    assert(moduleOwner < 512);
    assert(-1 < owner);
    assert(owner < 64);
    assert(-1 < ordinal);
    assert(-1 < statementCount);
    assert(statementCount < 4097);
    assert(bufferLength(statements) == LOOP_STATEMENT_ROWS);
    assert(bufferLength(locals) == 8192);
    assert(bufferLength(physical) == 4096);
    assert(-1 < valueCount);
    assert(valueCount < 1025);
    assert(bufferLength(values) == LOOP_VALUE_ROWS);
  }

  // The source resolver gives a constant precedence over a frame name.
  // A conflicting state declaration or a damaged product must fail here,
  // before a second lookup could silently choose a different value.
  private DirectScalarLocation operand(
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    long token,
    long count,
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
    borrow mut words symbolResolved
  ) {
    // Boolean literals have identifier tokens. Resolve them before the
    // symbol walk so their spelling cannot select a frame or state name.
    long word = sourceTokenCode(source, starts, lengths, token);
    if (word == TOKEN_TRUE) {
      return new DirectScalarLocation(OPCODE_LOCAL_CONST, 1, TOKEN_BOOLEAN, true);
    }

    if (word == TOKEN_FALSE) {
      return new DirectScalarLocation(OPCODE_LOCAL_CONST, 0, TOKEN_BOOLEAN, true);
    }

    long start = starts[token];
    long length = lengths[token];
    DirectReturnConstant named = resolveDirectReturnConstant(
      source,
      symbolNames,
      moduleOwner,
      start,
      length,
      symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved
    );
    if (named.found) {
      if (named.valid == false) {
        return new DirectScalarLocation(0, 0, 0, false);
      }

      if (
        -1 < sourceGlobalOrdinal(
          source,
          start,
          length,
          globalNames,
          globalCount,
          globalStart,
          globals
        )
      ) {
        return new DirectScalarLocation(0, 0, 0, false);
      }

      return new DirectScalarLocation(OPCODE_LOCAL_CONST, named.value, named.sourceType, true);
    }

    return resolveDirectScalarLocation(
      source,
      start,
      length,
      globalNames,
      globalCount,
      globalStart,
      globals,
      owner,
      ordinal,
      statementCount,
      statements,
      locals,
      physical,
      valueCount,
      values,
      count,
      starts,
      lengths
    );
  }

  // The scalar encoder distinguishes a materialized constant from a
  // location. Keep the position of the literal for ordered comparisons.
  private DirectScalarRelationProduct bound(
    SourceReversibleResultRelation syntax,
    DirectScalarLocation left,
    DirectScalarLocation right
  ) {
    long kind = syntax.kind;
    if (kind == RESULT_RELATION_LEFT_LITERAL) {
      if (right.loadOpcode == OPCODE_LOCAL_CONST) {
        return invalidRelation();
      }

      return new DirectScalarRelationProduct(
        kind,
        syntax.operation,
        0,
        right.operand,
        syntax.immediate,
        TOKEN_LONG,
        right.sourceType,
        OPCODE_LOCAL_MOVE,
        right.loadOpcode,
        true
      );
    }

    if (left.loadOpcode == OPCODE_LOCAL_CONST) {
      if (kind != RESULT_RELATION_SOURCE) {
        return invalidRelation();
      }

      return constant(RESULT_RELATION_CONSTANT, left.operand, left.sourceType);
    }

    if (kind == RESULT_RELATION_SOURCE) {
      return new DirectScalarRelationProduct(
        kind,
        0,
        left.operand,
        0,
        0,
        left.sourceType,
        0,
        left.loadOpcode,
        OPCODE_LOCAL_MOVE,
        true
      );
    }

    // A comparison with false loads zero into a Boolean temporary.
    // Keep the operand type until the destination checks both sides.
    if (right.loadOpcode == OPCODE_LOCAL_CONST) {
      return new DirectScalarRelationProduct(
        RESULT_RELATION_BINARY,
        syntax.operation,
        left.operand,
        0,
        right.operand,
        left.sourceType,
        right.sourceType,
        left.loadOpcode,
        OPCODE_LOCAL_MOVE,
        true
      );
    }

    return new DirectScalarRelationProduct(
      kind,
      syntax.operation,
      left.operand,
      right.operand,
      0,
      left.sourceType,
      right.sourceType,
      left.loadOpcode,
      right.loadOpcode,
      true
    );
  }

  /// Resolves a complete value up to its required terminator. Qualified
  /// names use the packet with module ranges. Bare names use the scope view.
  public DirectScalarRelationProduct resolveDirectScalarValue(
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
    long terminator
  ) {
    requireSourceGlobalNames(globalNames, globalCount, globalStart, globals);
    requireWindow(
      token,
      count,
      moduleOwner,
      owner,
      ordinal,
      statementCount,
      statements,
      locals,
      physical,
      valueCount,
      values
    );
    SourceReversibleResultRelation syntax = sourceScalarRelation(
      source,
      token,
      count,
      kinds,
      starts,
      lengths,
      terminator
    );
    if (syntax.valid == false) {
      return invalidRelation();
    }

    if (syntax.kind == RESULT_RELATION_CONSTANT) {
      return qualified(source, starts, lengths, syntax, constantNames, constants);
    }

    if (syntax.kind == RESULT_RELATION_LITERAL) {
      return constant(RESULT_RELATION_LITERAL, syntax.immediate, TOKEN_LONG);
    }

    long side = 0;
    if (syntax.kind == RESULT_RELATION_LEFT_LITERAL) {
      if (terminator != PUNCTUATION_CLOSE_PAREN) {
        return invalidRelation();
      }

      side = 1;
    }

    DirectScalarLocation left = new DirectScalarLocation(
      OPCODE_LOCAL_CONST,
      syntax.immediate,
      TOKEN_LONG,
      true
    );
    DirectScalarLocation right = left;
    while (side < 2) limit 2 {
      long selected = syntax.leftToken;
      if (side == 1) {
        selected = syntax.rightToken;
        if (syntax.kind == RESULT_RELATION_SOURCE) {
          break;
        }

        if (syntax.kind == RESULT_RELATION_BINARY) {
          break;
        }
      }

      DirectScalarLocation location = operand(
        source,
        symbolNames,
        globalNames,
        globalCount,
        globalStart,
        globals,
        selected,
        count,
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
        symbolResolved
      );
      if (location.valid == false) {
        return invalidRelation();
      }

      if (side == 0) {
        left = location;
      } else {
        right = location;
      }

      side += 1;
    }

    return bound(syntax, left, right);
  }
}
