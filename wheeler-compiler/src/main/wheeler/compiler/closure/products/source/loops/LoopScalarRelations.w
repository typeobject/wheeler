//! Binds typed operands for loop declarations, assignments, assertions and guards.

module wheeler.compiler.closure.loop_scalar_relations;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.loop_body_opcodes;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.tokens;

classical class LoopScalarRelations {
  /// The operand kind distinguishes a signed literal from a local slot.
  public const long LOOP_LITERAL = 0;
  /// A named operand still needs its physical slot before emission.
  public const long LOOP_LOCAL = 1;

  /// Type words distinguish Boolean literals from the signed numbers zero and one.
  public record LoopScalar(long type, long kind, long value) {}

  /// An operation of zero copies the left operand. A negative operation rejects the row.
  public record LoopRelation(LoopScalar left, long operation, LoopScalar right) {}

  /// The opcode carries the first local when a statement has two operands.
  public record LoopAction(long opcode, long kind, long operand) {}

  /// An unsupported form has no instruction extent and cannot reserve a frame.
  public LoopAction invalidLoopAction() {
    return new LoopAction(-1, 0, 0);
  }

  /// The scanner treats Boolean literals as words. Test their exact
  /// spellings before trying to bind the token as a local name.
  public LoopScalar loopScalarAt(
    LoopScope scope,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long word = sourceTokenCode(source, starts, lengths, token);
    if (word == TOKEN_TRUE) {
      return new LoopScalar(TOKEN_BOOLEAN, LOOP_LITERAL, 1);
    }

    if (word == TOKEN_FALSE) {
      return new LoopScalar(TOKEN_BOOLEAN, LOOP_LITERAL, 0);
    }

    long local = loopLocalAt(scope, token, source, values, starts, lengths);
    if (-1 < local) {
      long type = loopBodyValueType(
        source,
        scope.owner,
        local,
        scope.values,
        values,
        scope.tokens,
        starts,
        lengths
      );
      if (type == TOKEN_LONG) {
        return new LoopScalar(type, LOOP_LOCAL, local);
      }

      if (type == TOKEN_BOOLEAN) {
        return new LoopScalar(type, LOOP_LOCAL, local);
      }
    }

    return new LoopScalar(-1, 0, 0);
  }

  /// The shared parser has already checked punctuation and literal range.
  /// Keep the literal on its original side so a reversed comparison still
  /// evaluates its operands in source order.
  public LoopRelation bindLoopRelation(
    LoopScope scope,
    SourceReversibleResultRelation parsed,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    LoopScalar number = new LoopScalar(TOKEN_LONG, LOOP_LITERAL, parsed.immediate);
    LoopRelation invalid = new LoopRelation(number, -1, number);
    if (parsed.valid == false) {
      return invalid;
    }

    if (parsed.kind == RESULT_RELATION_CONSTANT) {
      return invalid;
    }

    if (parsed.kind == RESULT_RELATION_LITERAL) {
      return new LoopRelation(number, 0, number);
    }

    LoopScalar left = number;
    if (parsed.kind != RESULT_RELATION_LEFT_LITERAL) {
      left = loopScalarAt(scope, parsed.leftToken, source, values, starts, lengths);
      if (left.type < 0) {
        return invalid;
      }
    }

    if (parsed.kind == RESULT_RELATION_SOURCE) {
      return new LoopRelation(left, 0, left);
    }

    LoopScalar right = number;
    if (parsed.kind != RESULT_RELATION_BINARY) {
      right = loopScalarAt(scope, parsed.rightToken, source, values, starts, lengths);
    }

    if (right.type != left.type) {
      return invalid;
    }

    return new LoopRelation(left, parsed.operation, right);
  }

  /// A declaration always ends in a copy to the new local. Select the
  /// instruction family for the initializer before counting that copy.
  public LoopAction loopDeclaration(long type, LoopRelation relation) {
    LoopScalar left = relation.left;
    LoopScalar right = relation.right;
    if (relation.operation == 0) {
      if (type != left.type) {
        return invalidLoopAction();
      }

      if (left.kind == LOOP_LITERAL) {
        long opcode = STATEMENT_LOCAL_LONG;
        if (type == TOKEN_BOOLEAN) {
          opcode = BODY_BOOLEAN_LITERAL;
        }

        return new LoopAction(opcode, LOOP_LITERAL, left.value);
      }

      if (type == TOKEN_LONG) {
        return new LoopAction(
          STATEMENT_LOCAL_LONG_COPY_BASE + left.value,
          LOOP_LOCAL,
          left.value
        );
      }

      return invalidLoopAction();
    }

    if (left.type != TOKEN_LONG) {
      return invalidLoopAction();
    }

    if (left.kind != LOOP_LOCAL) {
      return invalidLoopAction();
    }

    long base = -1;
    if (type == TOKEN_BOOLEAN) {
      if (relation.operation == OPCODE_LOCAL_EQ) {
        if (right.kind == LOOP_LITERAL) {
          base = BODY_BOOLEAN_EQ_LITERAL_BASE;
        }
      }
    } else {
      if (relation.operation == OPCODE_LOCAL_MUL) {
        if (right.kind == LOOP_LITERAL) {
          base = BODY_LONG_MUL_LITERAL_BASE;
        }
      }

      if (relation.operation == OPCODE_LOCAL_ADD) {
        if (right.kind == LOOP_LOCAL) {
          base = BODY_LONG_ADD_LOCAL_BASE;
        }
      }
    }

    if (base < 0) {
      return invalidLoopAction();
    }

    return new LoopAction(base + left.value, right.kind, right.value);
  }

  /// A bare assertion loads a Boolean. Comparisons load two signed
  /// operands and verify the Boolean result in the third temporary.
  public LoopAction loopAssertion(LoopRelation relation) {
    LoopScalar left = relation.left;
    LoopScalar right = relation.right;
    if (left.type == TOKEN_BOOLEAN) {
      if (relation.operation == 0) {
        if (left.kind == LOOP_LOCAL) {
          return new LoopAction(BODY_ASSERT_BOOLEAN, LOOP_LOCAL, left.value);
        }
      }

      return invalidLoopAction();
    }

    if (relation.operation == OPCODE_LOCAL_LT) {
      if (left.kind == LOOP_LITERAL) {
        return new LoopAction(
          BODY_ASSERT_LITERAL_LT_BASE + right.value,
          LOOP_LITERAL,
          left.value
        );
      }

      long base = BODY_ASSERT_LT_LITERAL_BASE;
      if (right.kind == LOOP_LOCAL) {
        base = BODY_ASSERT_LOCAL_LT_BASE;
      }

      return new LoopAction(base + left.value, right.kind, right.value);
    }

    if (relation.operation == OPCODE_LOCAL_EQ) {
      if (right.kind == LOOP_LITERAL) {
        return new LoopAction(
          BODY_ASSERT_EQ_LITERAL_BASE + left.value,
          LOOP_LITERAL,
          right.value
        );
      }
    }

    return invalidLoopAction();
  }

  private long storeBase(long type, long operation) {
    if (operation == OPCODE_LOCAL_STORE_GLOBAL) {
      if (type == TOKEN_BOOLEAN) {
        return BODY_ASSIGN_BOOLEAN_LITERAL_BASE;
      }

      return STATEMENT_LOCAL_ASSIGN_SIGNED_LITERAL_BASE;
    }

    if (type == TOKEN_LONG) {
      if (operation == OPCODE_LOCAL_ADD) {
        return STATEMENT_LOCAL_UPDATE_ADD_LITERAL_BASE;
      }

      if (operation == OPCODE_LOCAL_SUB) {
        return STATEMENT_LOCAL_UPDATE_SUB_LITERAL_BASE;
      }

      if (operation == OPCODE_LOCAL_XOR) {
        return STATEMENT_LOCAL_UPDATE_XOR_LITERAL_BASE;
      }
    }

    return -1;
  }

  /// The loop mutation writer consumes one load. Reject a binary right
  /// side here so the first operand cannot stand in for the expression.
  public LoopAction loopStore(LoopScalar target, long operation, LoopRelation relation) {
    if (target.kind != LOOP_LOCAL) {
      return invalidLoopAction();
    }

    if (relation.operation != 0) {
      return invalidLoopAction();
    }

    LoopScalar value = relation.left;
    if (target.type != value.type) {
      return invalidLoopAction();
    }

    long base = storeBase(target.type, operation);
    if (base < 0) {
      return invalidLoopAction();
    }

    // Each literal family has 256 destinations. Its named form follows
    // immediately, with the same low byte for the target.
    return new LoopAction(base + value.kind * 256 + target.value, value.kind, value.value);
  }
}
