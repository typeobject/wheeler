//! Resolves one-arm loop guards against the same operands as the body.

module wheeler.compiler.closure.loop_nested_conditions;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_scalar_relations;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class LoopNestedConditions {
  /// A right-hand local needs rebasing. A literal keeps all its bits.
  public record LoopNestedCondition(long kind, long local, long literal, long localCount) {}

  private long guardKind(LoopRelation test) {
    LoopScalar left = test.left;
    LoopScalar right = test.right;
    if (left.kind != LOOP_LOCAL) {
      return -1;
    }

    if (left.type == TOKEN_BOOLEAN) {
      if (test.operation == 0) {
        return CONDITION_BOOLEAN;
      }

      if (test.operation == OPCODE_LOCAL_EQ) {
        if (right.kind == LOOP_LITERAL) {
          return CONDITION_BOOLEAN_LITERAL;
        }
      }

      return -1;
    }

    if (test.operation == OPCODE_LOCAL_EQ) {
      if (right.kind == LOOP_LOCAL) {
        return CONDITION_EQ_LOCAL;
      }

      return CONDITION_EQ_LITERAL;
    }

    if (test.operation == OPCODE_LOCAL_LT) {
      if (right.kind == LOOP_LOCAL) {
        return CONDITION_LT_LOCAL;
      }

      return CONDITION_LT_LITERAL;
    }

    return -1;
  }

  /// Require the opening brace immediately after the predicate. A
  /// second expression cannot hide between the guard and its child.
  public LoopNestedCondition resolveLoopNestedCondition(
    LoopScope scope,
    long token,
    borrow utf8 source,
    borrow mut words values,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    LoopNestedCondition invalid = new LoopNestedCondition(-1, 0, 0, 0);
    if (scope.tokens - 5 < token) {
      return invalid;
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return invalid;
    }

    SourceReversibleResultRelation parsed = sourceScalarRelation(
      source,
      token + 2,
      scope.tokens,
      kinds,
      starts,
      lengths,
      PUNCTUATION_CLOSE_PAREN
    );
    if (parsed.valid == false) {
      return invalid;
    }

    if (scope.tokens - 2 < parsed.endToken) {
      return invalid;
    }

    if (
      punctuationAt(source, kinds, starts, parsed.endToken + 1, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return invalid;
    }

    LoopRelation test = bindLoopRelation(scope, parsed, source, values, starts, lengths);
    long kind = guardKind(test);
    if (kind < 0) {
      return invalid;
    }

    LoopScalar left = test.left;
    LoopScalar right = test.right;
    if (kind == CONDITION_BOOLEAN) {
      return new LoopNestedCondition(kind, left.value, 0, 1);
    }

    return new LoopNestedCondition(kind, left.value, right.value, 3);
  }
}
