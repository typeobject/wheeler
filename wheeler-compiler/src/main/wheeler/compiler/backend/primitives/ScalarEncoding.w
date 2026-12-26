//! Shares expression temporaries between declarations, guards and returns.

module wheeler.compiler.backend_scalar_encoding;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.resolved_statements;
import wheeler.compiler.signed_return_statements;

classical class BackendScalarEncoding {
  /// Selects the load for a resolved local or an immediate.
  public long scalarLoad(boolean named) {
    if (named) {
      return OPCODE_LOCAL_MOVE;
    }

    return OPCODE_LOCAL_CONST;
  }

  /// Evaluates the operands left to right. The caller decides whether to
  /// store, branch on or return the result in the third temporary.
  public long writeScalarPair(
    borrow mut bytes output,
    long cursor,
    long base,
    long leftOpcode,
    long left,
    long rightOpcode,
    long right,
    long operation
  ) {
    cursor = writeBinary(output, cursor, leftOpcode, base, left);
    cursor = writeBinary(output, cursor, rightOpcode, base + 1, right);
    return writeTernary(output, cursor, operation, base + 2, base, base + 1);
  }

  /// Flips a Boolean temporary by XOR with one. The result follows the mask.
  public long writeNegation(borrow mut bytes output, long cursor, long value) {
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, value + 1, 1);
    return writeTernary(output, cursor, OPCODE_LOCAL_XOR, value + 2, value, value + 1);
  }

  /// Compares two loaded operands and checks the resulting predicate.
  public long writeScalarAssertion(
    borrow mut bytes output,
    long cursor,
    long base,
    long leftOpcode,
    long left,
    long rightOpcode,
    long right,
    long comparison
  ) {
    cursor = writeScalarPair(
      output,
      cursor,
      base,
      leftOpcode,
      left,
      rightOpcode,
      right,
      comparison
    );
    return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, base + 2);
  }

  /// Writes the value to the scalar global. An update also needs a temporary
  /// for the old value. A plain assignment skips the load and arithmetic.
  public long writeScalarStore(borrow mut bytes output, long cursor, long value, long operation) {
    if (operation == OPCODE_LOCAL_STORE_GLOBAL) {
      return writeBinary(output, cursor, OPCODE_LOCAL_STORE_GLOBAL, 0, value);
    }

    long previous = value + 1;
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_LOAD_GLOBAL, previous, 0);
    cursor = writeTernary(output, cursor, operation, previous, previous, value);
    return writeBinary(output, cursor, OPCODE_LOCAL_STORE_GLOBAL, 0, previous);
  }

  /// Ordinary returns and reversible result slots use the same operation for
  /// each pair of local and immediate statement forms.
  public long resultBinaryOperation(long opcode) {
    if (opcode == STATEMENT_RETURN_LOCAL_SUB_NAMED) {
      return OPCODE_LOCAL_SUB;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_SUB_LOCAL_NAMED) {
      return OPCODE_LOCAL_SUB;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_MUL_NAMED) {
      return OPCODE_LOCAL_MUL;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_MUL_LOCAL_NAMED) {
      return OPCODE_LOCAL_MUL;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_DIV_NAMED) {
      return OPCODE_LOCAL_DIV;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_DIV_LOCAL_NAMED) {
      return OPCODE_LOCAL_DIV;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_MOD_NAMED) {
      return OPCODE_LOCAL_MOD;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_MOD_LOCAL_NAMED) {
      return OPCODE_LOCAL_MOD;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_XOR_NAMED) {
      return OPCODE_LOCAL_XOR;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_XOR_LOCAL_NAMED) {
      return OPCODE_LOCAL_XOR;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_AND_NAMED) {
      return OPCODE_LOCAL_AND;
    }

    if (opcode == STATEMENT_RETURN_LOCAL_AND_LOCAL_NAMED) {
      return OPCODE_LOCAL_AND;
    }

    return OPCODE_LOCAL_ADD;
  }

  /// The statement ranges increase in operation order. Check from the largest
  /// base down so each declaration selects the first range it belongs to.
  public long resultPreludeOperation(long opcode) {
    if (resolvedLocalLongPair(opcode)) {
      if (STATEMENT_LOCAL_LONG_AND_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_AND;
      }

      if (STATEMENT_LOCAL_LONG_MOD_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_MOD;
      }

      if (STATEMENT_LOCAL_LONG_DIV_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_DIV;
      }

      if (STATEMENT_LOCAL_LONG_MUL_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_MUL;
      }

      if (STATEMENT_LOCAL_LONG_XOR_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_XOR;
      }

      if (STATEMENT_LOCAL_LONG_SUB_LOCALS_BASE - 1 < opcode) {
        return OPCODE_LOCAL_SUB;
      }

      return OPCODE_LOCAL_ADD;
    }

    if (STATEMENT_LOCAL_LONG_AND_BASE - 1 < opcode) {
      return OPCODE_LOCAL_AND;
    }

    if (STATEMENT_LOCAL_LONG_MOD_BASE - 1 < opcode) {
      return OPCODE_LOCAL_MOD;
    }

    if (STATEMENT_LOCAL_LONG_DIV_BASE - 1 < opcode) {
      return OPCODE_LOCAL_DIV;
    }

    if (STATEMENT_LOCAL_LONG_MUL_BASE - 1 < opcode) {
      return OPCODE_LOCAL_MUL;
    }

    if (STATEMENT_LOCAL_LONG_XOR_BASE - 1 < opcode) {
      return OPCODE_LOCAL_XOR;
    }

    if (STATEMENT_LOCAL_LONG_SUB_BASE - 1 < opcode) {
      return OPCODE_LOCAL_SUB;
    }

    return OPCODE_LOCAL_ADD;
  }
}
