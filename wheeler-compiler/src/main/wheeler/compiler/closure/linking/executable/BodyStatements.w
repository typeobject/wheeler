//! Links statement exits to function-relative instruction numbers in source order.

module wheeler.compiler.closure.body_statements;

import wheeler.compiler.closure.body_calls;
import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_expressions;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class BodyStatements {
  // Use the opening brace as the row ID. Nested bodies cannot overwrite a
  // pending branch, even when the next instruction begins a second loop.
  private const long PARENT = EXPRESSION_ROWS;
  private const long CONTROL = PARENT + MAX_COMPILER_TOKENS;
  private const long EXIT = CONTROL + MAX_COMPILER_TOKENS;
  private const long REPEAT = EXIT + MAX_COMPILER_TOKENS;
  private const long BREAK = REPEAT + MAX_COMPILER_TOKENS;
  private const long PREVIOUS = BREAK + MAX_COMPILER_TOKENS;
  private const long TAG = PREVIOUS + MAX_COMPILER_TOKENS;
  private const long JOIN = TAG + MAX_COMPILER_TOKENS;
  private const long BLOCK = JOIN + MAX_COMPILER_TOKENS;
  private const long RETURNED = BLOCK + 1;
  /// The module driver reuses this entire window between functions.
  public const long BODY_FRAME_ROWS = RETURNED + 1;

  private long terminator(borrow mut words frame, long token, long end, long delimiter) {
    while (token < end) limit MAX_COMPILER_TOKENS {
      if (frame[SYMBOL + token] == delimiter) {
        return token;
      }

      long next = frame[MATE + token] + 1;
      assert(token < next);
      token = next;
    }

    return -1;
  }

  private void patch(borrow mut bytes code, long offset, long pc) {
    assert(
      writeUnsignedLittleEndian(code, offset, pc, INSTRUCTION_OPERAND_WIDTH) == offset + 8
    );
  }

  private long branch(borrow mut words frame, borrow mut bytes code, long condition) {
    long cursor = frame[CODE_END];
    if (condition < 0) {
      cursor = writeUnary(code, cursor, OPCODE_JUMP, 0);
    } else {
      assert(frame[LOCAL_TYPE + condition] == TYPE_BOOLEAN);
      cursor = writeBinary(code, cursor, OPCODE_JUMP_IF_ZERO, condition, 0);
    }

    bodyInstruction(frame, cursor);
    return cursor - INSTRUCTION_OPERAND_WIDTH;
  }

  private void jump(borrow mut words frame, borrow mut bytes code, long target) {
    bodyInstruction(frame, writeUnary(code, frame[CODE_END], OPCODE_JUMP, target));
  }

  private boolean loopWord(long word) {
    if (word == TOKEN_FOR) {
      return true;
    }

    return word == TOKEN_WHILE;
  }

  private void jumpInLoop(borrow mut words frame, borrow mut bytes code, long token) {
    long open = frame[BLOCK];
    while (loopWord(frame[CONTROL + open]) == false) limit MAX_COMPILER_TOKENS {
      open = frame[PARENT + open];
      assert(-1 < open);
    }

    // Only the closing brace knows where the update and the exit land.
    // Chain both kinds of jump on the nearest loop's open brace.
    set(frame, PREVIOUS + token, frame[BREAK + open]);
    set(frame, BREAK + open, token);
    set(frame, EXIT + token, branch(frame, code, -1));
  }

  private void loopHeader(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long close,
    long open
  ) {
    long first = token + 2;
    long last = close;
    if (frame[SYMBOL + token] == TOKEN_FOR) {
      long semi = terminator(frame, first, close, PUNCTUATION_SEMICOLON);
      assert(first < semi);
      first = initializer(frame, table, archive, names, strings, code, first, semi);
      last = terminator(frame, first, close, PUNCTUATION_SEMICOLON);
      assert(first < last);
      assert(last + 3 < close);

      // A loop needs no case tag or arm join. Save the update range in
      // those columns until its operands follow the body's last local.
      set(frame, TAG + open, last + 1);
      set(frame, JOIN + open, close);
    }

    long maximum = bodyExpression(
      frame,
      table,
      archive,
      names,
      strings,
      code,
      close + 2,
      open
    );
    assert(-1 < maximum);
    assert(frame[LOCAL_TYPE + maximum] == TYPE_SIGNED);
    long iterations = bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_SIGNED, 0);
    set(frame, REPEAT + open, frame[BODY_PC]);
    set(frame, BREAK + open, -1);

    long condition = bodyExpression(
      frame,
      table,
      archive,
      names,
      strings,
      code,
      first,
      last
    );
    assert(-1 < condition);
    set(frame, EXIT + open, branch(frame, code, condition));
    long cursor = writeBinary(
      code,
      frame[CODE_END],
      OPCODE_LOCAL_LOOP_CHECK,
      iterations,
      maximum
    );
    bodyInstruction(frame, cursor);
  }

  private long enter(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    long word = frame[SYMBOL + token];
    assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN);
    long close = frame[MATE + token + 1];
    long open = close + 1;
    if (loopWord(word)) {
      assert(frame[SYMBOL + open] == TOKEN_LIMIT);
      open = terminator(frame, close + 2, end, PUNCTUATION_OPEN_BRACE);
      assert(close + 2 < open);
    }

    assert(open < end);
    assert(frame[SYMBOL + open] == PUNCTUATION_OPEN_BRACE);
    set(frame, PARENT + open, frame[BLOCK]);
    set(frame, BLOCK, open);
    set(frame, CONTROL + open, word);
    if (loopWord(word)) {
      loopHeader(frame, table, archive, names, strings, code, token, close, open);
      return open + 1;
    }

    long condition = bodyExpression(
      frame,
      table,
      archive,
      names,
      strings,
      code,
      token + 2,
      close
    );
    assert(-1 < condition);
    if (word == TOKEN_MATCH) {
      // Each case needs the original selector. Link completed cases back
      // to this brace, where the final arm proves the match exhaustive.
      assert((frame[LOCAL_TYPE + condition] & TYPE_KIND_MASK) == TYPE_VARIANT);
      set(frame, REPEAT + open, condition);
      set(frame, BREAK + open, -1);
      return open + 1;
    }

    set(frame, EXIT + open, branch(frame, code, condition));
    return open + 1;
  }

  private long enterCase(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview strings,
    borrow mut bytes code,
    long token
  ) {
    long parent = frame[BLOCK];
    long selector = frame[REPEAT + parent];
    long tag = bodyCaseTag(frame, table, archive, strings, selector, token);
    long arguments = frame[REFERENCE + token + 1] + 3;
    assert(frame[SYMBOL + arguments] == PUNCTUATION_OPEN_PAREN);
    long open = frame[MATE + arguments] + 1;
    assert(frame[SYMBOL + open] == PUNCTUATION_OPEN_BRACE);
    long previous = frame[BREAK + parent];
    while (-1 < previous) limit MAX_COMPILER_TOKENS {
      assert(frame[TAG + previous] != tag);
      previous = frame[PREVIOUS + previous];
    }

    set(frame, TAG + open, tag);
    set(frame, PREVIOUS + open, frame[BREAK + parent]);
    set(frame, BREAK + parent, open);
    set(frame, CONTROL + open, TOKEN_CASE);
    set(frame, PARENT + open, parent);
    set(frame, BLOCK, open);
    set(frame, JOIN + open, -1);
    if (frame[MATE + open] + 1 < frame[MATE + parent]) {
      long test = bodyOperation(
        frame,
        code,
        OPCODE_VARIANT_TAG_EQ,
        TYPE_BOOLEAN,
        selector,
        tag
      );
      set(frame, EXIT + open, branch(frame, code, test));
    }

    bindBodyPayload(frame, table, archive, strings, code, selector, tag, arguments);
    return open + 1;
  }

  private void finishMatch(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long open
  ) {
    long selector = frame[REPEAT + open];
    long descriptor = bodyDescriptor(table, frame[LOCAL_TYPE + selector]);
    long arm = frame[BREAK + open];
    long count = 0;
    while (-1 < arm) limit MAX_COMPILER_TOKENS {
      long join = frame[JOIN + arm];
      if (-1 < join) {
        patch(code, join, frame[BODY_PC]);
        set(frame, RETURNED, 0);
      }

      count += 1;
      arm = frame[PREVIOUS + arm];
    }

    assert(0 < count);
    assert(count == table[BODY_WIDTH + descriptor]);
  }

  private void finishLoop(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long open
  ) {
    long repeat = frame[REPEAT + open];
    long update = repeat;
    if (frame[CONTROL + open] == TOKEN_FOR) {
      update = frame[BODY_PC];
      long start = frame[TAG + open];
      long end = frame[JOIN + open];
      assert(
        storeStatement(frame, table, archive, names, strings, code, start, end) == end + 1
      );
    }

    jump(frame, code, repeat);
    long token = frame[BREAK + open];
    while (-1 < token) limit MAX_COMPILER_TOKENS {
      long target = frame[BODY_PC];
      if (frame[SYMBOL + token] == TOKEN_CONTINUE) {
        target = update;
      }

      patch(code, frame[EXIT + token], target);
      token = frame[PREVIOUS + token];
    }
  }

  private long leave(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long close
  ) {
    long open = frame[BLOCK];
    assert(open == frame[MATE + close]);
    long word = frame[CONTROL + open];
    long next = close + 1;
    set(frame, BLOCK, frame[PARENT + open]);
    if (word == TOKEN_MATCH) {
      finishMatch(frame, table, code, open);
      return next;
    }

    if (word == TOKEN_CASE) {
      // A return already leaves the function. All other nonfinal arms
      // skip the remaining tag tests after executing their last statement.
      if (next < frame[MATE + frame[BLOCK]]) {
        if (frame[RETURNED] == 0) {
          set(frame, JOIN + open, branch(frame, code, -1));
        }

        patch(code, frame[EXIT + open], frame[BODY_PC]);
      }

      return next;
    }

    set(frame, RETURNED, 0);
    if (loopWord(word)) {
      finishLoop(frame, table, archive, names, strings, code, open);
    }

    if (word == TOKEN_IF) {
      // Stage 0 writes the join even for an empty or absent second arm.
      long join = branch(frame, code, -1);
      if (frame[SYMBOL + next] == TOKEN_ELSE) {
        long other = next + 1;
        assert(frame[SYMBOL + other] == PUNCTUATION_OPEN_BRACE);
        set(frame, PARENT + other, frame[BLOCK]);
        set(frame, BLOCK, other);
        set(frame, CONTROL + other, TOKEN_ELSE);
        set(frame, EXIT + other, join);
        next = other + 1;
      } else {
        patch(code, join, frame[BODY_PC]);
      }
    }

    patch(code, frame[EXIT + open], frame[BODY_PC]);
    return next;
  }

  private long initializer(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    long name = afterBodyType(frame, token);
    assert(name + 2 < end);
    assert(frame[SYMBOL + name + 1] == PUNCTUATION_ASSIGN);
    long type = bodyType(frame, table, token, archive, strings);
    long value = bodyExpression(frame, table, archive, names, strings, code, name + 2, end);
    assert(-1 < value);
    assert(frame[LOCAL_TYPE + value] == type);
    long local = bodyBinding(frame, archive, name, type);
    long move = OPCODE_LOCAL_MOVE;
    if (bodyOwned(type)) {
      move = OPCODE_OWNED_MOVE;
    }

    bodyInstruction(frame, writeBinary(code, frame[CODE_END], move, local, value));
    return end + 1;
  }

  private long callStatement(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    if (frame[SYMBOL + token] == TOKEN_WRITE_ASCII) {
      assert(frame[MATE + token + 1] == end - 1);
      long comma = terminator(frame, token + 2, end - 3, PUNCTUATION_COMMA);
      assert(-1 < comma);
      assert(frame[SYMBOL + end - 3] == PUNCTUATION_COMMA);
      long buffer = bodyExpression(
        frame,
        table,
        archive,
        names,
        strings,
        code,
        token + 2,
        comma
      );
      long offset = bodyExpression(
        frame,
        table,
        archive,
        names,
        strings,
        code,
        comma + 1,
        end - 3
      );
      writeBodyAscii(frame, archive, code, buffer, offset, end - 2);
    } else {
      assert(bodyExpression(frame, table, archive, names, strings, code, token, end) == -1);
    }

    return end + 1;
  }

  private long storeStatement(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    long next = token + 1;
    long operation = frame[SYMBOL + next];
    if (operation != PUNCTUATION_ASSIGN) {
      if (operation != PUNCTUATION_PLUS) {
        if (operation != PUNCTUATION_MINUS) {
          assert(operation == PUNCTUATION_CARET);
        }
      }

      assert(frame[POSITION + next] + 1 == frame[POSITION + next + 1]);
      next += 1;
      assert(frame[SYMBOL + next] == PUNCTUATION_ASSIGN);
    }

    long value = bodyExpression(frame, table, archive, names, strings, code, next + 1, end);
    assignBodyValue(frame, archive, code, token, operation, value);
    return end + 1;
  }

  // The immediate form has no locals. Decide before evaluating either
  // operand so a simple assertion cannot change the next local ID.
  private long assertion(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN);
    assert(frame[MATE + token + 1] == end - 1);
    if (literalStateAssertion(frame, archive, token, end)) {
      writeImmediateState(frame, table, archive, code, token, end);
      return end + 1;
    }

    long condition = bodyExpression(
      frame,
      table,
      archive,
      names,
      strings,
      code,
      token + 2,
      end - 1
    );
    assert(-1 < condition);
    assert(frame[LOCAL_TYPE + condition] == TYPE_BOOLEAN);
    bodyInstruction(frame, writeUnary(code, frame[CODE_END], OPCODE_EXPECT_TRUE, condition));
    return end + 1;
  }

  private long statement(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long end
  ) {
    assert(token + 1 < end);
    long word = frame[SYMBOL + token];
    if (word == TOKEN_RETURN) {
      long result = bodyExpression(
        frame,
        table,
        archive,
        names,
        strings,
        code,
        token + 1,
        end
      );
      assert(-1 < result);
      assert(frame[LOCAL_TYPE + result] == frame[EXPECTED_TYPE]);
      bodyInstruction(frame, writeUnary(code, frame[CODE_END], OPCODE_RETURN_VALUE, result));
      set(frame, RETURNED, 1);
      return end + 1;
    }

    if (word == TOKEN_ASSERT) {
      return assertion(frame, table, archive, names, strings, code, token, end);
    }

    long next = frame[REFERENCE + token] + 1;
    if (frame[SYMBOL + next] == PUNCTUATION_OPEN_PAREN) {
      return callStatement(frame, table, archive, names, strings, code, token, end);
    }

    long name = afterBodyType(frame, token);
    if (name < end) {
      if (bodyIdentifier(frame[SYMBOL + name])) {
        return initializer(frame, table, archive, names, strings, code, token, end);
      }
    }

    assert(next == token + 1);
    return storeStatement(frame, table, archive, names, strings, code, token, end);
  }

  private long reversibleStatement(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long token,
    long end
  ) {
    long stop = terminator(frame, token, end, PUNCTUATION_SEMICOLON);
    assert(token + 1 < stop);
    if (frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN) {
      if (frame[SYMBOL + token] != TOKEN_ASSERT) {
        assert(stop == token + 3);
        writeReversibleCall(frame, table, archive, names, code, token, OPCODE_CALL);
        return stop + 1;
      }
    }

    writeImmediateState(frame, table, archive, code, token, stop);
    return stop + 1;
  }

  /// The scanner pairs braces before this walk. A close therefore owns
  /// exactly one set of pending exits, even for an empty branch.
  public void writeBodyStatements(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long first,
    long end,
    boolean reversible
  ) {
    set(frame, BLOCK, -1);
    long token = first;
    while (token < end) limit MAX_COMPILER_TOKENS {
      long word = frame[SYMBOL + token];
      if (word == PUNCTUATION_CLOSE_BRACE) {
        assert(-1 < frame[BLOCK]);
        token = leave(frame, table, archive, names, strings, code, token);
        continue;
      }

      set(frame, RETURNED, 0);
      if (startsReverseCall(frame, token)) {
        token = writeReverseCalls(frame, table, archive, names, code, token + 1, end);
        continue;
      }

      if (-1 < frame[BLOCK]) {
        if (frame[CONTROL + frame[BLOCK]] == TOKEN_MATCH) {
          token = enterCase(frame, table, archive, strings, code, token);
          continue;
        }
      }

      long history = historyOpcode(frame, token, end);
      if (-1 < history) {
        if (reversible) {
          assert(history == OPCODE_CHECKPOINT);
        }

        bodyInstruction(
          frame,
          writeInstructionHeader(code, frame[CODE_END], history, INSTRUCTION_FORM_NULLARY)
        );
        token += 4;
        continue;
      }

      if (reversible) {
        token = reversibleStatement(frame, table, archive, names, code, token, end);
        continue;
      }

      boolean control = loopWord(word);
      if (word == TOKEN_MATCH) {
        control = true;
      }

      if (word == TOKEN_IF) {
        control = true;
      }

      if (control) {
        token = enter(frame, table, archive, names, strings, code, token, end);
        continue;
      }

      boolean loopJump = word == TOKEN_BREAK;
      if (word == TOKEN_CONTINUE) {
        loopJump = true;
      }

      if (loopJump) {
        assert(-1 < frame[BLOCK]);
        assert(frame[SYMBOL + token + 1] == PUNCTUATION_SEMICOLON);
        jumpInLoop(frame, code, token);
        token += 2;
        continue;
      }

      long last = terminator(frame, token, end, PUNCTUATION_SEMICOLON);
      token = statement(frame, table, archive, names, strings, code, token, last);
    }

    assert(token == end);
    assert(frame[BLOCK] == -1);
  }
}
