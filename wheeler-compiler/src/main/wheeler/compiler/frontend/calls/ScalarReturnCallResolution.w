//! Resolve the named arguments of a final scalar helper call.

module wheeler.compiler.scalar_return_call_resolution;

import wheeler.compiler.forwarded_helper_result_statements;
import wheeler.compiler.local_resolution;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_return_call_kinds;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;

classical class ScalarReturnCallResolution {
  /// Distinguish an invalid helper call from another return form.
  public record ResolvedScalarReturnCall(long opcode, boolean applies) {}

  // Short calls carry their sources in the opcode. Wider calls have two
  // separate operands, so their opcode identifies only the arity.
  private long returnedCall(long count, long packed) {
    if (count == 1) {
      return STATEMENT_RETURN_HELPER_CALL_BASE + packed;
    }

    if (count == 2) {
      return STATEMENT_RETURN_HELPER_CALL_TWO_BASE + packed;
    }

    if (count == 3) {
      return STATEMENT_RETURN_HELPER_CALL_THREE_BASE + packed;
    }

    if (count == 4) {
      return STATEMENT_RETURN_HELPER_CALL_FOUR_BASE + packed;
    }

    if (count == 5) {
      return STATEMENT_RETURN_HELPER_CALL_FIVE;
    }

    if (count == 6) {
      return STATEMENT_RETURN_HELPER_CALL_SIX;
    }

    return STATEMENT_RETURN_HELPER_CALL_SEVEN;
  }

  /// Bind each argument before selecting an opcode. Only a closing
  /// parenthesis ends the list. A comma always commits to another name.
  public ResolvedScalarReturnCall resolveScalarReturnCall(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words previousStarts,
    long previousCount,
    long statementStart,
    long sourceOpcode
  ) {
    if (sourceOpcode != STATEMENT_RETURN_HELPER_CALL_NAMED) {
      return new ResolvedScalarReturnCall(-1, false);
    }

    if (utf8Scalar(source, tokenStarts[statementStart + 2]) != PUNCTUATION_OPEN_PAREN) {
      return new ResolvedScalarReturnCall(-1, true);
    }

    long cursor = statementStart + 3;
    if (utf8Scalar(source, tokenStarts[cursor]) == PUNCTUATION_CLOSE_PAREN) {
      return new ResolvedScalarReturnCall(STATEMENT_RETURN_HELPER_CALL_ZERO, true);
    }

    long count = 0;
    long packed = 0;
    while (count < MAX_FORWARDED_SCALAR_ARGUMENTS) limit MAX_FORWARDED_SCALAR_ARGUMENTS {
      long slot = resolvePriorDeclaration(
        source,
        tokenStarts,
        tokenLengths,
        previousStarts,
        previousCount,
        cursor,
        true
      );
      if (slot < 0) {
        return new ResolvedScalarReturnCall(-1, true);
      }

      if (count < 4) {
        packed = packed * INTERPRETER_LOCAL_WIDTH + slot;
      }

      count += 1;
      long delimiter = utf8Scalar(source, tokenStarts[cursor + 1]);
      if (delimiter == PUNCTUATION_CLOSE_PAREN) {
        return new ResolvedScalarReturnCall(returnedCall(count, packed), true);
      }

      if (delimiter != PUNCTUATION_COMMA) {
        return new ResolvedScalarReturnCall(-1, true);
      }

      cursor += 2;
    }

    return new ResolvedScalarReturnCall(-1, true);
  }
}
