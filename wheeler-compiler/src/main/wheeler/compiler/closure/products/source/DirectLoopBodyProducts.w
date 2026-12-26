//! Resolves a complete loop leaf before its owner reserves any temporaries.

module wheeler.compiler.closure.direct_loop_body_products;

import wheeler.compiler.closure.direct_buffer_operands;
import wheeler.compiler.closure.direct_statement_coordinates;
import wheeler.compiler.closure.loop_body_instruction_encoding;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_buffer_operands;
import wheeler.compiler.closure.loop_scalar_relations;
import wheeler.compiler.closure.resolved_loop_buffer_products;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectLoopBodyProducts {
  private const long LITERAL_INDEX_OFFSET_SCALE = 131072;

  /// Keep the logical base until the coordinate pass places every frame.
  public record DirectLoopBodyProduct(
    long localBase,
    long opcode,
    long operandKind,
    long operand,
    boolean valid
  ) {}

  private DirectLoopBodyProduct invalid() {
    return new DirectLoopBodyProduct(0, -1, 0, 0, false);
  }

  // The caller has checked the opening bracket and final semicolon.
  // Only a word read can add a 16-bit offset before the index local.
  private LoopAction indexedRead(
    LoopScope scope,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long index = token + 2;
    long offset = -1;
    if (scope.tokens == token + 7) {
      if (kinds[index] != 2) {
        return invalidLoopAction();
      }

      if (punctuationAt(source, kinds, starts, index + 1, PUNCTUATION_PLUS) == false) {
        return invalidLoopAction();
      }

      if (signedNumberValid(source, starts, lengths, index) == false) {
        return invalidLoopAction();
      }

      offset = parsedSignedNumber(source, starts, lengths, index);
      if (offset < 0) {
        return invalidLoopAction();
      }

      if (65535 < offset) {
        return invalidLoopAction();
      }

      index += 2;
    }

    if (scope.tokens != index + 3) {
      return invalidLoopAction();
    }

    if (
      punctuationAt(source, kinds, starts, index + 1, PUNCTUATION_CLOSE_SQUARE) == false
    ) {
      return invalidLoopAction();
    }

    LoopBufferOperand read = loopBufferPair(
      scope,
      token,
      index,
      source,
      values,
      starts,
      lengths
    );
    if (read.valid == false) {
      return invalidLoopAction();
    }

    long opcode = BODY_WORDS_GET;
    if (-1 < offset) {
      if (read.sourceType != TOKEN_WORDS) {
        return invalidLoopAction();
      }

      long operand = read.operand + offset * LITERAL_INDEX_OFFSET_SCALE;
      return new LoopAction(BODY_WORDS_GET_OFFSET, LOOP_LITERAL, operand);
    }

    if (read.sourceType == TOKEN_BYTES) {
      opcode = BODY_BYTES_GET;
    }

    if (read.sourceType == TOKEN_BYTEVIEW) {
      opcode = BODY_BYTEVIEW_GET;
    }

    return new LoopAction(opcode, LOOP_LITERAL, read.operand);
  }

  private LoopAction utf8Read(
    LoopScope scope,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (scope.tokens != token + 7) {
      return invalidLoopAction();
    }

    BufferForm form = directBufferForm(
      source,
      token,
      scope.tokens,
      kinds,
      starts,
      lengths,
      true
    );
    if (form.valid == false) {
      return invalidLoopAction();
    }

    long opcode = BODY_UTF8_SCALAR;
    if (form.word == TOKEN_UTF8_WIDTH) {
      opcode = BODY_UTF8_WIDTH;
    } else {
      if (form.word != TOKEN_UTF8_SCALAR) {
        return invalidLoopAction();
      }
    }

    long text = loopLocalAt(scope, form.buffer, source, values, starts, lengths);
    if (text < 0) {
      return invalidLoopAction();
    }

    long type = directBufferLocalType(
      source,
      scope.owner,
      text,
      scope.values,
      values,
      scope.tokens,
      starts,
      lengths
    );
    if (type != TYPE_UTF8_BORROW) {
      return invalidLoopAction();
    }

    LoopScalar index = loopScalarAt(scope, form.index, source, values, starts, lengths);
    if (index.type != TOKEN_LONG) {
      return invalidLoopAction();
    }

    return new LoopAction(opcode, LOOP_LITERAL, text * 256 + index.value);
  }

  private LoopAction initializer(
    LoopScope scope,
    long type,
    long first,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (type == TOKEN_LONG) {
      if (punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_OPEN_SQUARE)) {
        return indexedRead(scope, first, source, values, kinds, starts, lengths);
      }

      if (punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_OPEN_PAREN)) {
        return utf8Read(scope, first, source, values, kinds, starts, lengths);
      }
    }

    SourceReversibleResultRelation parsed = sourceScalarRelation(
      source,
      first,
      scope.tokens,
      kinds,
      starts,
      lengths,
      PUNCTUATION_SEMICOLON
    );
    if (parsed.endToken != scope.tokens - 1) {
      return invalidLoopAction();
    }

    return loopDeclaration(
      type,
      bindLoopRelation(scope, parsed, source, values, starts, lengths)
    );
  }

  private DirectLoopBodyProduct declaration(
    LoopScope scope,
    long type,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (scope.tokens - 5 < token) {
      return invalid();
    }

    if (kinds[token + 1] != 1) {
      return invalid();
    }

    if (punctuationAt(source, kinds, starts, token + 2, PUNCTUATION_ASSIGN) == false) {
      return invalid();
    }

    LoopAction action = initializer(
      scope,
      type,
      token + 3,
      source,
      values,
      kinds,
      starts,
      lengths
    );
    if (action.opcode < 0) {
      return invalid();
    }

    // The result occupies the last slot, after any reborrow and index
    // arithmetic. Ask the writer for its width so both use the same base.
    LoopBodyValue result = resolveLoopBodyValue(
      source,
      starts[token + 1],
      lengths[token + 1],
      scope.owner,
      scope.ordinal + 1,
      scope.values,
      values
    );
    if (result.valid == false) {
      return invalid();
    }

    long width = loopBodyLocalCount(action.opcode, action.operand);
    long base = result.local + 1 - width;
    return new DirectLoopBodyProduct(
      base,
      action.opcode,
      action.kind,
      action.operand,
      0 < width
    );
  }

  private LoopAction effect(
    LoopScope scope,
    long word,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (loopBufferSetToken(word)) {
      ResolvedLoopBufferProduct write = resolveLoopBufferProduct(
        scope,
        token,
        source,
        values,
        kinds,
        starts,
        lengths
      );
      if (write.valid == false) {
        return invalidLoopAction();
      }

      return new LoopAction(write.opcode, LOOP_LITERAL, write.operand);
    }

    if (word == TOKEN_ASSERT) {
      SourceReversibleResultRelation test = sourceAssertionRelation(
        source,
        token,
        scope.tokens,
        kinds,
        starts,
        lengths
      );
      if (test.endToken != scope.tokens - 2) {
        return invalidLoopAction();
      }

      return loopAssertion(bindLoopRelation(scope, test, source, values, starts, lengths));
    }

    long operation = sourceStoreOperation(source, token, scope.tokens, kinds, starts);
    if (operation < 0) {
      return invalidLoopAction();
    }

    long first = token + 2;
    if (operation != OPCODE_LOCAL_STORE_GLOBAL) {
      first += 1;
    }

    SourceReversibleResultRelation assigned = sourceScalarRelation(
      source,
      first,
      scope.tokens,
      kinds,
      starts,
      lengths,
      PUNCTUATION_SEMICOLON
    );
    if (assigned.endToken != scope.tokens - 1) {
      return invalidLoopAction();
    }

    LoopScalar target = loopScalarAt(scope, token, source, values, starts, lengths);
    LoopRelation value = bindLoopRelation(scope, assigned, source, values, starts, lengths);
    return loopStore(target, operation, value);
  }

  /// Restrict every parser to the same complete source statement. A
  /// malformed row cannot take a terminator from the following sibling.
  public DirectLoopBodyProduct resolveDirectLoopBodyProduct(
    borrow utf8 source,
    long owner,
    long ordinal,
    long statementStart,
    long statementLength,
    long minimumLocalBase,
    long valueCount,
    borrow mut words values,
    long semanticCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (statementLength < 2) {
      return invalid();
    }

    if (bufferLength(source) - statementLength < statementStart) {
      return invalid();
    }

    long token = tokenAtStart(statementStart, semanticCount, starts);
    if (token < 0) {
      return invalid();
    }

    long end = tokenAtStart(statementStart + statementLength - 1, semanticCount, starts);
    if (end < token + 1) {
      return invalid();
    }

    if (punctuationAt(source, kinds, starts, end, PUNCTUATION_SEMICOLON) == false) {
      return invalid();
    }

    LoopScope scope = new LoopScope(owner, ordinal, valueCount, end + 1);
    long word = sourceTokenCode(source, starts, lengths, token);
    boolean declares = word == TOKEN_LONG;
    if (word == TOKEN_BOOLEAN) {
      declares = true;
    }

    if (declares) {
      return declaration(scope, word, token, source, values, kinds, starts, lengths);
    }

    LoopAction action = effect(scope, word, token, source, values, kinds, starts, lengths);
    if (action.opcode < 0) {
      return invalid();
    }

    long base = localBaseAtOrdinal(owner, ordinal, valueCount, values);
    if (base < minimumLocalBase) {
      base = minimumLocalBase;
    }

    return new DirectLoopBodyProduct(base, action.opcode, action.kind, action.operand, true);
  }
}
