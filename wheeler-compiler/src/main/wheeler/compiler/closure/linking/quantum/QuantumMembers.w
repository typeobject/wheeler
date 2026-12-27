//! Index register and circuit declarations in the original class token window.

module wheeler.compiler.closure.quantum_members;

import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_expressions;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;

classical class QuantumMembers {
  // A register takes nine tokens. A circuit must name a register in
  // addition to its signature. Neither can fill more than 512 rows.
  /// Space for one declaration column under the scanner limit.
  public const long QUANTUM_ROWS = MAX_COMPILER_TOKENS / 8;
  /// Number of registers in source order. Word zero counts evaluation steps.
  public const long REGISTERS = 1;
  /// Number of circuits in source order.
  public const long CIRCUITS = 2;
  /// Number of circuit claims after the classical claims.
  public const long CLAIMS = 3;
  /// Opening brace of the workflow entry.
  public const long WORKFLOW_OPEN = 4;
  /// Register name tokens.
  public const long REGISTER_NAME = 5;
  /// Register widths after constant evaluation.
  public const long REGISTER_WIDTH = REGISTER_NAME + QUANTUM_ROWS;
  /// Circuit name tokens.
  public const long CIRCUIT_NAME = REGISTER_WIDTH + QUANTUM_ROWS;
  /// Opening brace of each circuit.
  public const long CIRCUIT_OPEN = CIRCUIT_NAME + QUANTUM_ROWS;
  /// Method kind for dynamic and unitary calls.
  public const long CIRCUIT_EFFECT = CIRCUIT_OPEN + QUANTUM_ROWS;
  /// Claim name tokens.
  public const long CLAIM_NAME = CIRCUIT_EFFECT + QUANTUM_ROWS;
  /// Storage for the complete member index.
  public const long QUANTUM_MEMBERS = CLAIM_NAME + MAX_SOURCE_PROOFS;

  /// The same spelling can name both a register and a circuit. Resolve
  /// only the column selected by the operand's grammatical position.
  public long quantumName(
    borrow mut words frame,
    borrow byteview archive,
    borrow mut words members,
    long column,
    long token
  ) {
    long count = members[CIRCUITS];
    if (column == REGISTER_NAME) {
      count = members[REGISTERS];
    }

    long index = 0;
    long length = frame[TOKEN_SIZE + token];
    while (index < count) limit QUANTUM_ROWS {
      long name = members[column + index];
      if (frame[TOKEN_SIZE + name] == length) {
        if (
          compareSourceStringRanges(
            archive,
            frame[POSITION + name],
            length,
            archive,
            frame[POSITION + token],
            length
          ) == 0
        ) {
          return index;
        }
      }

      index += 1;
    }

    return -1;
  }

  /// The shared front validates each declaration before we record it.
  /// Delay all references until forward declarations have their IDs.
  public void indexQuantumMembers(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words frame,
    borrow byteview names,
    borrow mut words constants,
    borrow mut words members
  ) {
    long count = frame[TOKEN_END];
    long token = 4;
    while (token < count - 1) limit MAX_COMPILER_TOKENS {
      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        token
      );
      assert(front.valid);
      long name = front.nameToken;
      if (front.kind == TOKEN_QREG) {
        // Skip the name, equals sign, new, qreg and opening parenthesis.
        // The closing parenthesis and semicolon end the initializer.
        ExpressionValue width = evaluateScalarExpressionWithProducts(
          source,
          starts,
          lengths,
          /* firstDeclaration= */ 0,
          /* memberStart= */ 0,
          name + 5,
          front.nextToken - 2,
          names,
          constants,
          members
        );
        assert(width.valid);
        assert(width.signed);
        assert(0 < width.value);
        assert(width.value < 63);
        long register = members[REGISTERS];
        assert(register < QUANTUM_ROWS);
        set(members, REGISTER_NAME + register, name);
        set(members, REGISTER_WIDTH + register, width.value);
        set(members, REGISTERS, register + 1);
      }

      if (circuitMethod(front.effects)) {
        long circuit = members[CIRCUITS];
        assert(circuit < QUANTUM_ROWS);
        set(members, CIRCUIT_NAME + circuit, name);
        set(members, CIRCUIT_OPEN + circuit, front.bodyOpen);
        set(members, CIRCUIT_EFFECT + circuit, front.effects);
        set(members, CIRCUITS, circuit + 1);
      }

      if (front.effects == MEMBER_ENTRY) {
        set(members, WORKFLOW_OPEN, front.bodyOpen);
      }

      if (front.kind == TOKEN_THEOREM) {
        long rule = frame[SYMBOL + name + 2];
        if (rule != TOKEN_INVERSE) {
          if (rule != TOKEN_STEPS) {
            long claim = members[CLAIMS];
            assert(claim < MAX_SOURCE_PROOFS);
            set(members, CLAIM_NAME + claim, name);
            set(members, CLAIMS, claim + 1);
          }
        }
      }

      token = front.nextToken;
    }

    assert(token == count - 1);
    assert(0 < members[REGISTERS]);
    assert(0 < members[WORKFLOW_OPEN]);
  }

  /// Registers, qubits and result slots take a literal. A constant name
  /// can only replace an assertion operand or a register width.
  public long quantumInteger(borrow mut words frame, long first, long end) {
    long number = end - 1;
    assert(first < end);
    assert(frame[SYMBOL + number] == NUMBER_TOKEN);
    long value = frame[MAGNITUDE + number];
    if (number == first) {
      return 0 - value;
    }

    assert(number == first + 1);
    assert(frame[SYMBOL + first] == PUNCTUATION_MINUS);
    return value;
  }
}
