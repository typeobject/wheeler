//! Schedules typed expression products by operand and delimiter order.

module wheeler.compiler.closure.body_expressions;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.body_calls;
import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.result_slot_codegen;
import wheeler.compiler.source_scalars;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class BodyExpressions {
  // Every pending group owns at least one token. The stack can therefore
  // hold all the work for a scanner window, including nested arguments.
  private const long BEGIN = FRAME_ROWS;
  private const long END = BEGIN + MAX_COMPILER_TOKENS;
  private const long ACTION = END + MAX_COMPILER_TOKENS;
  private const long BASE = ACTION + MAX_COMPILER_TOKENS;
  /// First free word after the expression stack.
  public const long EXPRESSION_ROWS = BASE + MAX_COMPILER_TOKENS;

  private const long PARSE = -1;
  private const long NEGATE = -2;
  private const long INDEX = -3;
  private const long PROJECT = -4;
  private const long CALL = -5;

  private long precedence(long scalar) {
    if (scalar == PUNCTUATION_ASSIGN) {
      return 1;
    }

    if (scalar == PUNCTUATION_BANG) {
      return 1;
    }

    if (scalar == PUNCTUATION_LESS_THAN) {
      return 2;
    }

    if (scalar == PUNCTUATION_CARET) {
      return 3;
    }

    if (scalar == PUNCTUATION_AMPERSAND) {
      return 4;
    }

    if (scalar == PUNCTUATION_PLUS) {
      return 5;
    }

    if (scalar == PUNCTUATION_MINUS) {
      return 5;
    }

    if (scalar == PUNCTUATION_STAR) {
      return 6;
    }

    if (scalar == PUNCTUATION_SLASH) {
      return 6;
    }

    if (scalar == PUNCTUATION_PERCENT) {
      return 6;
    }

    return 0;
  }

  // Split at the rightmost weakest binary operator. A sign or bang at
  // the start of an operand belongs to that operand instead. Delimiters
  // already have mates, so an inner operator cannot split its parent.
  private long split(borrow mut words frame, long first, long end) {
    long weakest = 7;
    long selected = -1;
    long token = first;
    boolean operand = true;
    while (token < end) limit MAX_COMPILER_TOKENS {
      long symbol = frame[SYMBOL + token];
      long next = frame[MATE + token] + 1;
      assert(token < next);
      assert(next < end + 1);
      long rank = precedence(symbol);
      if (rank == 0) {
        operand = false;
      } else {
        if (operand == false) {
          if (rank < weakest + 1) {
            weakest = rank;
            selected = token;
          }

          if (rank == 1) {
            assert(next < end);
            assert(frame[SYMBOL + next] == PUNCTUATION_ASSIGN);
            assert(frame[POSITION + next] == frame[POSITION + token] + 1);
            next += 1;
          }
        }

        operand = true;
      }

      token = next;
    }

    return selected;
  }

  private long negate(borrow mut words frame, borrow mut bytes code, long input) {
    assert(frame[LOCAL_TYPE + input] == TYPE_BOOLEAN);
    long truth = bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_BOOLEAN, 1);
    return bodyOperation(frame, code, OPCODE_LOCAL_XOR, TYPE_BOOLEAN, input, truth);
  }

  private long binary(
    borrow mut words frame,
    borrow mut bytes code,
    long scalar,
    long left,
    long right
  ) {
    long type = frame[LOCAL_TYPE + left];
    assert(frame[LOCAL_TYPE + right] == type);
    if (precedence(scalar) == 1) {
      long equal = bodyOperation(frame, code, OPCODE_LOCAL_EQ, TYPE_BOOLEAN, left, right);
      if (scalar == PUNCTUATION_BANG) {
        return negate(frame, code, equal);
      }

      return equal;
    }

    long opcode = resultOperation(scalar);
    if (opcode == OPCODE_LOCAL_XOR) {
      assert(type < TYPE_BOOLEAN + 1);
    } else {
      assert(type == TYPE_SIGNED);
      if (opcode == OPCODE_LOCAL_LT) {
        type = TYPE_BOOLEAN;
      }
    }

    return bodyOperation(frame, code, opcode, type, left, right);
  }

  private long readName(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long token
  ) {
    long constant = bodyLookup(frame, table, BODY_CONSTANT, token, archive, archive);
    if (-1 < constant) {
      long scalar = table[BODY_SCALAR + constant];
      return bodyLoad(frame, code, OPCODE_LOCAL_CONST, scalar, table[BODY_VALUE + constant]);
    }

    assert(constant == -1);
    assert(frame[QUALIFIER + token] == -1);
    long local = bodyLocal(frame, archive, token);
    if (-1 < local) {
      long type = frame[LOCAL_TYPE + local];
      if (bodyOwned(type)) {
        return local;
      }

      long copy = bodyLoad(frame, code, OPCODE_LOCAL_MOVE, type, local);
      set(frame, READ_ORIGIN + copy, local);
      return copy;
    }

    long global = bodyGlobal(frame, archive, token);
    assert(-1 < global);
    return bodyLoad(frame, code, OPCODE_LOCAL_LOAD_GLOBAL, TYPE_SIGNED, global);
  }

  private long atom(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long first,
    long end
  ) {
    long word = frame[SYMBOL + first];
    long literal = 0;
    if (word == PUNCTUATION_MINUS) {
      literal = TYPE_SIGNED;
    }

    if (word == NUMBER_TOKEN) {
      literal = TYPE_SIGNED;
    }

    if (word == TOKEN_TRUE) {
      literal = TYPE_BOOLEAN;
    }

    if (word == TOKEN_FALSE) {
      literal = TYPE_BOOLEAN;
    }

    if (0 < literal) {
      long value = bodyImmediate(frame, table, archive, first, end, literal);
      return bodyLoad(frame, code, OPCODE_LOCAL_CONST, literal, value);
    }

    assert(end == frame[REFERENCE + first] + 1);

    if (word == TOKEN_DONE_VALUE) {
      return bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_DONE, 0);
    }

    return readName(frame, table, archive, code, first);
  }

  private long project(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview strings,
    borrow mut bytes code,
    long input,
    long name
  ) {
    long type = frame[LOCAL_TYPE + input];
    assert((type & TYPE_KIND_MASK) == TYPE_RECORD);
    long slot = bodyMember(
      table,
      type,
      strings,
      archive,
      frame[POSITION + name],
      frame[TOKEN_SIZE + name]
    );
    assert(-1 < slot);
    long row = bodyDescriptor(table, type);
    long field = table[BODY_CHILD + row] + slot;
    return bodyOperation(
      frame,
      code,
      OPCODE_RECORD_GET,
      table[FIELD_TYPE + field],
      input,
      slot
    );
  }

  private void push(borrow mut words frame, long row, long first, long end) {
    assert(row < MAX_COMPILER_TOKENS);
    assert(first < end);
    set(frame, BEGIN + row, first);
    set(frame, END + row, end);
    set(frame, ACTION + row, PARSE);
  }

  // Push in reverse so a left operand finishes before the next starts.
  // The parent remembers where the results of its own arguments begin.
  private long pushArguments(borrow mut words frame, long row, long open, long close) {
    long last = close;
    long token = close - 1;
    while (open < token) limit MAX_COMPILER_TOKENS {
      if (frame[SYMBOL + token] == PUNCTUATION_COMMA) {
        row += 1;
        push(frame, row, token + 1, last);
        last = token;
      }

      long previous = frame[MATE + token] - 1;
      assert(previous < token);
      token = previous;
    }

    if (open + 1 < close) {
      row += 1;
      push(frame, row, open + 1, last);
    }

    return row;
  }

  private long schedule(borrow mut words frame, long row, long first, long end) {
    long operator = split(frame, first, end);
    if (-1 < operator) {
      long symbol = frame[SYMBOL + operator];
      set(frame, ACTION + row, symbol);
      long right = operator + 1;
      if (precedence(symbol) == 1) {
        right += 1;
      }

      push(frame, row + 1, right, end);
      push(frame, row + 2, first, operator);
      return row + 2;
    }

    if (frame[SYMBOL + first] == PUNCTUATION_BANG) {
      set(frame, ACTION + row, NEGATE);
      push(frame, row + 1, first + 1, end);
      return row + 1;
    }

    long close = end - 1;
    long open = frame[MATE + close];
    if (frame[SYMBOL + close] == PUNCTUATION_CLOSE_PAREN) {
      assert(first - 1 < open);
      if (open == first) {
        push(frame, row, first + 1, close);
        return row;
      }

      set(frame, ACTION + row, CALL);
      if (frame[SYMBOL + first] == TOKEN_NEW) {
        if (frame[SYMBOL + first + 1] == TOKEN_REGION) {
          // Both capacities are immediates on REGION_NEW.
          return row;
        }
      }

      return pushArguments(frame, row, open, close);
    }

    if (frame[SYMBOL + close] == PUNCTUATION_CLOSE_SQUARE) {
      assert(first < open);
      set(frame, ACTION + row, INDEX);
      push(frame, row + 1, open + 1, close);
      push(frame, row + 2, first, open);
      return row + 2;
    }

    if (first + 1 < close) {
      if (frame[SYMBOL + close - 1] == PUNCTUATION_DOT) {
        set(frame, ACTION + row, PROJECT);
        push(frame, row + 1, first, close - 1);
        return row + 1;
      }
    }

    return -1;
  }

  private long complete(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long row,
    long base,
    long count
  ) {
    long action = frame[ACTION + row];
    long close = frame[END + row] - 1;
    if (action == CALL) {
      return bodyCall(
        frame,
        table,
        archive,
        names,
        strings,
        code,
        frame[BEGIN + row],
        frame[MATE + close],
        base,
        count
      );
    }

    long input = frame[OPERAND + base];
    if (action == NEGATE) {
      return negate(frame, code, input);
    }

    if (action == PROJECT) {
      return project(frame, table, archive, strings, code, input, close);
    }

    assert(count == 2);
    long right = frame[OPERAND + base + 1];
    if (action == INDEX) {
      return bodyIndex(frame, table, code, input, right);
    }

    return binary(frame, code, action, input, right);
  }

  /// Ordinary bodies use the immediate assertion only for a global and
  /// a signed literal. Named constants still follow expression order.
  public boolean literalStateAssertion(
    borrow mut words frame,
    borrow byteview archive,
    long first,
    long end
  ) {
    if (end < first + 7) {
      return false;
    }

    if (frame[SYMBOL + first + 3] != PUNCTUATION_ASSIGN) {
      return false;
    }

    if (frame[SYMBOL + first + 4] != PUNCTUATION_ASSIGN) {
      return false;
    }

    long value = first + 5;
    if (frame[SYMBOL + value] == PUNCTUATION_MINUS) {
      value += 1;
    }

    if (value + 2 != end) {
      return false;
    }

    if (frame[SYMBOL + value] != NUMBER_TOKEN) {
      return false;
    }

    return -1 < bodyGlobal(frame, archive, first + 2);
  }

  /// A reversible state update encodes a single immediate. Loading the
  /// global into a temporary would leave the inverse without its source.
  public void writeImmediateState(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long first,
    long end
  ) {
    long name = first;
    long opcode = OPCODE_EXPECT_EQ;
    if (frame[SYMBOL + first] == TOKEN_ASSERT) {
      assert(first + 6 < end);
      assert(frame[SYMBOL + first + 1] == PUNCTUATION_OPEN_PAREN);
      assert(frame[MATE + first + 1] == end - 1);
      name += 2;
      assert(frame[SYMBOL + name + 1] == PUNCTUATION_ASSIGN);
      end -= 1;
    } else {
      assert(first + 3 < end);
      long operation = frame[SYMBOL + name + 1];
      opcode = OPCODE_ADD_CONST;
      if (operation == PUNCTUATION_MINUS) {
        opcode = OPCODE_SUB_CONST;
      } else {
        if (operation == PUNCTUATION_CARET) {
          opcode = OPCODE_XOR_CONST;
        } else {
          assert(operation == PUNCTUATION_PLUS);
        }
      }
    }

    assert(frame[POSITION + name + 1] + 1 == frame[POSITION + name + 2]);
    assert(frame[SYMBOL + name + 2] == PUNCTUATION_ASSIGN);
    long global = bodyGlobal(frame, archive, name);
    assert(-1 < global);
    long value = bodyImmediate(frame, table, archive, name + 3, end, TYPE_SIGNED);
    bodyInstruction(frame, writeBinary(code, frame[CODE_END], opcode, global, value));
  }

  // Only a parameter survives a reversal. A name that resolves to a
  // constant uses the immediate form even if a parameter has that name.
  private long preserved(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    long token,
    long end,
    long type
  ) {
    if (token + 1 != end) {
      return -1;
    }

    if (bodyIdentifier(frame[SYMBOL + token]) == false) {
      return -1;
    }

    if (bodyLookup(frame, table, BODY_CONSTANT, token, archive, archive) != -1) {
      return -1;
    }

    long local = bodyLocal(frame, archive, token);
    if (-1 < local) {
      assert(frame[LOCAL_TYPE + local] == type);
    }

    return local;
  }

  private long fillResult(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long first,
    long end,
    boolean binding,
    boolean publish
  ) {
    long slot = frame[LOCAL_END];
    long cursor = frame[CODE_END];
    long type = frame[EXPECTED_TYPE];
    long depth = resultGrouping(frame, first, end);
    first += depth;
    end -= depth;
    long token = split(frame, first, end);
    if (token < 0) {
      assert(binding == false);
      long source = preserved(frame, table, archive, first, end, type);
      if (-1 < source) {
        return writeResultSlotSourceBody(code, cursor, slot, source);
      }

      long constant = bodyImmediate(frame, table, archive, first, end, type);
      return writeResultSlotBody(code, cursor, slot, constant);
    }

    assert(type == TYPE_SIGNED);
    long lhs = resultGrouping(frame, first, token);
    long left = preserved(frame, table, archive, first + lhs, token - lhs, type);
    assert(-1 < left);
    long operation = resultOperation(frame[SYMBOL + token]);
    assert(-1 < operation);
    assert(operation != OPCODE_LOCAL_LT);

    long rhs = resultGrouping(frame, token + 1, end);
    long start = token + 1 + rhs;
    end -= rhs;
    long right = preserved(frame, table, archive, start, end, type);
    if (-1 < right) {
      if (publish) {
        return writeResultSlotBinarySourcesBody(code, cursor, slot, left, operation, right);
      }
    } else {
      long amount = bodyImmediate(frame, table, archive, start, end, type);
      if (publish) {
        return writeResultSlotBinaryBody(code, cursor, slot, left, operation, amount);
      }
    }

    return cursor;
  }

  private long namedResult(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long first,
    long end
  ) {
    long name = returnedBinding(frame, table, archive, first, end);
    long next = frame[CODE_END];
    while (frame[SYMBOL + first] == TOKEN_LONG) limit MAX_COMPILER_TOKENS {
      assert(first + 3 < name);
      boolean selected = selectsBinding(frame, archive, first + 1, name);
      first += 3;
      long stop = first;
      while (frame[SYMBOL + stop] != PUNCTUATION_SEMICOLON) limit MAX_COMPILER_TOKENS {
        assert(stop < name);
        stop += 1;
      }

      long cursor = fillResult(frame, table, archive, code, first, stop, true, selected);
      if (selected) {
        next = cursor;
      }

      first = stop + 1;
    }

    assert(frame[SYMBOL + first] == TOKEN_RETURN);
    assert(first + 1 + resultGrouping(frame, first + 1, end - 1) == name);
    assert(frame[CODE_END] < next);
    return next;
  }

  /// A reversible value lives in a presence bit and a payload immediately
  /// after the parameters. Both directions fill and return that same slot.
  public void writeBodyResult(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow mut bytes code,
    long first,
    long end
  ) {
    assert(first + 2 < end);
    assert(frame[SYMBOL + end - 1] == PUNCTUATION_SEMICOLON);
    long type = frame[EXPECTED_TYPE];
    if (type != TYPE_SIGNED) {
      assert(type == TYPE_BOOLEAN);
    }

    long slot = frame[LOCAL_END];
    long next = -1;
    if (frame[SYMBOL + first] == TOKEN_RETURN) {
      next = fillResult(frame, table, archive, code, first + 1, end - 1, false, true);
    } else {
      assert(type == TYPE_SIGNED);
      next = namedResult(frame, table, archive, code, first, end);
    }

    assert(bodyTemporary(frame, TYPE_BOOLEAN) == slot);
    assert(bodyTemporary(frame, type) == slot + 1);
    bodyInstruction(frame, next);
    set(frame, BODY_PC, 2);
  }

  /// Reduce a complete token range to a typed local or a void call. Every
  /// token can schedule at most one operation and complete it once.
  public long bodyExpression(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long start,
    long limitToken
  ) {
    assert(-1 < start);
    assert(limitToken < frame[TOKEN_END] + 1);
    long row = 0;
    long values = 0;
    push(frame, row, start, limitToken);
    while (-1 < row) limit 8192 {
      long result = -1;
      if (frame[ACTION + row] == PARSE) {
        long first = frame[BEGIN + row];
        long end = frame[END + row];
        set(frame, BASE + row, values);
        long next = schedule(frame, row, first, end);
        if (-1 < next) {
          row = next;
          continue;
        }

        result = atom(frame, table, archive, code, first, end);
      } else {
        long base = frame[BASE + row];
        result = complete(
          frame,
          table,
          archive,
          names,
          strings,
          code,
          row,
          base,
          values - base
        );
        values = base;
      }

      if (row == 0) {
        assert(values == 0);
        return result;
      }

      assert(-1 < result);
      set(frame, OPERAND + values, result);
      values += 1;
      row -= 1;
    }

    return -1;
  }
}
