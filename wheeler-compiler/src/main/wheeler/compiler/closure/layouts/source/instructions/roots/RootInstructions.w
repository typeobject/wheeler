//! Binds one root expression before choosing the instruction that consumes it.

module wheeler.compiler.closure.root_instructions;

import wheeler.compiler.closure.direct_assertion_products;
import wheeler.compiler.closure.direct_buffer_operands;
import wheeler.compiler.closure.direct_buffer_products;
import wheeler.compiler.closure.direct_conditional_return_products;
import wheeler.compiler.closure.direct_return_instructions;
import wheeler.compiler.closure.direct_scalar_declarations;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_relations;
import wheeler.compiler.closure.direct_scalar_stores;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class RootInstructions {
  private record Target(long first, long declared, long operation, boolean buffer) {}

  private DirectStep invalid() {
    return new DirectStep(0, 0, 0, 0, 0, false);
  }

  private DirectStep step(DirectScalarExtent code, long resultType) {
    return new DirectStep(
      code.next,
      code.instructionCount,
      code.localCount,
      resultType,
      0,
      code.valid
    );
  }

  // A declaration reserves its name after the expression. An assignment
  // must find an earlier slot. Both forms read operands at the same ordinal.
  private Target target(
    DirectWindow window,
    DirectRoot root,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words values
  ) {
    long token = root.token;
    if (root.word == TOKEN_RETURN) {
      return new Target(token + 1, 0, 0, false);
    }

    if (bufferWriteWord(root.word)) {
      return new Target(token, 0, 0, true);
    }

    if (0 < directReturnType(root.word)) {
      long declared = directDeclarationType(
        source,
        token,
        window.tokenCount,
        kinds,
        starts,
        lengths,
        root.owner,
        root.ordinal,
        window.valueCount,
        values
      );
      if (declared < 0) {
        return new Target(-1, 0, 0, false);
      }

      long start = token + 3;
      boolean buffer = punctuationAt(source, kinds, starts, start + 1, PUNCTUATION_OPEN_SQUARE);
      if (punctuationAt(source, kinds, starts, start + 1, PUNCTUATION_OPEN_PAREN)) {
        buffer = true;
      }

      if (buffer) {
        if (declared != TYPE_SIGNED) {
          return new Target(-1, 0, 0, false);
        }
      }

      return new Target(start, declared, 0, buffer);
    }

    if (root.effect != 0) {
      return new Target(-1, 0, 0, false);
    }

    long operation = sourceStoreOperation(source, token, window.tokenCount, kinds, starts);
    if (operation < 0) {
      return new Target(-1, 0, 0, false);
    }

    long first = token + 2;
    if (operation != OPCODE_LOCAL_STORE_GLOBAL) {
      first += 1;
    }

    return new Target(first, 0, operation, false);
  }

  // A reversible return fills its result slot directly. Use the width
  // from the writer so the type pass sees the same frame as the code.
  private DirectStep returned(
    DirectRoot root,
    DirectScalarRelationProduct value,
    borrow mut words types,
    long first,
    borrow mut bytes code,
    long cursor
  ) {
    DirectScalarExtent result = writeDirectReturnInstructions(
      value,
      root.effect,
      code,
      cursor,
      root.base
    );
    if (result.valid == false) {
      return invalid();
    }

    if (MAX_STATEMENTS - result.localCount < first) {
      return invalid();
    }

    long type = directRelationResultType(value.operation, value.leftType);
    long end = appendDirectScalarTypes(
      value,
      type,
      result.localCount,
      root.owner,
      root.base,
      types,
      first
    );
    assert(end == first + result.localCount);

    return step(result, type);
  }

  private DirectStep finish(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    Target selected,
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
    borrow mut bytes code
  ) {
    if (value.valid == false) {
      return invalid();
    }

    if (root.word == TOKEN_RETURN) {
      return returned(root, value, types, prefix.typeCount, code, prefix.length);
    }

    if (0 < selected.declared) {
      DirectScalarExtent declaration = writeDirectDeclaration(
        value,
        selected.declared,
        root.owner,
        types,
        prefix.typeCount,
        code,
        prefix.length,
        root.base
      );
      return step(declaration, 0);
    }

    DirectScalarExtent store = writeDirectStore(
      window,
      root,
      prefix,
      selected.operation,
      value,
      source,
      globalNames,
      globals,
      starts,
      lengths,
      statements,
      locals,
      physical,
      values,
      types,
      code
    );
    return step(store, 0);
  }

  private DirectStep simple(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words types,
    borrow mut bytes code
  ) {
    Target selected = target(window, root, source, kinds, starts, lengths, values);
    if (selected.first < 0) {
      return invalid();
    }

    // An indexed read and a mutation both need the buffer owner type.
    // Keep them out of the scalar resolver even for a signed destination.
    if (selected.buffer) {
      DirectScalarExtent buffer = writeDirectBuffer(
        source,
        selected.first,
        window.tokenCount,
        kinds,
        starts,
        lengths,
        0 < selected.declared,
        root.owner,
        root.ordinal,
        window.statementCount,
        statements,
        locals,
        physical,
        window.valueCount,
        values,
        types,
        prefix.typeCount,
        code,
        prefix.length,
        root.base
      );
      return step(buffer, 0);
    }

    DirectScalarRelationProduct value = resolveDirectScalarValue(
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      window.globalCount,
      window.globalStart,
      globals,
      selected.first,
      window.tokenCount,
      kinds,
      starts,
      lengths,
      window.moduleOwner,
      root.owner,
      root.ordinal,
      window.statementCount,
      statements,
      locals,
      physical,
      window.valueCount,
      values,
      window.symbolCount,
      owners,
      names,
      sizes,
      symbolTypes,
      numbers,
      resolved,
      PUNCTUATION_SEMICOLON
    );
    return finish(
      window,
      root,
      prefix,
      selected,
      value,
      source,
      globalNames,
      globals,
      starts,
      lengths,
      statements,
      locals,
      physical,
      values,
      types,
      code
    );
  }

  private DirectStep unguarded(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words types,
    borrow mut bytes code
  ) {
    if (root.word != TOKEN_ASSERT) {
      return simple(
        window,
        root,
        prefix,
        source,
        constantNames,
        constants,
        symbolNames,
        globalNames,
        globals,
        kinds,
        starts,
        lengths,
        statements,
        locals,
        physical,
        values,
        owners,
        names,
        sizes,
        symbolTypes,
        numbers,
        resolved,
        types,
        code
      );
    }

    DirectAssertionProduct assertion = writeDirectAssertion(
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      window.globalCount,
      window.globalStart,
      globals,
      root.token,
      window.tokenCount,
      kinds,
      starts,
      lengths,
      window.moduleOwner,
      root.owner,
      root.ordinal,
      window.statementCount,
      statements,
      locals,
      physical,
      window.valueCount,
      values,
      window.symbolCount,
      owners,
      names,
      sizes,
      symbolTypes,
      numbers,
      resolved,
      types,
      prefix.typeCount,
      code,
      prefix.length,
      root.base
    );
    return new DirectStep(
      assertion.next,
      assertion.instructionCount,
      assertion.typeCount - prefix.typeCount,
      0,
      0,
      assertion.valid
    );
  }

  /// Branches need the exact instruction prefix of their callable. Once a
  /// loop intervenes, the loop writer owns part of that prefix. Reject the
  /// guard until composition can relocate it against the complete stream.
  public DirectStep writeRootInstructions(
    DirectWindow window,
    DirectRoot root,
    DirectStatementPlan prefix,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words symbolTypes,
    borrow mut words numbers,
    borrow mut words resolved,
    borrow mut words types,
    borrow mut bytes code
  ) {
    if (root.word != TOKEN_IF) {
      return unguarded(
        window,
        root,
        prefix,
        source,
        constantNames,
        constants,
        symbolNames,
        globalNames,
        globals,
        kinds,
        starts,
        lengths,
        statements,
        locals,
        physical,
        values,
        owners,
        names,
        sizes,
        symbolTypes,
        numbers,
        resolved,
        types,
        code
      );
    }

    if (root.instructionStart < 0) {
      return invalid();
    }

    DirectConditionalReturnProduct guard = writeDirectConditionalReturn(
      source,
      constantNames,
      constants,
      symbolNames,
      globalNames,
      window.globalCount,
      window.globalStart,
      globals,
      root.token,
      window.tokenCount,
      kinds,
      starts,
      lengths,
      window.moduleOwner,
      root.owner,
      root.ordinal,
      root.statement,
      window.statementCount,
      statements,
      locals,
      physical,
      window.valueCount,
      values,
      window.symbolCount,
      owners,
      names,
      sizes,
      symbolTypes,
      numbers,
      resolved,
      types,
      prefix.typeCount,
      code,
      prefix.length,
      root.instructionStart
    );
    return new DirectStep(
      guard.next,
      guard.instructionCount,
      guard.typeCount - prefix.typeCount,
      guard.resultType,
      guard.failureCode,
      guard.valid
    );
  }
}
