//! Lower the entry's ordered effects into the workflow section.

module wheeler.compiler.closure.source_workflow;

import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.quantum_members;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.quantum_forms;
import wheeler.compiler.source_scalars;
import wheeler.compiler.type_codes;

classical class SourceWorkflow {
  private long step(borrow mut bytes code, long cursor, long opcode, long first, long second) {
    // The high word of the opcode and the final operand are reserved.
    long next = writeProductWord(opcode, code, cursor);
    next = writeProductWord(first, code, next);
    next = writeProductWord(second, code, next);
    return writeProductWord(0, code, next);
  }

  private long call(
    borrow mut words frame,
    borrow mut words members,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long cursor,
    long token,
    boolean inverse
  ) {
    assert(bodyIdentifier(frame[SYMBOL + token]));
    assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN);
    assert(frame[SYMBOL + token + 2] == PUNCTUATION_CLOSE_PAREN);
    assert(frame[SYMBOL + token + 3] == PUNCTUATION_SEMICOLON);

    // Circuit names take priority over classical calls in an entry.
    long target = quantumName(frame, archive, members, CIRCUIT_NAME, token);
    long opcode = FLOW_APPLY;
    if (target < 0) {
      target = bodyLookup(frame, table, BODY_CALL, token, archive, names);
      assert(-1 < target);
      opcode = FLOW_CALL;
    }

    if (inverse) {
      opcode += 1;
    }

    return step(code, cursor, opcode, target, 0);
  }

  private long effect(
    borrow mut words frame,
    borrow mut words members,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long cursor,
    long token,
    long close
  ) {
    long word = frame[SYMBOL + token];
    if (word == TOKEN_ASSERT) {
      assert(token + 5 < close);
      assert(frame[SYMBOL + token + 3] == PUNCTUATION_ASSIGN);
      assert(frame[SYMBOL + token + 4] == PUNCTUATION_ASSIGN);
      assert(frame[POSITION + token + 3] + 1 == frame[POSITION + token + 4]);
      long global = bodyGlobal(frame, archive, token + 2);
      assert(-1 < global);
      long value = bodyImmediate(frame, table, archive, token + 5, close, TYPE_SIGNED);
      return step(code, cursor, FLOW_EXPECT, global, value);
    }

    if (word == TOKEN_PREPARE) {
      assert(token + 4 < close);
      long register = quantumName(frame, archive, members, REGISTER_NAME, token + 2);
      assert(-1 < register);
      assert(frame[SYMBOL + token + 3] == PUNCTUATION_COMMA);
      long basis = quantumInteger(frame, token + 4, close);
      return step(code, cursor, FLOW_PREPARE, register, basis);
    }

    assert(close == token + 2);
    if (word == TOKEN_COMMIT) {
      return step(code, cursor, FLOW_COMMIT, 0, 0);
    }

    assert(word != TOKEN_CHECKPOINT);
    return call(frame, members, table, archive, names, code, cursor, token, false);
  }

  private long measurement(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut bytes code,
    long cursor,
    long token
  ) {
    assert(frame[SYMBOL + token] != TOKEN_ASSERT);
    assert(frame[SYMBOL + token + 2] == TOKEN_MEASURE);
    assert(frame[SYMBOL + token + 3] == PUNCTUATION_OPEN_PAREN);
    assert(frame[SYMBOL + token + 5] == PUNCTUATION_CLOSE_PAREN);
    assert(frame[SYMBOL + token + 6] == PUNCTUATION_SEMICOLON);
    long register = quantumName(frame, archive, members, REGISTER_NAME, token + 4);
    long global = bodyGlobal(frame, archive, token);
    assert(-1 < register);
    assert(-1 < global);
    return step(code, cursor, FLOW_MEASURE, register, global);
  }

  /// Walk a reverse block from the closing brace. Each contained call
  /// takes four tokens and contributes one inverse step.
  public long writeSourceWorkflow(
    borrow mut words frame,
    borrow mut words members,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long start
  ) {
    long cursor = start + 4;
    long token = members[WORKFLOW_OPEN] + 1;
    long end = frame[MATE + token - 1];
    while (token < end) limit MAX_COMPILER_TOKENS {
      long word = frame[SYMBOL + token];
      assert(bodyIdentifier(word));
      long next = frame[SYMBOL + token + 1];
      if (word == TOKEN_REVERSE) {
        token += 1;
        if (next == PUNCTUATION_OPEN_BRACE) {
          long last = frame[MATE + token];
          long target = last;
          while (token + 1 < target) limit 1024 {
            target -= 4;
            assert(token < target);
            long name = frame[SYMBOL + target];
            assert(name != TOKEN_PREPARE);
            assert(name != TOKEN_ASSERT);
            assert(name != TOKEN_CHECKPOINT);
            assert(name != TOKEN_COMMIT);
            cursor = call(
              frame,
              members,
              table,
              archive,
              names,
              code,
              cursor,
              target,
              true
            );
          }

          token = last + 1;
        } else {
          assert(token + 3 < end);
          cursor = call(frame, members, table, archive, names, code, cursor, token, true);
          token += 4;
        }
      } else {
        if (next == PUNCTUATION_ASSIGN) {
          assert(token + 6 < end);
          cursor = measurement(frame, members, archive, code, cursor, token);
          token += 7;
        } else {
          assert(next == PUNCTUATION_OPEN_PAREN);
          long close = frame[MATE + token + 1];
          assert(close + 1 < end);
          assert(frame[SYMBOL + close + 1] == PUNCTUATION_SEMICOLON);
          cursor = effect(
            frame,
            members,
            table,
            archive,
            names,
            code,
            cursor,
            token,
            close
          );
          token = close + 2;
        }
      }
    }

    cursor = step(code, cursor, FLOW_HALT, 0, 0);
    long count = (cursor - start - 4) / 32;
    assert(writeUnsignedLittleEndian(code, start, count, 4) == start + 4);
    return cursor;
  }
}
