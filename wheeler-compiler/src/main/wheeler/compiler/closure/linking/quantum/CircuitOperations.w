//! Bind circuit operands once before expanding calls into the final section.

module wheeler.compiler.closure.circuit_operations;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.gate_angles;
import wheeler.compiler.closure.quantum_members;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.quantum_forms;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;

classical class CircuitOperations {
  /// Each non-call operation starts with its opcode and field count.
  public const long FIELD_UNIT = 4294967296;
  /// Register ID for each circuit. A call cannot establish this ID.
  public const long CIRCUIT_REGISTER = 0;
  /// Every operation uses fewer words than its source uses tokens.
  public const long OPERATION_START = QUANTUM_ROWS;
  /// Past the last word in a circuit, before call expansion.
  public const long OPERATION_END = OPERATION_START + QUANTUM_ROWS;
  private const long FIRST = OPERATION_END + QUANTUM_ROWS;
  /// Size of the three columns and the direct operation pool.
  public const long OPERATION_ROWS = FIRST + MAX_COMPILER_TOKENS;

  // Gate names alone ignore ASCII case. Keep a leading one so the
  // packed bytes identify both the spelling and its exact length.
  private long gateId(borrow mut words frame, borrow byteview archive, long token) {
    long start = frame[POSITION + token];
    long size = frame[TOKEN_SIZE + token];
    assert(size < 7);
    long code = 1;
    long index = 0;
    while (index < size) limit 6 {
      long letter = archive[start + index];
      if (64 < letter) {
        if (letter < 91) {
          letter += 32;
        }
      }

      assert(96 < letter);
      assert(letter < 123);
      code = code * 128 + letter;
      index += 1;
    }

    if (code == 232) {
      return GATE_H;
    }

    if (code == 248) {
      return GATE_X;
    }

    if (code == 250) {
      return GATE_Z;
    }

    if (code == 64644217317) {
      return GATE_PHASE;
    }

    if (code == 7829945088485) {
      return GATE_CPHASE;
    }

    if (code == 477870068) {
      return GATE_CNOT;
    }

    if (code == 29178) {
      return GATE_CZ;
    }

    assert(code == 511570160);
    return GATE_SWAP;
  }

  private void bindRegister(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words products,
    long circuit,
    long token
  ) {
    long id = quantumName(frame, archive, members, REGISTER_NAME, token);
    assert(-1 < id);
    long row = CIRCUIT_REGISTER + circuit;
    if (products[row] < 0) {
      set(products, row, id);
    }

    assert(products[row] == id);
  }

  private long qubit(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words products,
    long circuit,
    long token,
    long field,
    long end
  ) {
    assert(token + 3 < end);
    bindRegister(frame, members, archive, products, circuit, token);
    assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_SQUARE);
    long close = frame[MATE + token + 1];
    assert(close < end);
    set(products, field, quantumInteger(frame, token + 2, close));
    return close + 1;
  }

  private long gate(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words products,
    long circuit,
    long first,
    long end,
    long row
  ) {
    long id = gateId(frame, archive, first);
    long fields = gateFields(id);
    set(products, row, Q_GATE + FIELD_UNIT * fields);
    set(products, row + 1, id);
    long token = qubit(frame, members, archive, products, circuit, first + 2, row + 2, end);
    if (GATE_PHASE < id) {
      assert(frame[SYMBOL + token] == PUNCTUATION_COMMA);
      token = qubit(frame, members, archive, products, circuit, token + 1, row + 3, end);
    }

    if (gateAngle(id)) {
      assert(frame[SYMBOL + token] == PUNCTUATION_COMMA);
      set(products, row + fields, gateAngleBits(frame, archive, token + 1, end));
    } else {
      assert(token == end);
    }

    return row + fields + 1;
  }

  private long conditional(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words products,
    long circuit,
    long first,
    long end,
    long row
  ) {
    long comma = first + 1;
    if (frame[SYMBOL + first] == PUNCTUATION_MINUS) {
      comma += 1;
    }

    assert(comma + 5 < end);
    assert(frame[SYMBOL + comma] == PUNCTUATION_COMMA);
    assert(frame[SYMBOL + comma + 2] == PUNCTUATION_COMMA);
    assert(frame[SYMBOL + comma + 4] == PUNCTUATION_COMMA);
    set(products, row, Q_CONDITIONAL + 4 * FIELD_UNIT);
    set(products, row + 1, quantumInteger(frame, first, comma));
    long expected = frame[SYMBOL + comma + 1];
    if (expected == TOKEN_TRUE) {
      set(products, row + 2, 1);
    } else {
      assert(expected == TOKEN_FALSE);
    }

    // The source profile permits X and Z for single-qubit feedback.
    long id = gateId(frame, archive, comma + 3);
    if (id != GATE_X) {
      assert(id == GATE_Z);
    }

    set(products, row + 3, id);
    assert(
      qubit(frame, members, archive, products, circuit, comma + 5, row + 4, end) == end
    );
    return row + 5;
  }

  private long operation(
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words products,
    long circuit,
    long token,
    long close,
    long row
  ) {
    long first = token + 2;
    if (members[CIRCUIT_EFFECT + circuit] == MEMBER_DYNAMIC) {
      long word = frame[SYMBOL + token];
      if (word == TOKEN_PREPARE) {
        assert(first + 2 < close);
        bindRegister(frame, members, archive, products, circuit, first);
        assert(frame[SYMBOL + first + 1] == PUNCTUATION_COMMA);
        set(products, row, Q_PREPARE + FIELD_UNIT);
        set(products, row + 1, quantumInteger(frame, first + 2, close));
        return row + 2;
      }

      // A dynamic body must prepare before its first gate. The linked
      // verifier checks later measurement, reset and feedback order.
      assert(products[OPERATION_START + circuit] < row);
      if (word == TOKEN_MEASURE) {
        long comma = qubit(
          frame,
          members,
          archive,
          products,
          circuit,
          first,
          row + 1,
          close
        );
        assert(frame[SYMBOL + comma] == PUNCTUATION_COMMA);
        set(products, row, Q_MEASURE + 2 * FIELD_UNIT);
        set(products, row + 2, quantumInteger(frame, comma + 1, close));
        return row + 3;
      }

      if (word == TOKEN_RESET) {
        assert(
          qubit(frame, members, archive, products, circuit, first, row + 1, close) == close
        );
        set(products, row, Q_RESET + FIELD_UNIT);
        return row + 2;
      }

      if (word == TOKEN_APPLY_IF) {
        return conditional(frame, members, archive, products, circuit, first, close, row);
      }
    }

    if (first == close) {
      assert(members[CIRCUIT_EFFECT + circuit] == MEMBER_UNITARY);
      long target = quantumName(frame, archive, members, CIRCUIT_NAME, token);
      assert(-1 < target);
      assert(members[CIRCUIT_EFFECT + target] == MEMBER_UNITARY);
      set(products, row, -1 - target);
      return row + 1;
    }

    return gate(frame, members, archive, products, circuit, token, close, row);
  }

  /// Store each direct call as a negative circuit ordinal. Keep lifted
  /// functions as operations since the runtime owns their inverse calls.
  public void bindCircuitOperations(
    borrow mut words frame,
    borrow mut words members,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut words products
  ) {
    long circuit = 0;
    long row = FIRST;
    while (circuit < members[CIRCUITS]) limit QUANTUM_ROWS {
      long open = members[CIRCUIT_OPEN + circuit];
      long end = frame[MATE + open];
      long token = open + 1;
      set(products, OPERATION_START + circuit, row);
      set(products, CIRCUIT_REGISTER + circuit, -1);
      while (token < end) limit MAX_COMPILER_TOKENS {
        assert(bodyIdentifier(frame[SYMBOL + token]));
        if (frame[SYMBOL + token + 1] == PUNCTUATION_DOT) {
          assert(members[CIRCUIT_EFFECT + circuit] == MEMBER_UNITARY);
          assert(token + 6 < end);
          bindRegister(frame, members, archive, products, circuit, token);
          assert(frame[SYMBOL + token + 2] == TOKEN_APPLY);
          assert(frame[SYMBOL + token + 3] == PUNCTUATION_OPEN_PAREN);
          assert(frame[SYMBOL + token + 5] == PUNCTUATION_CLOSE_PAREN);
          assert(frame[SYMBOL + token + 6] == PUNCTUATION_SEMICOLON);
          long function = bodyLookup(frame, table, BODY_CALL, token + 4, archive, names);
          assert(-1 < function);
          assert(table[BODY_EFFECT + function] == MEMBER_COHERENT + MEMBER_REV);
          set(products, row, Q_LIFT + 2 * FIELD_UNIT);
          set(products, row + 1, function);
          row += 3;
          token += 7;
        } else {
          assert(frame[SYMBOL + token + 1] == PUNCTUATION_OPEN_PAREN);
          long close = frame[MATE + token + 1];
          assert(close + 1 < end);
          assert(frame[SYMBOL + close + 1] == PUNCTUATION_SEMICOLON);
          row = operation(frame, members, archive, products, circuit, token, close, row);
          token = close + 2;
        }
      }

      assert(-1 < products[CIRCUIT_REGISTER + circuit]);
      set(products, OPERATION_END + circuit, row);
      circuit += 1;
    }
  }
}
