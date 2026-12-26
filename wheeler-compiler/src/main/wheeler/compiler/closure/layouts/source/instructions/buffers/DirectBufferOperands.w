//! Binds the owner and signed operands of direct buffer instructions.

module wheeler.compiler.closure.direct_buffer_operands;

import wheeler.compiler.closure.direct_statement_coordinates;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.structured_source_coordinates;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectBufferOperands {
  /// Negative operand tokens denote absent arguments, never local zero.
  public record BufferForm(long word, long buffer, long index, long value, boolean valid) {}

  /// The operand of a constant load can use all 64 bits, including the sign.
  public record BufferOperand(long load, long operand, long type, boolean valid) {}

  private BufferForm rejected() {
    return new BufferForm(0, -1, -1, -1, false);
  }

  /// Recognizes writes independently of call-target lookup.
  public boolean bufferWriteWord(long word) {
    if (word == TOKEN_SET_OUTPUT_LENGTH) {
      return true;
    }

    return loopBufferSetToken(word);
  }

  private long argumentEnd(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long token,
    long count
  ) {
    if (count - 2 < token) {
      return -1;
    }

    if (kinds[token] == 1) {
      return token + 1;
    }

    long width = signedNumberWidth(source, kinds, starts, token);
    if (width < 1) {
      return -1;
    }

    return token + width;
  }

  private long argumentCount(long word, boolean initializer) {
    if (initializer) {
      if (word == TOKEN_BUFFER_LENGTH) {
        return 1;
      }

      if (word == TOKEN_UTF8_SCALAR) {
        return 2;
      }

      if (word == TOKEN_UTF8_WIDTH) {
        return 2;
      }
    } else {
      if (word == TOKEN_SET_OUTPUT_LENGTH) {
        return 2;
      }

      if (loopBufferSetToken(word)) {
        return 3;
      }
    }

    return -1;
  }

  // An indexed read uses the same argument layout as utf8Scalar. Only
  // the opening separator, closing delimiter and operation differ.
  private BufferForm arguments(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long count,
    long word,
    long buffer,
    long arity
  ) {
    if (kinds[buffer] != 1) {
      return rejected();
    }

    long separator = PUNCTUATION_COMMA;
    long closing = PUNCTUATION_CLOSE_PAREN;
    if (word == 0) {
      separator = PUNCTUATION_OPEN_SQUARE;
      closing = PUNCTUATION_CLOSE_SQUARE;
    }

    long index = -1;
    long value = -1;
    long cursor = buffer + 1;
    long argument = 1;
    while (argument < arity) limit 2 {
      if (count - 4 < cursor) {
        return rejected();
      }

      if (punctuationAt(source, kinds, starts, cursor, separator) == false) {
        return rejected();
      }

      if (argument == 1) {
        index = cursor + 1;
      } else {
        value = cursor + 1;
      }

      cursor = argumentEnd(source, kinds, starts, cursor + 1, count);
      if (cursor < 0) {
        return rejected();
      }

      argument += 1;
    }

    if (count - 2 < cursor) {
      return rejected();
    }

    if (punctuationAt(source, kinds, starts, cursor, closing) == false) {
      return rejected();
    }

    if (
      punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_SEMICOLON) == false
    ) {
      return rejected();
    }

    return new BufferForm(word, buffer, index, value, true);
  }

  /// Requires one complete initializer or write, including the final semicolon.
  public BufferForm directBufferForm(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    boolean initializer
  ) {
    if (token < 0) {
      return rejected();
    }

    if (count - 5 < token) {
      return rejected();
    }

    if (kinds[token] != 1) {
      return rejected();
    }

    if (initializer) {
      if (punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_SQUARE)) {
        return arguments(source, kinds, starts, count, 0, token, 2);
      }
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return rejected();
    }

    long word = sourceTokenCode(source, starts, lengths, token);
    long arity = argumentCount(word, initializer);
    if (arity < 1) {
      return rejected();
    }

    return arguments(source, kinds, starts, count, word, token + 2, arity);
  }

  /// Selects the opcode only after the source owner has a concrete type.
  public long directBufferOpcode(long word, long type) {
    if (type < 0) {
      return -1;
    }

    if (word == TOKEN_BUFFER_LENGTH) {
      return OPCODE_BUFFER_LENGTH;
    }

    if (word == TOKEN_SET_OUTPUT_LENGTH) {
      if (type == TYPE_BYTES_BORROW) {
        return OPCODE_OUTPUT_LENGTH;
      }

      return -1;
    }

    boolean bytesOwner = type == TYPE_BYTES;
    if (type == TYPE_BYTES_BORROW) {
      bytesOwner = true;
    }

    boolean wordsOwner = type == TYPE_WORDS;
    if (type == TYPE_WORDS_BORROW) {
      wordsOwner = true;
    }

    if (word == 0) {
      if (wordsOwner) {
        return OPCODE_WORDS_GET;
      }

      if (type == TYPE_BYTE_VIEW) {
        return OPCODE_BYTES_GET;
      }

      if (bytesOwner) {
        return OPCODE_BYTES_GET;
      }
    }

    if (word == TOKEN_SET_BYTE) {
      if (bytesOwner) {
        return OPCODE_BYTES_SET;
      }
    }

    if (word == TOKEN_SET) {
      if (wordsOwner) {
        return OPCODE_WORDS_SET;
      }
    }

    if (bytesOwner == false) {
      if (type != TYPE_UTF8) {
        if (type != TYPE_UTF8_BORROW) {
          return -1;
        }
      }
    }

    if (word == TOKEN_UTF8_SCALAR) {
      return OPCODE_UTF8_SCALAR;
    }

    if (word == TOKEN_UTF8_WIDTH) {
      return OPCODE_UTF8_WIDTH;
    }

    return -1;
  }

  /// One instruction produces each temporary. Writes end with an effect
  /// that has no destination. Only indexed operations have a third operand.
  public record BufferLayout(boolean copyOwner, long locals, long instructions, long codeBytes) {}

  /// Owned reads alias the original local. A loan or byte view needs a
  /// copy before any index or value expression can use the next local.
  public BufferLayout directBufferLayout(BufferForm form, long type) {
    boolean copyOwner = type != TYPE_BYTES;
    if (type == TYPE_WORDS) {
      copyOwner = false;
    }

    if (type == TYPE_UTF8) {
      copyOwner = false;
    }

    long arguments = 0;
    if (copyOwner) {
      arguments = 1;
    }

    if (-1 < form.index) {
      arguments += 1;
    }

    if (-1 < form.value) {
      arguments += 1;
    }

    long locals = arguments;
    long instructions = arguments + 1;
    if (bufferWriteWord(form.word) == false) {
      locals += 2;
      instructions += 1;
    }

    long codeBytes = instructions * 24;
    if (form.word != TOKEN_BUFFER_LENGTH) {
      if (form.word != TOKEN_SET_OUTPUT_LENGTH) {
        codeBytes += 8;
      }
    }

    return new BufferLayout(copyOwner, locals, instructions, codeBytes);
  }

  private BufferOperand invalid() {
    return new BufferOperand(0, 0, 0, false);
  }

  /// Resolve names in the logical frame, then translate to the physical
  /// local assigned after call and result-slot layout. Literals need no row.
  public BufferOperand directBufferOperand(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    boolean buffer,
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long valueCount,
    borrow mut words values
  ) {
    if (kinds[token] != 1) {
      if (signedNumberValid(source, starts, lengths, token) == false) {
        return invalid();
      }

      long literal = parsedSignedNumber(source, starts, lengths, token);
      return new BufferOperand(OPCODE_LOCAL_CONST, literal, TYPE_SIGNED, true);
    }

    LoopBodyValue name = resolveLoopBodyValue(
      source,
      starts[token],
      lengths[token],
      owner,
      ordinal,
      valueCount,
      values
    );
    if (name.valid == false) {
      return invalid();
    }

    long type = TYPE_SIGNED;
    if (buffer) {
      type = directBufferLocalType(
        source,
        owner,
        name.local,
        valueCount,
        values,
        count,
        starts,
        lengths
      );
      if (type < 0) {
        return invalid();
      }
    } else {
      if (
        signedLoopBodyLocal(
          source,
          owner,
          name.local,
          valueCount,
          values,
          count,
          starts,
          lengths
        ) == false
      ) {
        return invalid();
      }
    }

    long local = physicalValueLocal(
      owner,
      name.local,
      statementCount,
      statements,
      locals,
      valueCount,
      values,
      physical
    );
    if (local < 0) {
      return invalid();
    }

    return new BufferOperand(OPCODE_LOCAL_MOVE, local, type, local < 256);
  }
}
