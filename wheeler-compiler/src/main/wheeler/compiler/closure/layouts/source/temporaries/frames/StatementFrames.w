//! Measures a statement before its destination enters the callable frame.

module wheeler.compiler.closure.statement_frames;

import wheeler.compiler.closure.direct_buffer_operands;
import wheeler.compiler.closure.direct_statement_coordinates;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_argument_products;
import wheeler.compiler.closure.source_global_assertion_profile;
import wheeler.compiler.closure.source_global_references;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class StatementFrames {
  /// The token and length identify a source window. The ordinal orders it
  /// among all statements in the callable, including nested blocks.
  public record FrameInput(
    long token,
    long length,
    long count,
    long word,
    long owner,
    long ordinal,
    long call,
    long effect,
    boolean root,
    boolean guarded
  ) {}

  /// A negative width rejects the statement. A negative destination means
  /// that the statement introduces no name, even if it uses temporaries.
  public record StatementFrame(long width, long destination) {}

  private StatementFrame unnamed(long width) {
    return new StatementFrame(width, -1);
  }

  private StatementFrame declaration(long width) {
    return new StatementFrame(width, width - 1);
  }

  private StatementFrame callFrame(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words calls
  ) {
    long call = input.call;
    long arity = calls[512 + call];
    if (arity < 0) {
      return unnamed(-1);
    }

    if (SOURCE_CALL_ARITY_LIMIT < arity) {
      return unnamed(-1);
    }

    long width = arity * SOURCE_CALL_ARGUMENT_PHASES;
    if (input.guarded) {
      return unnamed(width + SCALAR_RESULT_LOCALS);
    }

    long head = sourceCallHeadTokens(source, kinds, starts, lengths, input.count, input.token);
    if (head == 2) {
      if (input.root == false) {
        return unnamed(-1);
      }
    }

    if (
      sourceCallStatementValid(
        source,
        kinds,
        starts,
        lengths,
        input.count,
        input.token,
        input.length,
        calls[call],
        calls[256 + call],
        arity,
        head
      ) == false
    ) {
      return unnamed(-1);
    }

    if (0 < head) {
      width += SCALAR_RESULT_LOCALS;
    }

    if (head == 3) {
      return declaration(width + SCALAR_RESULT_LOCALS);
    }

    return unnamed(width);
  }

  private long assertionWidth(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals
  ) {
    SourceReversibleResultRelation relation = sourceAssertionRelation(
      source,
      input.token,
      input.count,
      kinds,
      starts,
      lengths
    );
    if (relation.valid == false) {
      return -1;
    }

    if (input.root) {
      long global = globalLiteralAssertionOrdinal(
        relation,
        source,
        starts,
        lengths,
        globalNames,
        globalCount,
        globalStart,
        globals
      );
      if (-1 < global) {
        return 0;
      }
    }

    return scalarRelationValueWidth(relation.kind);
  }

  private long returnWidth(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (punctuationAt(source, kinds, starts, input.token + 1, PUNCTUATION_SEMICOLON)) {
      return 0;
    }

    SourceReversibleResultRelation relation = sourceReversibleResultRelation(
      source,
      input.token,
      input.count,
      kinds,
      starts,
      lengths
    );
    if (relation.valid == false) {
      return -1;
    }

    // Reversible bodies fill the result slot without materializing a
    // separate arithmetic expression in the ordinary return frame.
    if (input.effect != 0) {
      return SCALAR_RESULT_LOCALS;
    }

    return scalarRelationValueWidth(relation.kind);
  }

  private long storeWidth(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals
  ) {
    long token = input.token;
    long opcode = sourceStoreOperation(source, token, input.count, kinds, starts);
    if (opcode < 0) {
      return -1;
    }

    // Compound assignments take an extra token. Only a global also
    // needs a temporary for its old value. Loop bodies plan their own
    // in-place updates with the loop instruction pass.
    long first = token + 2;
    long extra = 0;
    if (opcode != OPCODE_LOCAL_STORE_GLOBAL) {
      first += 1;
      long global = sourceGlobalOrdinal(
        source,
        starts[token],
        lengths[token],
        globalNames,
        globalCount,
        globalStart,
        globals
      );
      if (-1 < global) {
        extra = 1;
      } else {
        if (input.root == false) {
          return -1;
        }
      }
    }

    SourceReversibleResultRelation assigned = sourceScalarRelation(
      source,
      first,
      input.count,
      kinds,
      starts,
      lengths,
      PUNCTUATION_SEMICOLON
    );
    if (assigned.valid) {
      return scalarRelationValueWidth(assigned.kind) + extra;
    }

    return SCALAR_RESULT_LOCALS + extra;
  }

  private long ownerType(
    FrameInput input,
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long valueCount,
    borrow mut words values
  ) {
    LoopBodyValue buffer = resolveLoopBodyValue(
      source,
      starts[token],
      lengths[token],
      input.owner,
      input.ordinal,
      valueCount,
      values
    );
    if (buffer.valid == false) {
      return -1;
    }

    return directBufferLocalType(
      source,
      input.owner,
      buffer.local,
      valueCount,
      values,
      input.count,
      starts,
      lengths
    );
  }

  private long bufferWidth(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long valueCount,
    borrow mut words values
  ) {
    boolean initializer = input.word == TOKEN_LONG;
    long token = input.token;
    if (initializer) {
      token += 3;
    } else {
      if (bufferWriteWord(input.word) == false) {
        return 0;
      }
    }

    BufferForm form = directBufferForm(
      source,
      token,
      input.count,
      kinds,
      starts,
      lengths,
      initializer
    );
    if (form.valid == false) {
      return 0;
    }

    long type = ownerType(input, source, starts, lengths, form.buffer, valueCount, values);
    if (type < 0) {
      return -1;
    }

    BufferLayout layout = directBufferLayout(form, type);
    return layout.locals;
  }

  // Indexed loop copies borrow the destination and the source separately.
  // An offset adds a literal and an arithmetic result to the index frame.
  private long copyWidth(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long valueCount,
    borrow mut words values
  ) {
    long width = 3;
    long operand = input.token + 2;
    while (operand < input.token + 7) limit 2 {
      long type = ownerType(input, source, starts, lengths, operand, valueCount, values);
      if (type < 0) {
        return -1;
      }

      if (type != TYPE_WORDS) {
        if (type != TYPE_BYTES) {
          width += 1;
        }
      }

      operand += 4;
    }

    if (input.token + 9 < input.count) {
      if (punctuationAt(source, kinds, starts, input.token + 9, PUNCTUATION_PLUS)) {
        width += 2;
      }
    }

    return width;
  }

  private StatementFrame localFrame(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long valueCount,
    borrow mut words values
  ) {
    long token = input.token;
    if (token + 7 < input.count) {
      if (loopBufferSetToken(input.word)) {
        if (punctuationAt(source, kinds, starts, token + 7, PUNCTUATION_OPEN_SQUARE)) {
          return unnamed(
            copyWidth(input, source, kinds, starts, lengths, valueCount, values)
          );
        }
      }
    }

    long opcode = statementOpcode(source, starts, lengths, token);
    long width = 0;
    long result = -1;
    if (-1 < opcode) {
      width = statementLocalCount(opcode);
      result = statementResultLocal(opcode, 0);
    } else {
      if (kinds[token] == 1) {
        if (kinds[token + 1] == 1) {
          // Aggregate declarations reserve a carrier and a destination.
          width = 2;
          result = 1;
        }
      }
    }

    if (token + 7 < input.count) {
      if (punctuationAt(source, kinds, starts, token + 4, PUNCTUATION_OPEN_SQUARE)) {
        if (opcode < 0) {
          long type = ownerType(
            input,
            source,
            starts,
            lengths,
            token + 3,
            valueCount,
            values
          );
          if (type < 0) {
            return unnamed(-1);
          }

          width = 4;
          if (type == TYPE_WORDS) {
            width = 3;
          }
        }

        if (kinds[token + 5] != 1) {
          if (kinds[token + 7] == 1) {
            width += 2;
          }
        }

        return declaration(width);
      }
    }

    return new StatementFrame(width, result);
  }

  /// A call owns its complete statement window. Scalar and buffer
  /// initializers otherwise use the same relations as their encoders.
  public StatementFrame statementFrame(
    FrameInput input,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    borrow mut words calls,
    long valueCount,
    borrow mut words values
  ) {
    if (-1 < input.call) {
      return callFrame(input, source, kinds, starts, lengths, calls);
    }

    if (input.guarded) {
      // A bare Boolean takes one load. A comparison evaluates two
      // operands before writing the Boolean that controls the branch.
      SourceReversibleResultRelation condition = sourceScalarRelation(
        source,
        input.token + 2,
        input.count,
        kinds,
        starts,
        lengths,
        PUNCTUATION_CLOSE_PAREN
      );
      if (condition.valid == false) {
        return unnamed(-1);
      }

      return unnamed(scalarRelationValueWidth(condition.kind));
    }

    if (input.word == TOKEN_RETURN) {
      return unnamed(returnWidth(input, source, kinds, starts, lengths));
    }

    if (input.word == TOKEN_ASSERT) {
      return unnamed(
        assertionWidth(
          input,
          source,
          kinds,
          starts,
          lengths,
          globalNames,
          globalCount,
          globalStart,
          globals
        )
      );
    }

    boolean declares = input.word == TOKEN_LONG;
    if (input.word == TOKEN_BOOLEAN) {
      declares = true;
    }

    if (declares) {
      SourceReversibleResultRelation relation = sourceScalarRelation(
        source,
        input.token + 3,
        input.count,
        kinds,
        starts,
        lengths,
        PUNCTUATION_SEMICOLON
      );
      if (relation.valid) {
        return declaration(scalarRelationValueWidth(relation.kind) + SCALAR_RESULT_LOCALS);
      }
    } else {
      long store = storeWidth(
        input,
        source,
        kinds,
        starts,
        lengths,
        globalNames,
        globalCount,
        globalStart,
        globals
      );
      if (-1 < store) {
        return unnamed(store);
      }
    }

    if (input.root) {
      long width = bufferWidth(input, source, kinds, starts, lengths, valueCount, values);
      if (width != 0) {
        if (declares) {
          return declaration(width);
        }

        return unnamed(width);
      }
    }

    return localFrame(input, source, kinds, starts, lengths, valueCount, values);
  }
}
