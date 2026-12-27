//! Transfers evaluated arguments to contiguous call and constructor windows.

module wheeler.compiler.closure.body_calls;

import wheeler.compiler.call_arguments;
import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class BodyCalls {
  private boolean viewOf(long type, long owner, long loan) {
    if (type == owner) {
      return true;
    }

    return type == loan;
  }

  private boolean byteSource(long type) {
    if (type == TYPE_BYTE_VIEW) {
      return true;
    }

    return viewOf(type, TYPE_BYTES, TYPE_BYTES_BORROW);
  }

  private long transfer(long type, long actual) {
    if (type != actual) {
      if (type == TYPE_BYTE_VIEW) {
        assert(byteSource(actual));
      } else {
        if (type == TYPE_UTF8_BORROW) {
          assert(actual == TYPE_UTF8);
        } else {
          if (type == TYPE_REGION_BORROW) {
            assert(actual == TYPE_REGION);
          } else {
            if (type == TYPE_LONG_MAP_BORROW) {
              assert(actual == TYPE_LONG_MAP);
            } else {
              if (type == TYPE_WORDS_BORROW) {
                assert(actual == TYPE_WORDS);
              } else {
                assert(type == TYPE_BYTES_BORROW);
                assert(actual == TYPE_BYTES);
              }
            }
          }
        }
      }
    }

    if (bodyOwned(type)) {
      return OPCODE_OWNED_MOVE;
    }

    return callArgumentOpcode(type);
  }

  private boolean mutableLoan(long type) {
    if (type < TYPE_LONG_MAP_BORROW) {
      return false;
    }

    return type < TYPE_REGION_BORROW + 1;
  }

  // Exclusive arguments must name distinct owners. Two reads of one
  // borrowed parameter have different temporaries and the same origin.
  private long arguments(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long target,
    long first,
    long count
  ) {
    assert(count == table[BODY_ARITY + target]);
    if (count == 0) {
      return 0;
    }

    long base = frame[LOCAL_END];
    long parameter = BODY_PARAMETER + table[BODY_FIRST + target];
    long index = 0;
    while (index < count) limit MAX_CALLABLE_PARAMETERS {
      long source = frame[OPERAND + first + index];
      long type = table[parameter + index];
      if (mutableLoan(type)) {
        long earlier = 0;
        while (earlier < index) limit MAX_CALLABLE_PARAMETERS {
          if (mutableLoan(table[parameter + earlier])) {
            long previous = frame[OPERAND + first + earlier];
            assert(frame[READ_ORIGIN + previous] != frame[READ_ORIGIN + source]);
          }

          earlier += 1;
        }
      }

      long opcode = transfer(type, frame[LOCAL_TYPE + source]);
      assert(bodyLoad(frame, code, opcode, type, source) == base + index);
      index += 1;
    }

    return base;
  }

  private long invoke(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long target,
    long first,
    long count,
    boolean qualified
  ) {
    assert(-1 < target);
    long effect = table[BODY_EFFECT + target];
    assert(effect != MEMBER_ENTRY);
    long base = arguments(frame, table, code, target, first, count);
    long type = table[BODY_RESULT + target];
    if (type == 0) {
      if (count == 0) {
        if (qualified == false) {
          bodyInstruction(frame, writeUnary(code, frame[CODE_END], OPCODE_CALL, target));
          return -1;
        }
      }

      long end = writeTernary(code, frame[CODE_END], OPCODE_CALL_VOID, target, base, count);
      bodyInstruction(frame, end);
      return -1;
    }

    long slot = frame[LOCAL_END];
    long opcode = OPCODE_CALL_VALUE;
    long result = slot;
    if (effect == MEMBER_REV) {
      opcode = OPCODE_CALL_RESULT_SLOT;
      assert(bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_BOOLEAN, 0) == slot);
      result = bodyLoad(frame, code, OPCODE_LOCAL_CONST, type, 0);
    } else {
      result = bodyTemporary(frame, type);
    }

    bodyInstruction(
      frame,
      writeQuaternary(code, frame[CODE_END], opcode, target, base, count, slot)
    );
    return result;
  }

  /// Only an unqualified empty call statement names a history operation.
  /// A variable, an expression or a call with arguments uses ordinary lookup.
  public long historyOpcode(borrow mut words frame, long token, long end) {
    long word = frame[SYMBOL + token];
    long opcode = OPCODE_CHECKPOINT;
    if (word != TOKEN_CHECKPOINT) {
      if (word != TOKEN_COMMIT) {
        return -1;
      }

      opcode = OPCODE_COMMIT;
    }

    if (end < token + 4) {
      return -1;
    }

    if (frame[SYMBOL + token + 1] != PUNCTUATION_OPEN_PAREN) {
      return -1;
    }

    if (frame[MATE + token + 1] != token + 2) {
      return -1;
    }

    assert(frame[SYMBOL + token + 3] == PUNCTUATION_SEMICOLON);
    return opcode;
  }

  /// A call in a reversible body must have an inverse of its own. Only
  /// a void method with no arguments can run without a transfer window.
  public void writeReversibleCall(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long token,
    long opcode
  ) {
    assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN);
    assert(frame[SYMBOL + token + 2] == PUNCTUATION_CLOSE_PAREN);
    assert(frame[SYMBOL + token + 3] == PUNCTUATION_SEMICOLON);
    long target = bodyLookup(frame, table, BODY_CALL, token, archive, names);
    assert(-1 < target);
    assert(reversibleMethod(table[BODY_EFFECT + target]));
    assert(table[BODY_ARITY + target] == 0);
    assert(table[BODY_RESULT + target] == 0);
    bodyInstruction(frame, writeUnary(code, frame[CODE_END], opcode, target));
  }

  /// A local or a function may also be named reverse. Only a method
  /// name or an opening brace after the word starts an inverse call.
  public boolean startsReverseCall(borrow mut words frame, long token) {
    if (frame[SYMBOL + token] != TOKEN_REVERSE) {
      return false;
    }

    long next = frame[SYMBOL + token + 1];
    if (next == PUNCTUATION_OPEN_BRACE) {
      return true;
    }

    return bodyIdentifier(next);
  }

  /// A reverse block names the original calls in forward order. Each
  /// occupies four tokens, so walk backwards from the matching brace.
  public long writeReverseCalls(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut bytes code,
    long first,
    long end
  ) {
    assert(first < end);
    if (frame[SYMBOL + first] != PUNCTUATION_OPEN_BRACE) {
      assert(first + 3 < end);
      writeReversibleCall(frame, table, archive, names, code, first, OPCODE_UNCALL);
      return first + 4;
    }

    long close = frame[MATE + first];
    assert(close < end);
    long token = close;
    while (first + 1 < token) limit 1024 {
      token -= 4;
      assert(first < token);
      writeReversibleCall(frame, table, archive, names, code, token, OPCODE_UNCALL);
    }

    return close + 1;
  }

  private long construct(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long type,
    long arm,
    long first,
    long count
  ) {
    long row = bodyDescriptor(table, type);
    long field = table[BODY_CHILD + row];
    long width = table[BODY_WIDTH + row];
    long kind = type & TYPE_KIND_MASK;
    if (kind == TYPE_VARIANT) {
      assert(-1 < arm);
      assert(arm < width);
      long selected = field + arm;
      field = table[ARM_FIRST + selected];
      width = table[ARM_WIDTH + selected];
    } else {
      assert(arm == -1);
    }

    assert(count == width);
    long base = frame[LOCAL_END];
    long index = 0;
    while (index < count) limit INTERPRETER_LOCAL_WIDTH {
      long source = frame[OPERAND + first + index];
      long expected = table[FIELD_TYPE + field];
      assert(frame[LOCAL_TYPE + source] == expected);
      assert(bodyLoad(frame, code, OPCODE_LOCAL_MOVE, expected, source) == base + index);
      if (kind != TYPE_ARRAY) {
        field += 1;
      }

      index += 1;
    }

    long result = bodyTemporary(frame, type);
    long id = type & TYPE_DESCRIPTOR_MASK;
    long cursor = frame[CODE_END];
    if (kind == TYPE_VARIANT) {
      cursor = writeQuinary(code, cursor, OPCODE_VARIANT_NEW, result, id, arm, base, count);
    } else {
      long opcode = OPCODE_RECORD_NEW;
      if (kind == TYPE_ARRAY) {
        opcode = OPCODE_ARRAY_NEW;
      } else {
        assert(kind == TYPE_RECORD);
      }

      cursor = writeQuaternary(code, cursor, opcode, result, id, base, count);
    }

    bodyInstruction(frame, cursor);
    return result;
  }

  private long constructor(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long open,
    long first,
    long count
  ) {
    if (frame[SYMBOL + token] == TOKEN_REGION) {
      assert(open == token + 1);
      assert(frame[MATE + open] == open + 4);
      assert(frame[SYMBOL + open + 2] == PUNCTUATION_COMMA);
      long size = bodyImmediate(frame, table, archive, open + 1, open + 2, TYPE_SIGNED);
      long objects = bodyImmediate(frame, table, archive, open + 3, open + 4, TYPE_SIGNED);
      assert(0 < size);
      assert(size < 1073741825);
      assert(0 < objects);
      assert(objects < 65536);
      return bodyOperation(frame, code, OPCODE_REGION_NEW, TYPE_REGION, size, objects);
    }

    long type = bodyType(frame, table, token, archive, strings);
    long after = afterBodyType(frame, token);
    long arm = -1;
    if (after != open) {
      assert(after + 2 == open);
      assert(frame[SYMBOL + after] == PUNCTUATION_DOT);
      assert((type & TYPE_KIND_MASK) == TYPE_VARIANT);
      arm = bodyMember(
        table,
        type,
        strings,
        archive,
        frame[POSITION + after + 1],
        frame[TOKEN_SIZE + after + 1]
      );
    }

    return construct(frame, table, code, type, arm, first, count);
  }

  /// Indexing operates directly on the evaluated source and index. It
  /// needs no argument moves, including when the index is itself a call.
  public long bodyIndex(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long source,
    long index
  ) {
    assert(frame[LOCAL_TYPE + index] == TYPE_SIGNED);
    long type = frame[LOCAL_TYPE + source];
    long opcode = OPCODE_WORDS_GET;
    long result = TYPE_SIGNED;
    if (byteSource(type)) {
      opcode = OPCODE_BYTES_GET;
    } else {
      if (viewOf(type, TYPE_WORDS, TYPE_WORDS_BORROW) == false) {
        long row = bodyDescriptor(table, type);
        result = table[FIELD_TYPE + table[BODY_CHILD + row]];
        if ((type & TYPE_KIND_MASK) == TYPE_ARRAY) {
          opcode = OPCODE_ARRAY_GET;
        } else {
          assert((type & TYPE_KIND_MASK) == TYPE_SLICE);
          opcode = OPCODE_SLICE_GET;
        }
      }
    }

    return bodyOperation(frame, code, opcode, result, source, index);
  }

  private boolean utf8Source(long type) {
    if (byteSource(type)) {
      return true;
    }

    return viewOf(type, TYPE_UTF8, TYPE_UTF8_BORROW);
  }

  private long unary(
    borrow mut words frame,
    borrow mut bytes code,
    long word,
    long source,
    long type
  ) {
    if (word == TOKEN_DROP) {
      assert(bodyOwned(type));
      long opcode = OPCODE_BUFFER_DROP;
      if (type == TYPE_REGION) {
        opcode = OPCODE_REGION_DROP;
      }

      bodyInstruction(frame, writeUnary(code, frame[CODE_END], opcode, source));
      return -1;
    }

    if (word == TOKEN_FREEZE_UTF8) {
      assert(type == TYPE_BYTES);
      return bodyLoad(frame, code, OPCODE_UTF8_FREEZE, TYPE_UTF8, source);
    }

    if (word == TOKEN_BUFFER_LENGTH) {
      if (viewOf(type, TYPE_WORDS, TYPE_WORDS_BORROW) == false) {
        assert(utf8Source(type));
      }

      return bodyLoad(frame, code, OPCODE_BUFFER_LENGTH, TYPE_SIGNED, source);
    }

    assert(utf8Source(type));
    if (word == TOKEN_UTF8_VALID) {
      return bodyLoad(frame, code, OPCODE_UTF8_VALID, TYPE_BOOLEAN, source);
    }

    assert(word == TOKEN_UTF8_COUNT);
    return bodyLoad(frame, code, OPCODE_UTF8_COUNT, TYPE_SIGNED, source);
  }

  private long binary(
    borrow mut words frame,
    borrow mut bytes code,
    long word,
    long source,
    long type,
    long index
  ) {
    assert(frame[LOCAL_TYPE + index] == TYPE_SIGNED);
    if (word == TOKEN_SET_OUTPUT_LENGTH) {
      assert(type == TYPE_BYTES_BORROW);
      bodyInstruction(
        frame,
        writeBinary(code, frame[CODE_END], OPCODE_OUTPUT_LENGTH, source, index)
      );
      return -1;
    }

    long result = TYPE_SIGNED;
    long opcode = -1;
    if (word == TOKEN_ROTATE_RIGHT_32) {
      assert(type == TYPE_SIGNED);
      opcode = OPCODE_LOCAL_ROTR32;
    }

    if (word == TOKEN_UTF8_SCALAR) {
      assert(utf8Source(type));
      opcode = OPCODE_UTF8_SCALAR;
    }

    if (word == TOKEN_UTF8_WIDTH) {
      assert(utf8Source(type));
      opcode = OPCODE_UTF8_WIDTH;
    }

    if (word == TOKEN_MAP_GET) {
      assert(viewOf(type, TYPE_LONG_MAP, TYPE_LONG_MAP_BORROW));
      opcode = OPCODE_MAP_GET;
    }

    if (word == TOKEN_MAP_HAS) {
      assert(viewOf(type, TYPE_LONG_MAP, TYPE_LONG_MAP_BORROW));
      opcode = OPCODE_MAP_HAS;
      result = TYPE_BOOLEAN;
    }

    if (opcode < 0) {
      assert(viewOf(type, TYPE_REGION, TYPE_REGION_BORROW));
      if (word == TOKEN_ALLOCATE) {
        result = TYPE_WORDS;
        opcode = OPCODE_WORDS_ALLOC;
      } else {
        if (word == TOKEN_ALLOCATE_BYTES) {
          result = TYPE_BYTES;
          opcode = OPCODE_BYTES_ALLOC;
        } else {
          assert(word == TOKEN_ALLOCATE_MAP);
          result = TYPE_LONG_MAP;
          opcode = OPCODE_MAP_ALLOC;
        }
      }
    }

    return bodyOperation(frame, code, opcode, result, source, index);
  }

  /// Expand raw ASCII exactly as a series of byte stores. The caller has
  /// already evaluated the buffer and offset once, even for an empty string.
  public void writeBodyAscii(
    borrow mut words frame,
    borrow byteview archive,
    borrow mut bytes code,
    long buffer,
    long offset,
    long token
  ) {
    assert(-1 < buffer);
    assert(-1 < offset);
    assert(viewOf(frame[LOCAL_TYPE + buffer], TYPE_BYTES, TYPE_BYTES_BORROW));
    assert(frame[LOCAL_TYPE + offset] == TYPE_SIGNED);
    assert(frame[SYMBOL + token] == ASCII_TOKEN);
    long start = frame[POSITION + token] + 1;
    long size = frame[TOKEN_SIZE + token] - 2;
    long index = 0;
    while (index < size) limit INTERPRETER_LOCAL_WIDTH {
      long at = offset;
      if (0 < index) {
        long step = bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_SIGNED, index);
        at = bodyOperation(frame, code, OPCODE_LOCAL_ADD, TYPE_SIGNED, offset, step);
      }

      long octet = archive[start + index];
      assert(octet != 34);
      long value = bodyLoad(frame, code, OPCODE_LOCAL_CONST, TYPE_SIGNED, octet);
      bodyInstruction(
        frame,
        writeTernary(code, frame[CODE_END], OPCODE_BYTES_SET, buffer, at, value)
      );
      index += 1;
    }
  }

  private long intrinsic(
    borrow mut words frame,
    borrow mut words table,
    borrow mut bytes code,
    long word,
    long first,
    long count
  ) {
    assert(0 < count);
    long source = frame[OPERAND + first];
    long type = frame[LOCAL_TYPE + source];
    if (count == 1) {
      return unary(frame, code, word, source, type);
    }

    long index = frame[OPERAND + first + 1];
    if (count == 2) {
      return binary(frame, code, word, source, type, index);
    }

    assert(count == 3);
    long value = frame[OPERAND + first + 2];
    assert(frame[LOCAL_TYPE + index] == TYPE_SIGNED);
    assert(frame[LOCAL_TYPE + value] == TYPE_SIGNED);
    if (word == TOKEN_SLICE) {
      // The origin fixes the element type. The slice descriptor can come
      // from a helper parameter in another module.
      assert((type & TYPE_KIND_MASK) == TYPE_ARRAY);
      long row = bodyDescriptor(table, type);
      long element = table[FIELD_TYPE + table[BODY_CHILD + row]];
      long sliceType = bodySequence(table, element, /* extent= */ 0);
      long id = sliceType & TYPE_DESCRIPTOR_MASK;
      long local = bodyTemporary(frame, sliceType);
      long cursor = writeQuinary(
        code,
        frame[CODE_END],
        OPCODE_SLICE_NEW,
        local,
        id,
        source,
        index,
        value
      );
      bodyInstruction(frame, cursor);
      return local;
    }

    long opcode = OPCODE_WORDS_SET;
    if (word == TOKEN_SET) {
      assert(viewOf(type, TYPE_WORDS, TYPE_WORDS_BORROW));
    } else {
      if (word == TOKEN_SET_BYTE) {
        assert(viewOf(type, TYPE_BYTES, TYPE_BYTES_BORROW));
        opcode = OPCODE_BYTES_SET;
      } else {
        assert(word == TOKEN_PUT);
        assert(viewOf(type, TYPE_LONG_MAP, TYPE_LONG_MAP_BORROW));
        opcode = OPCODE_MAP_PUT;
      }
    }

    bodyInstruction(
      frame,
      writeTernary(code, frame[CODE_END], opcode, source, index, value)
    );
    return -1;
  }

  /// The closing delimiter fixes the argument count. Each nested call has
  /// already collapsed to one local, so its transfers precede the parent's.
  public long bodyCall(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long token,
    long open,
    long first,
    long count
  ) {
    if (frame[SYMBOL + token] == TOKEN_NEW) {
      return constructor(
        frame,
        table,
        archive,
        strings,
        code,
        token + 1,
        open,
        first,
        count
      );
    }

    assert(frame[REFERENCE + token] + 1 == open);
    long target = bodyLookup(frame, table, BODY_CALL, token, archive, names);
    if (target == -1) {
      assert(frame[QUALIFIER + token] == -1);
      return intrinsic(frame, table, code, frame[SYMBOL + token], first, count);
    }

    return invoke(frame, table, code, target, first, count, -1 < frame[QUALIFIER + token]);
  }
}
