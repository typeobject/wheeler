//! Classifies statement heads before the width pass checks the complete form.

module wheeler.compiler.statement_opcodes;

import wheeler.compiler.assignment_call_syntax;
import wheeler.compiler.boolean_tokens;
import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.conditionals;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.identifier_starts;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.signed_ordering_syntax;
import wheeler.compiler.signed_return_statements;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.tokens;
import wheeler.compiler.void_call_source_kinds;
import wheeler.compiler.void_call_source_syntax;
import wheeler.compiler.wide_local_calls;

classical class StatementOpcodes {
  // Classification sees token positions before resolution knows any local
  // types. A name in an operand position selects the local form for now.
  private long choose(boolean named, long local, long literal) {
    if (named) {
      return local;
    }

    return literal;
  }

  private boolean globalName(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token
  ) {
    if (lengths[COMPILER_GLOBAL_NAME_TOKEN] < 1) {
      return false;
    }

    return sameTokenText(source, starts, lengths, COMPILER_GLOBAL_NAME_TOKEN, token);
  }

  private long assertion(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long start
  ) {
    if (signedOrderingCandidate(source, starts, lengths, start)) {
      return STATEMENT_ASSERT_SIGNED_LT;
    }

    long first = start + 2;
    if (booleanTokenCode(sourceTokenCode(source, starts, lengths, first))) {
      return STATEMENT_ASSERT_BOOLEAN;
    }

    long scalar = utf8Scalar(source, starts[first]);
    if (scalar == PUNCTUATION_BANG) {
      return STATEMENT_ASSERT_BOOLEAN_NOT;
    }

    if (identifierStart(scalar) == false) {
      return STATEMENT_ASSERT_LITERAL_EQ;
    }

    if (utf8Scalar(source, starts[first + 1]) == PUNCTUATION_CLOSE_PAREN) {
      return STATEMENT_ASSERT_LOCAL_BOOLEAN;
    }

    if (globalName(source, starts, lengths, first)) {
      return STATEMENT_ASSERT_EQ;
    }

    boolean named = identifierStart(utf8Scalar(source, starts[first + 3]));
    return choose(named, STATEMENT_ASSERT_LOCAL_PAIR_NAMED, STATEMENT_ASSERT_NAMED_LONG);
  }

  private long returnedCall(long word) {
    if (word == TOKEN_BUFFER_LENGTH) {
      return STATEMENT_RETURN_BUFFER_LENGTH_NAMED;
    }

    if (word == TOKEN_FREEZE_UTF8) {
      return STATEMENT_RETURN_FREEZE_UTF8_NAMED;
    }

    if (word == TOKEN_UTF8_SCALAR) {
      return STATEMENT_RETURN_UTF8_SCALAR_NAMED;
    }

    if (word == TOKEN_UTF8_WIDTH) {
      return STATEMENT_RETURN_UTF8_WIDTH_NAMED;
    }

    if (word == TOKEN_MAP_GET) {
      return STATEMENT_RETURN_MAP_GET_NAMED;
    }

    if (word == TOKEN_MAP_HAS) {
      return STATEMENT_RETURN_MAP_HAS_NAMED;
    }

    return STATEMENT_RETURN_HELPER_CALL_NAMED;
  }

  /// Declarations and returns accept the same signed binary operators.
  /// The destination determines which family the operand pass will resolve.
  public long arithmeticStatement(long operator, boolean named, boolean returned) {
    if (operator == PUNCTUATION_PLUS) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_ADD_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_ADD_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_ADD_LOCALS_NAMED, STATEMENT_LOCAL_LONG_ADD_NAMED);
    }

    if (operator == PUNCTUATION_MINUS) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_SUB_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_SUB_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_SUB_LOCALS_NAMED, STATEMENT_LOCAL_LONG_SUB_NAMED);
    }

    if (operator == PUNCTUATION_STAR) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_MUL_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_MUL_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_MUL_LOCALS_NAMED, STATEMENT_LOCAL_LONG_MUL_NAMED);
    }

    if (operator == PUNCTUATION_SLASH) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_DIV_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_DIV_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_DIV_LOCALS_NAMED, STATEMENT_LOCAL_LONG_DIV_NAMED);
    }

    if (operator == PUNCTUATION_PERCENT) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_MOD_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_MOD_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_MOD_LOCALS_NAMED, STATEMENT_LOCAL_LONG_MOD_NAMED);
    }

    if (operator == PUNCTUATION_CARET) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_XOR_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_XOR_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_XOR_LOCALS_NAMED, STATEMENT_LOCAL_LONG_XOR_NAMED);
    }

    if (operator == PUNCTUATION_AMPERSAND) {
      if (returned) {
        return choose(
          named,
          STATEMENT_RETURN_LOCAL_AND_LOCAL_NAMED,
          STATEMENT_RETURN_LOCAL_AND_NAMED
        );
      }

      return choose(named, STATEMENT_LOCAL_LONG_AND_LOCALS_NAMED, STATEMENT_LOCAL_LONG_AND_NAMED);
    }

    return choose(returned, STATEMENT_RETURN_LOCAL_NAMED, STATEMENT_LOCAL_LONG_NAMED);
  }

  private long returnedValue(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long first
  ) {
    long word = sourceTokenCode(source, starts, lengths, first);
    if (booleanTokenCode(word)) {
      return STATEMENT_RETURN_BOOLEAN;
    }

    long scalar = utf8Scalar(source, starts[first]);
    if (scalar == PUNCTUATION_BANG) {
      return STATEMENT_RETURN_BOOLEAN_NOT_NAMED;
    }

    if (identifierStart(scalar) == false) {
      return STATEMENT_RETURN_LONG;
    }

    long operator = utf8Scalar(source, starts[first + 1]);
    if (operator == PUNCTUATION_OPEN_PAREN) {
      return returnedCall(word);
    }

    if (operator == PUNCTUATION_OPEN_SQUARE) {
      return STATEMENT_RETURN_BUFFER_GET_NAMED;
    }

    long right = utf8Scalar(source, starts[first + 2]);
    if (right == PUNCTUATION_ASSIGN) {
      boolean equal = operator == PUNCTUATION_ASSIGN;
      if (equal == false) {
        if (operator != PUNCTUATION_BANG) {
          return -1;
        }
      }

      if (booleanTokenCode(sourceTokenCode(source, starts, lengths, first + 3))) {
        return choose(
          equal,
          STATEMENT_RETURN_BOOLEAN_EQ_LITERAL_NAMED,
          STATEMENT_RETURN_BOOLEAN_NE_LITERAL_NAMED
        );
      }

      if (identifierStart(utf8Scalar(source, starts[first + 3]))) {
        return choose(
          equal,
          STATEMENT_RETURN_BOOLEAN_EQ_LOCAL_NAMED,
          STATEMENT_RETURN_BOOLEAN_NE_LOCAL_NAMED
        );
      }

      return choose(
        equal,
        STATEMENT_RETURN_SIGNED_EQ_LITERAL_NAMED,
        STATEMENT_RETURN_SIGNED_NE_LITERAL_NAMED
      );
    }

    boolean named = identifierStart(right);
    if (operator == PUNCTUATION_LESS_THAN) {
      return choose(
        named,
        STATEMENT_RETURN_SIGNED_LT_LOCAL_NAMED,
        STATEMENT_RETURN_SIGNED_LT_LITERAL_NAMED
      );
    }

    return arithmeticStatement(operator, named, true);
  }

  private long guardedReturn(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    boolean less
  ) {
    long word = sourceTokenCode(source, starts, lengths, first);
    if (word == TOKEN_TRUE) {
      return choose(
        less,
        STATEMENT_IF_SIGNED_LT_RETURN_TRUE_NAMED,
        STATEMENT_IF_SIGNED_EQ_RETURN_TRUE_NAMED
      );
    }

    if (word == TOKEN_FALSE) {
      return choose(
        less,
        STATEMENT_IF_SIGNED_LT_RETURN_FALSE_NAMED,
        STATEMENT_IF_SIGNED_EQ_RETURN_FALSE_NAMED
      );
    }

    long operator = utf8Scalar(source, starts[first + 1]);
    if (less == false) {
      if (operator == PUNCTUATION_OPEN_PAREN) {
        return STATEMENT_IF_EQ_RETURN_UTF8_CALL_NAMED;
      }

      return STATEMENT_IF_SIGNED_EQ_RETURN_LONG_NAMED;
    }

    if (operator == PUNCTUATION_PLUS) {
      return STATEMENT_IF_SIGNED_LT_RETURN_ADD_NAMED;
    }

    if (operator == PUNCTUATION_MINUS) {
      return STATEMENT_IF_SIGNED_LT_RETURN_SUB_NAMED;
    }

    if (operator == PUNCTUATION_PERCENT) {
      return STATEMENT_IF_SIGNED_LT_RETURN_REMAINDER_NAMED;
    }

    if (operator == PUNCTUATION_SLASH) {
      return STATEMENT_IF_SIGNED_LT_RETURN_DIV_NAMED;
    }

    return STATEMENT_IF_SIGNED_LT_RETURN_LONG_NAMED;
  }

  private long guardedStore(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long target,
    boolean less,
    boolean reversed
  ) {
    long operator = utf8Scalar(source, starts[target + 1]);
    if (operator == PUNCTUATION_PLUS) {
      return choose(
        less,
        STATEMENT_IF_LOCAL_LT_LITERAL_ADD_NAMED,
        STATEMENT_IF_LOCAL_EQ_LITERAL_ADD_NAMED
      );
    }

    if (operator == PUNCTUATION_MINUS) {
      return choose(
        less,
        STATEMENT_IF_LOCAL_LT_LITERAL_SUB_NAMED,
        STATEMENT_IF_LOCAL_EQ_LITERAL_SUB_NAMED
      );
    }

    if (operator == PUNCTUATION_CARET) {
      return choose(
        less,
        STATEMENT_IF_LOCAL_LT_LITERAL_XOR_NAMED,
        STATEMENT_IF_LOCAL_EQ_LITERAL_XOR_NAMED
      );
    }

    if (operator != PUNCTUATION_ASSIGN) {
      return -1;
    }

    if (globalName(source, starts, lengths, target) == false) {
      if (booleanTokenCode(sourceTokenCode(source, starts, lengths, target + 2))) {
        if (reversed) {
          return STATEMENT_IF_LITERAL_LT_LOCAL_ASSIGN_LOCAL_NAMED;
        }

        return choose(
          less,
          STATEMENT_IF_LOCAL_LT_LITERAL_ASSIGN_LOCAL_NAMED,
          STATEMENT_IF_LOCAL_EQ_LITERAL_ASSIGN_LOCAL_NAMED
        );
      }
    }

    return choose(
      less,
      STATEMENT_IF_LOCAL_LT_LITERAL_ASSIGN_NAMED,
      STATEMENT_IF_LOCAL_EQ_LITERAL_ASSIGN_NAMED
    );
  }

  private long booleanGuard(borrow utf8 source, borrow mut words starts, long first) {
    boolean negated = utf8Scalar(source, starts[first]) == PUNCTUATION_BANG;
    long token = first + 4;
    if (negated) {
      token += 1;
    }

    long operator = utf8Scalar(source, starts[token]);
    if (operator == PUNCTUATION_ASSIGN) {
      if (identifierStart(utf8Scalar(source, starts[token + 1]))) {
        return choose(
          negated,
          STATEMENT_IF_NOT_LOCAL_ASSIGN_VALUE_NAMED,
          STATEMENT_IF_LOCAL_ASSIGN_VALUE_NAMED
        );
      }

      return choose(
        negated,
        STATEMENT_IF_NOT_LOCAL_ASSIGN_NAMED,
        STATEMENT_IF_LOCAL_ASSIGN_NAMED
      );
    }

    boolean named = identifierStart(utf8Scalar(source, starts[token + 2]));
    if (operator == PUNCTUATION_PLUS) {
      if (named) {
        return choose(
          negated,
          STATEMENT_IF_NOT_LOCAL_ADD_VALUE_NAMED,
          STATEMENT_IF_LOCAL_ADD_VALUE_NAMED
        );
      }

      return choose(negated, STATEMENT_IF_NOT_LOCAL_ADD_NAMED, STATEMENT_IF_LOCAL_ADD_NAMED);
    }

    if (operator == PUNCTUATION_MINUS) {
      if (named) {
        return choose(
          negated,
          STATEMENT_IF_NOT_LOCAL_SUB_VALUE_NAMED,
          STATEMENT_IF_LOCAL_SUB_VALUE_NAMED
        );
      }

      return choose(negated, STATEMENT_IF_NOT_LOCAL_SUB_NAMED, STATEMENT_IF_LOCAL_SUB_NAMED);
    }

    if (operator == PUNCTUATION_CARET) {
      if (named) {
        return choose(
          negated,
          STATEMENT_IF_NOT_LOCAL_XOR_VALUE_NAMED,
          STATEMENT_IF_LOCAL_XOR_VALUE_NAMED
        );
      }

      return choose(negated, STATEMENT_IF_NOT_LOCAL_XOR_NAMED, STATEMENT_IF_LOCAL_XOR_NAMED);
    }

    return -1;
  }

  private long conditional(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long first
  ) {
    // Find the comparison after the whole left operand. The minus belongs
    // to the literal in `if (-1 < value)`, so the operator moves one token.
    long left = utf8Scalar(source, starts[first]);
    long token = first + 1;
    if (left == PUNCTUATION_MINUS) {
      token += 1;
    }

    long operator = utf8Scalar(source, starts[token]);
    if (operator == PUNCTUATION_OPEN_PAREN) {
      long returned = sourceTokenCode(source, starts, lengths, first + 7);
      if (returned == TOKEN_TRUE) {
        return STATEMENT_IF_HELPER_CALL_RETURN_TRUE_NAMED;
      }

      if (returned == TOKEN_FALSE) {
        return STATEMENT_IF_HELPER_CALL_RETURN_FALSE_NAMED;
      }

      if (utf8Scalar(source, starts[first + 8]) == PUNCTUATION_OPEN_PAREN) {
        return STATEMENT_IF_HELPER_CALL_RETURN_HELPER_CALL_NAMED;
      }

      return STATEMENT_IF_HELPER_CALL_RETURN_LONG_NAMED;
    }

    boolean less = operator == PUNCTUATION_LESS_THAN;
    long right = token + 1;
    if (less == false) {
      if (operator != PUNCTUATION_ASSIGN) {
        return booleanGuard(source, starts, first);
      }

      if (utf8Scalar(source, starts[right]) != PUNCTUATION_ASSIGN) {
        return -1;
      }

      right += 1;
    }

    long body = right + 3;
    long scalar = utf8Scalar(source, starts[right]);
    if (scalar == PUNCTUATION_MINUS) {
      body += 1;
    }

    if (sourceTokenCode(source, starts, lengths, body) == TOKEN_RETURN) {
      return guardedReturn(source, starts, lengths, body + 1, less);
    }

    boolean reversed = false;
    if (less) {
      if (identifierStart(left) == false) {
        reversed = identifierStart(scalar);
      }
    }

    return guardedStore(source, starts, lengths, body, less, reversed);
  }

  private long signedCall(borrow utf8 source, borrow mut words starts, long start, long word) {
    if (word == TOKEN_BUFFER_LENGTH) {
      return STATEMENT_LOCAL_BUFFER_LENGTH_NAMED;
    }

    if (word == TOKEN_UTF8_SCALAR) {
      return STATEMENT_LOCAL_UTF8_SCALAR_NAMED;
    }

    if (word == TOKEN_UTF8_WIDTH) {
      return STATEMENT_LOCAL_UTF8_WIDTH_NAMED;
    }

    if (word == TOKEN_MAP_GET) {
      return STATEMENT_LOCAL_MAP_GET_NAMED;
    }

    long first = utf8Scalar(source, starts[start + 5]);
    if (first == PUNCTUATION_CLOSE_PAREN) {
      return STATEMENT_LOCAL_CALL_NAMED;
    }

    boolean named = identifierStart(first);
    long delimiter = start + 6;
    if (first == PUNCTUATION_MINUS) {
      delimiter += 1;
    }

    if (utf8Scalar(source, starts[delimiter]) != PUNCTUATION_COMMA) {
      return choose(
        named,
        STATEMENT_LOCAL_CALL_LOCAL_ARGUMENT_NAMED,
        STATEMENT_LOCAL_CALL_ARGUMENT_NAMED
      );
    }

    boolean second = identifierStart(utf8Scalar(source, starts[delimiter + 1]));
    if (named == false) {
      return choose(
        second,
        STATEMENT_LOCAL_CALL_TWO_SECOND_LOCAL_NAMED,
        STATEMENT_LOCAL_CALL_TWO_ARGUMENT_NAMED
      );
    }

    if (second == false) {
      return STATEMENT_LOCAL_CALL_TWO_FIRST_LOCAL_NAMED;
    }

    if (utf8Scalar(source, starts[delimiter + 2]) == PUNCTUATION_COMMA) {
      if (identifierStart(utf8Scalar(source, starts[delimiter + 3]))) {
        return namedWideLocalCallKind(source, starts, start, false);
      }
    }

    return STATEMENT_LOCAL_CALL_TWO_LOCALS_NAMED;
  }

  // Boolean helpers distinguish names, Boolean literals and signed literals.
  // Only a run of names can select the wider argument forms.
  private long booleanCall(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long start
  ) {
    long first = start + 5;
    long left = utf8Scalar(source, starts[first]);
    if (left == PUNCTUATION_CLOSE_PAREN) {
      return STATEMENT_LOCAL_BOOLEAN_CALL_NAMED;
    }

    boolean named = identifierStart(left);
    boolean signed = named == false;
    if (booleanTokenCode(sourceTokenCode(source, starts, lengths, first))) {
      named = false;
    }

    long delimiter = first + 1;
    if (left == PUNCTUATION_MINUS) {
      delimiter += 1;
    }

    long next = utf8Scalar(source, starts[delimiter]);
    if (next == PUNCTUATION_CLOSE_PAREN) {
      if (signed) {
        return STATEMENT_LOCAL_BOOLEAN_CALL_SIGNED_ARGUMENT_NAMED;
      }

      return choose(
        named,
        STATEMENT_LOCAL_BOOLEAN_CALL_LOCAL_ARGUMENT_NAMED,
        STATEMENT_LOCAL_BOOLEAN_CALL_ARGUMENT_NAMED
      );
    }

    if (next != PUNCTUATION_COMMA) {
      return -1;
    }

    long second = delimiter + 1;
    boolean local = identifierStart(utf8Scalar(source, starts[second]));
    if (local == false) {
      if (signed) {
        return STATEMENT_LOCAL_BOOLEAN_CALL_SIGNED_TWO_ARGUMENT_NAMED;
      }

      return choose(named, STATEMENT_LOCAL_BOOLEAN_CALL_SIGNED_TWO_FIRST_LOCAL_NAMED, -1);
    }

    if (booleanTokenCode(sourceTokenCode(source, starts, lengths, second))) {
      if (signed) {
        return -1;
      }

      return choose(
        named,
        STATEMENT_LOCAL_BOOLEAN_CALL_TWO_FIRST_LOCAL_NAMED,
        STATEMENT_LOCAL_BOOLEAN_CALL_TWO_ARGUMENT_NAMED
      );
    }

    if (signed) {
      return STATEMENT_LOCAL_BOOLEAN_CALL_SIGNED_TWO_SECOND_LOCAL_NAMED;
    }

    if (named == false) {
      return STATEMENT_LOCAL_BOOLEAN_CALL_TWO_SECOND_LOCAL_NAMED;
    }

    if (utf8Scalar(source, starts[second + 1]) == PUNCTUATION_COMMA) {
      if (identifierStart(utf8Scalar(source, starts[second + 2]))) {
        return namedWideLocalCallKind(source, starts, start, true);
      }

      return -1;
    }

    return STATEMENT_LOCAL_BOOLEAN_CALL_TWO_LOCALS_NAMED;
  }

  private long declaration(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long start,
    boolean signed
  ) {
    long first = start + 3;
    long scalar = utf8Scalar(source, starts[first]);
    long word = sourceTokenCode(source, starts, lengths, first);
    long operator = utf8Scalar(source, starts[first + 1]);
    if (signed) {
      if (identifierStart(scalar) == false) {
        return STATEMENT_LOCAL_LONG;
      }

      if (operator == PUNCTUATION_OPEN_SQUARE) {
        return STATEMENT_LOCAL_BUFFER_GET_NAMED;
      }

      if (operator == PUNCTUATION_OPEN_PAREN) {
        return signedCall(source, starts, start, word);
      }

      return arithmeticStatement(
        operator,
        identifierStart(utf8Scalar(source, starts[first + 2])),
        false
      );
    }

    if (scalar == PUNCTUATION_BANG) {
      boolean literal = booleanTokenCode(sourceTokenCode(source, starts, lengths, first + 1));
      return choose(literal, STATEMENT_LOCAL_BOOLEAN_NOT, STATEMENT_LOCAL_BOOLEAN_NOT_NAMED);
    }

    if (booleanTokenCode(word)) {
      return STATEMENT_LOCAL_BOOLEAN;
    }

    if (operator == PUNCTUATION_OPEN_PAREN) {
      if (word == TOKEN_MAP_HAS) {
        return STATEMENT_LOCAL_MAP_HAS_NAMED;
      }

      return booleanCall(source, starts, lengths, start);
    }

    long right = utf8Scalar(source, starts[first + 2]);
    if (operator == PUNCTUATION_LESS_THAN) {
      return choose(
        identifierStart(right),
        STATEMENT_LOCAL_LONG_LT_NAMED,
        STATEMENT_LOCAL_LONG_LT_LITERAL_NAMED
      );
    }

    if (right == PUNCTUATION_ASSIGN) {
      boolean named = identifierStart(utf8Scalar(source, starts[first + 3]));
      if (operator == PUNCTUATION_ASSIGN) {
        return choose(
          named,
          STATEMENT_LOCAL_BOOLEAN_EQ_NAMED,
          STATEMENT_LOCAL_LONG_EQ_LITERAL_NAMED
        );
      }

      if (operator == PUNCTUATION_BANG) {
        return choose(
          named,
          STATEMENT_LOCAL_BOOLEAN_NE_NAMED,
          STATEMENT_LOCAL_LONG_NE_LITERAL_NAMED
        );
      }
    }

    return STATEMENT_LOCAL_BOOLEAN_NAMED;
  }

  private long update(borrow utf8 source, borrow mut words starts, long start) {
    long operator = utf8Scalar(source, starts[start + 1]);
    if (operator == PUNCTUATION_OPEN_PAREN) {
      return namedVoidCallKind(source, starts, start);
    }

    if (operator == PUNCTUATION_ASSIGN) {
      if (identifierStart(utf8Scalar(source, starts[start + 2]))) {
        long call = namedAssignmentCallKind(source, starts, start);
        if (-1 < call) {
          return call;
        }

        return STATEMENT_ASSIGN_LOCAL_NAMED;
      }

      return STATEMENT_ASSIGN;
    }

    boolean named = identifierStart(utf8Scalar(source, starts[start + 3]));
    if (operator == PUNCTUATION_PLUS) {
      return choose(named, STATEMENT_UPDATE_ADD_LOCAL_NAMED, STATEMENT_UPDATE_ADD);
    }

    if (operator == PUNCTUATION_MINUS) {
      return choose(named, STATEMENT_UPDATE_SUB_LOCAL_NAMED, STATEMENT_UPDATE_SUB);
    }

    if (operator == PUNCTUATION_CARET) {
      return choose(named, STATEMENT_UPDATE_XOR_LOCAL_NAMED, STATEMENT_UPDATE_XOR);
    }

    return -1;
  }

  /// Classify the head first. Each family owns its operand positions.
  public long statementOpcode(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long statementStart
  ) {
    long keyword = sourceTokenCode(source, tokenStarts, tokenLengths, statementStart);
    if (keyword == TOKEN_SET) {
      return STATEMENT_SET_WORD_NAMED;
    }

    if (keyword == TOKEN_SET_BYTE) {
      return STATEMENT_SET_BYTE_NAMED;
    }

    if (keyword == TOKEN_PUT) {
      return STATEMENT_MAP_PUT_NAMED;
    }

    if (keyword == TOKEN_DROP) {
      return STATEMENT_DROP_OWNED_NAMED;
    }

    if (keyword == TOKEN_BYTES) {
      if (
        sourceTokenCode(source, tokenStarts, tokenLengths, statementStart + 3)
          == TOKEN_ALLOCATE_BYTES
      ) {
        return STATEMENT_LOCAL_BYTES_ALLOCATE_NAMED;
      }

      return -1;
    }

    if (keyword == TOKEN_WHILE) {
      return STATEMENT_WHILE_LOCAL_LT_UPDATE_NAMED;
    }

    if (keyword == TOKEN_ASSERT) {
      return assertion(source, tokenStarts, tokenLengths, statementStart);
    }

    if (keyword == TOKEN_RETURN) {
      return returnedValue(source, tokenStarts, tokenLengths, statementStart + 1);
    }

    if (keyword == TOKEN_IF) {
      return conditional(source, tokenStarts, tokenLengths, statementStart + 2);
    }

    if (keyword == TOKEN_LONG) {
      return declaration(source, tokenStarts, tokenLengths, statementStart, true);
    }

    if (keyword == TOKEN_BOOLEAN) {
      return declaration(source, tokenStarts, tokenLengths, statementStart, false);
    }

    return update(source, tokenStarts, statementStart);
  }
}
