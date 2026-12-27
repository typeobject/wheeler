//! Keeps one source window and one typed frame live while writing linked code.

module wheeler.compiler.closure.body_frame;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.callable_type_products;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.closure.source_nominal_names;
import wheeler.compiler.closure.source_reversible_result_relations;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_member_names;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;
import wheeler.lexer.scanner;

classical class BodyFrame {
  /// The code cursor spans modules. Branches count from the function start.
  public const long CODE_END = 0;
  /// Next instruction in this function.
  public const long BODY_PC = 1;
  /// Next free local. The result prefix lives outside this count.
  public const long LOCAL_END = 2;
  /// Owner of the unqualified names in the current source.
  public const long BODY_OWNER = 3;
  /// Declared result, or zero for a void method.
  public const long EXPECTED_TYPE = 4;
  /// Only state in the root module may reach an executable.
  public const long STATE_COUNT = 5;
  /// Number of token rows populated by the scanner.
  public const long TOKEN_END = 6;
  /// First source byte of each state name in the archive.
  public const long STATE_START = 8;
  /// Byte width of each state name.
  public const long STATE_SIZE = STATE_START + LINKED_STATE_ROWS;
  /// Physical local types, including unnamed evaluation results.
  public const long LOCAL_TYPE = STATE_SIZE + LINKED_STATE_ROWS;
  private const long LOCAL_NAME = LOCAL_TYPE + INTERPRETER_LOCAL_WIDTH;
  /// A copied handle still refers to the loan held by the original local.
  public const long READ_ORIGIN = LOCAL_NAME + INTERPRETER_LOCAL_WIDTH;
  /// One result per pending argument. An owned alias can appear more than once.
  public const long OPERAND = READ_ORIGIN + INTERPRETER_LOCAL_WIDTH;
  /// Exact word code, punctuation scalar or the number marker.
  public const long SYMBOL = OPERAND + MAX_COMPILER_TOKENS;
  /// Absolute name coordinates survive release of the source owner.
  public const long POSITION = SYMBOL + MAX_COMPILER_TOKENS;
  /// Number of bytes in this token.
  public const long TOKEN_SIZE = POSITION + MAX_COMPILER_TOKENS;
  /// A paired delimiter points to its mate in either direction.
  public const long MATE = TOKEN_SIZE + MAX_COMPILER_TOKENS;
  /// A number keeps its negative magnitude so the signed minimum fits.
  /// A Slot type uses this cell for the resolved variant code.
  public const long MAGNITUDE = MATE + MAX_COMPILER_TOKENS;
  /// A nonnegative qualifier selects a module by owner number.
  public const long QUALIFIER = MAGNITUDE + MAX_COMPILER_TOKENS;
  /// Last identifier of a qualified reference or closing angle of a Slot.
  public const long REFERENCE = QUALIFIER + MAX_COMPILER_TOKENS;
  /// Scratch after the token columns belongs to the expression stack.
  public const long FRAME_ROWS = REFERENCE + MAX_COMPILER_TOKENS;
  /// Distinguish numbers from unknown identifiers and punctuation.
  public const long NUMBER_TOKEN = -1;
  /// Only a writeAscii statement consumes a quoted spelling.
  public const long ASCII_TOKEN = -2;
  /// Only the phase parser can consume a number outside the integer grammar.
  public const long ANGLE_TOKEN = -3;

  /// Identifiers include contextual keywords. The scanner keeps punctuation
  /// separate, so these single-byte codes never alias a word.
  public boolean bodyIdentifier(long symbol) {
    if (symbol == 0) {
      return true;
    }

    return 127 < symbol;
  }

  /// Save numeric bits and absolute source coordinates before reusing the
  /// scanner's three columns. Every method shares the same delimiter map.
  public void scanBodyTokens(
    borrow utf8 source,
    long base,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words pairs,
    borrow mut words frame,
    borrow mut words table,
    borrow byteview strings,
    long owner
  ) {
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    assert(0 < count);
    assert(pairSourceGroups(source, kinds, starts, count, pairs));
    set(frame, TOKEN_END, count);
    long slotEnd = -1;
    long token = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      long start = starts[token];
      long size = lengths[token];
      long symbol = NUMBER_TOKEN;
      if (kinds[token] == 2) {
        NumberValue number = parseBodyMagnitude(source, start, start + size);
        if (number.valid) {
          set(frame, MAGNITUDE + token, number.value);
        } else {
          assert(0 < classDomain(frame[SYMBOL]));
          symbol = ANGLE_TOKEN;
        }
      } else {
        if (kinds[token] == 3) {
          symbol = utf8Scalar(source, start);
        } else {
          if (kinds[token] == 6) {
            symbol = ASCII_TOKEN;
          } else {
            assert(kinds[token] == 1);
            symbol = sourceTokenCode(source, starts, lengths, token);
          }
        }
      }

      set(frame, SYMBOL + token, symbol);
      set(frame, POSITION + token, base + start);
      set(frame, TOKEN_SIZE + token, size);
      set(frame, MATE + token, pairs[token]);
      set(frame, QUALIFIER + token, -1);
      set(frame, REFERENCE + token, token);

      // Keep the full name together. The expression splitter must not
      // read a constructor's opening angle as a comparison operator.
      if (symbol == TOKEN_SLOT) {
        if (slotEnd < token) {
          SourceTypeFront type = sourceTypeFront(
            source,
            kinds,
            starts,
            lengths,
            count,
            token,
            false
          );
          if (type.valid) {
            if (token < type.nameStartToken) {
              SlotUse use = sourceSlotUse(source, starts, lengths, token, type);
              long variant = bodySlot(
                table,
                strings,
                owner,
                use.scalar,
                use.extent,
                use.depth
              );

              // The splitter walks forward. The argument scan walks
              // backward from the close, which we have yet to copy.
              slotEnd = use.close;
              set(pairs, slotEnd, token);
              set(frame, MATE + token, slotEnd);
              set(frame, REFERENCE + token, slotEnd);
              set(frame, MAGNITUDE + token, variant);
            }
          }
        }
      }

      token += 1;
    }
  }

  private long findModule(
    borrow byteview archive,
    long base,
    borrow mut words positions,
    borrow mut words widths,
    long first,
    long end,
    long count,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long owner = 0;
    while (owner < count) limit 512 {
      if (
        sameQualifiedModule(
          archive,
          starts[owner],
          lengths[owner],
          base,
          positions,
          widths,
          first,
          end
        )
      ) {
        return owner;
      }

      owner += 1;
    }

    return -1;
  }

  /// A dot alone projects a field. Only an adjacent pair of colons can
  /// turn the preceding dotted name into a module qualifier.
  public void bindBodyQualifiers(
    borrow mut words frame,
    borrow byteview archive,
    long base,
    borrow mut words positions,
    borrow mut words widths,
    long modules,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long token = 1;
    while (token + 2 < frame[TOKEN_END]) limit MAX_COMPILER_TOKENS {
      if (frame[SYMBOL + token] == PUNCTUATION_COLON) {
        if (frame[SYMBOL + token + 1] == PUNCTUATION_COLON) {
          assert(frame[POSITION + token] + 1 == frame[POSITION + token + 1]);
          long first = token - 1;
          while (0 < first) limit MAX_QUALIFIED_NAME_TOKENS {
            if (frame[SYMBOL + first - 1] != PUNCTUATION_DOT) {
              break;
            }

            assert(1 < first);
            first -= 2;
          }

          long owner = findModule(
            archive,
            base,
            positions,
            widths,
            first,
            token,
            modules,
            starts,
            lengths
          );
          assert(-1 < owner);
          set(frame, QUALIFIER + first, owner);
          set(frame, REFERENCE + first, token + 2);
          token += 1;
        }
      }

      token += 1;
    }
  }

  /// Look up a name without discarding a qualifier on an unresolved use.
  public long bodyLookup(
    borrow mut words frame,
    borrow mut words table,
    long namespace,
    long token,
    borrow byteview archive,
    borrow byteview names
  ) {
    long name = frame[REFERENCE + token];
    assert(bodyIdentifier(frame[SYMBOL + name]));
    return bodyDeclaration(
      table,
      namespace,
      frame[BODY_OWNER],
      frame[QUALIFIER + token],
      archive,
      frame[POSITION + name],
      frame[TOKEN_SIZE + name],
      names
    );
  }

  /// Region limits and reversible results take immediate bits. No load
  /// or temporary belongs to the expression in these instruction forms.
  public long bodyImmediate(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    long first,
    long end,
    long type
  ) {
    assert(first < end);
    long word = frame[SYMBOL + first];
    if (word == PUNCTUATION_MINUS) {
      assert(type == TYPE_SIGNED);
      assert(end == first + 2);
      assert(frame[SYMBOL + first + 1] == NUMBER_TOKEN);
      return frame[MAGNITUDE + first + 1];
    }

    assert(end == frame[REFERENCE + first] + 1);
    if (word == NUMBER_TOKEN) {
      assert(type == TYPE_SIGNED);
      return 0 - frame[MAGNITUDE + first];
    }

    if (word == TOKEN_TRUE) {
      assert(type == TYPE_BOOLEAN);
      return 1;
    }

    if (word == TOKEN_FALSE) {
      assert(type == TYPE_BOOLEAN);
      return 0;
    }

    long row = bodyLookup(frame, table, BODY_CONSTANT, first, archive, archive);
    assert(-1 < row);
    assert(table[BODY_SCALAR + row] == type);
    return table[BODY_VALUE + row];
  }

  /// The suffix belongs to the type in a declaration or constructor.
  /// Expression indexing uses the same paired brackets in a separate walk.
  public long afterBodyType(borrow mut words frame, long token) {
    long next = frame[REFERENCE + token] + 1;
    assert(next < frame[TOKEN_END]);
    if (frame[SYMBOL + next] == PUNCTUATION_OPEN_SQUARE) {
      return frame[MATE + next] + 1;
    }

    return next;
  }

  /// Declarations and constructors select the same closed type row.
  public long bodyType(
    borrow mut words frame,
    borrow mut words table,
    long token,
    borrow byteview archive,
    borrow byteview strings
  ) {
    long type = -1;
    if (frame[QUALIFIER + token] < 0) {
      if (token < frame[REFERENCE + token]) {
        assert(frame[SYMBOL + token] == TOKEN_SLOT);
        type = frame[MAGNITUDE + token];
      } else {
        type = sourcePrimitiveType(archive, frame[POSITION + token], frame[TOKEN_SIZE + token]);
      }
    }

    if (type < 0) {
      long row = bodyLookup(frame, table, BODY_NOMINAL, token, archive, strings);
      assert(-1 < row);
      type = table[BODY_TYPE + row];
    }

    assert(0 < type);
    assert(type != TYPE_BYTE_VIEW);
    long next = afterBodyType(frame, token);
    long open = frame[REFERENCE + token] + 1;
    if (next == open) {
      return type;
    }

    long extent = 0;
    if (next != open + 2) {
      assert(next == open + 3);
      assert(frame[SYMBOL + open + 1] == NUMBER_TOKEN);
      extent = 0 - frame[MAGNITUDE + open + 1];
      assert(0 < extent);
    }

    return bodySequence(table, type, extent);
  }

  /// The assembler gives each declared name a distinct slot. Temporaries
  /// share that numbering but have no source token.
  public long bodyLocal(borrow mut words frame, borrow byteview archive, long token) {
    long start = frame[POSITION + token];
    long size = frame[TOKEN_SIZE + token];
    long row = frame[LOCAL_END];
    while (0 < row) limit INTERPRETER_LOCAL_WIDTH {
      row -= 1;
      long name = frame[LOCAL_NAME + row];
      if (-1 < name) {
        if (frame[TOKEN_SIZE + name] == size) {
          long other = frame[POSITION + name];
          if (
            compareSourceStringRanges(archive, start, size, archive, other, size) == 0
          ) {
            return row;
          }
        }
      }
    }

    return -1;
  }

  /// State names keep their declaration order independent of string IDs.
  public long bodyGlobal(borrow mut words frame, borrow byteview archive, long token) {
    long start = frame[POSITION + token];
    long size = frame[TOKEN_SIZE + token];
    long row = 0;
    while (row < frame[STATE_COUNT]) limit LINKED_STATE_ROWS {
      if (frame[STATE_SIZE + row] == size) {
        long other = frame[STATE_START + row];
        if (
          compareSourceStringRanges(archive, start, size, archive, other, size) == 0
        ) {
          return row;
        }
      }

      row += 1;
    }

    return -1;
  }

  /// Keep storage owners as aliases until the operation chooses a move or loan.
  public boolean bodyOwned(long type) {
    if (type < TYPE_REGION) {
      return false;
    }

    return type < TYPE_UTF8 + 1;
  }

  /// Allocate one local in instruction order. The final pass packs exactly
  /// this prefix, so old token names cannot leak into the next function.
  public long bodyTemporary(borrow mut words frame, long type) {
    long local = frame[LOCAL_END];
    assert(local < INTERPRETER_LOCAL_WIDTH);
    assert(0 < type);
    set(frame, LOCAL_TYPE + local, type);
    set(frame, LOCAL_NAME + local, -1);
    set(frame, READ_ORIGIN + local, local);
    set(frame, LOCAL_END, local + 1);
    return local;
  }

  /// A declaration only becomes visible after evaluating its initializer.
  public long bodyBinding(
    borrow mut words frame,
    borrow byteview archive,
    long token,
    long type
  ) {
    assert(bodyIdentifier(frame[SYMBOL + token]));
    assert(sourceValueWordValid(frame[SYMBOL + token]));
    assert(bodyLocal(frame, archive, token) == -1);
    long local = bodyTemporary(frame, type);
    set(frame, LOCAL_NAME + local, token);
    return local;
  }

  /// Parentheses around a complete relation or operand add no instructions.
  /// Each skipped opening parenthesis also removes one token from the end.
  public long resultGrouping(borrow mut words frame, long first, long end) {
    long start = first;
    while (start < end) limit MAX_COMPILER_TOKENS {
      if (frame[SYMBOL + start] != PUNCTUATION_OPEN_PAREN) {
        break;
      }

      if (frame[MATE + start] != end - 1) {
        break;
      }

      start += 1;
      end -= 1;
    }

    assert(start < end);
    return start - first;
  }

  /// A named reversible result selects a relation, never a frame local.
  /// Find the last statement first so the forward walk can check each
  /// binding against the original parameter frame and emit just one fill.
  public long returnedBinding(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    long first,
    long end
  ) {
    long start = end - 1;
    while (first < start) limit MAX_COMPILER_TOKENS {
      if (frame[SYMBOL + start - 1] == PUNCTUATION_SEMICOLON) {
        break;
      }

      start -= 1;
    }

    assert(frame[SYMBOL + start] == TOKEN_RETURN);
    long depth = resultGrouping(frame, start + 1, end - 1);
    long name = start + 1 + depth;
    assert(name + 1 == end - 1 - depth);
    assert(bodyIdentifier(frame[SYMBOL + name]));
    assert(bodyLookup(frame, table, BODY_CONSTANT, name, archive, archive) == -1);
    return name;
  }

  /// Match both the length and every byte. A common prefix does not
  /// identify the expression whose operands the inverse must preserve.
  public boolean selectsBinding(
    borrow mut words frame,
    borrow byteview archive,
    long name,
    long result
  ) {
    assert(bodyIdentifier(frame[SYMBOL + name]));
    assert(sourceValueWordValid(frame[SYMBOL + name]));
    assert(frame[SYMBOL + name + 1] == PUNCTUATION_ASSIGN);
    return compareSourceStringRanges(
      archive,
      frame[POSITION + name],
      frame[TOKEN_SIZE + name],
      archive,
      frame[POSITION + result],
      frame[TOKEN_SIZE + result]
    ) == 0;
  }

  /// Ordinary stores and loop updates both evaluate the right side before
  /// reading the destination. A call in the expression can change a global.
  public void assignBodyValue(
    borrow mut words frame,
    borrow byteview archive,
    borrow mut bytes code,
    long name,
    long operation,
    long value
  ) {
    assert(-1 < value);
    long type = frame[LOCAL_TYPE + value];
    long local = bodyLocal(frame, archive, name);
    long global = -1;
    if (local < 0) {
      global = bodyGlobal(frame, archive, name);
      assert(-1 < global);
      assert(type == TYPE_SIGNED);
      if (operation == PUNCTUATION_ASSIGN) {
        local = value;
      } else {
        local = bodyLoad(frame, code, OPCODE_LOCAL_LOAD_GLOBAL, type, global);
      }
    } else {
      assert(frame[LOCAL_TYPE + local] == type);
    }

    if (operation == PUNCTUATION_ASSIGN) {
      if (global < 0) {
        long move = OPCODE_LOCAL_MOVE;
        if (bodyOwned(type)) {
          move = OPCODE_OWNED_MOVE;
        }

        bodyInstruction(frame, writeBinary(code, frame[CODE_END], move, local, value));
      }
    } else {
      long opcode = resultOperation(operation);
      if (opcode == OPCODE_LOCAL_XOR) {
        assert(type < TYPE_BOOLEAN + 1);
      } else {
        assert(type == TYPE_SIGNED);
      }

      bodyInstruction(
        frame,
        writeTernary(code, frame[CODE_END], opcode, local, local, value)
      );
    }

    if (-1 < global) {
      bodyInstruction(
        frame,
        writeBinary(code, frame[CODE_END], OPCODE_LOCAL_STORE_GLOBAL, global, local)
      );
    }
  }

  /// Each case names the selector's type and a distinct arm of that type.
  /// The source can list the arms in any order, including the final one
  /// whose tag test the emitter omits.
  public long bodyCaseTag(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview strings,
    long selector,
    long token
  ) {
    assert(frame[SYMBOL + token] == TOKEN_CASE);
    long type = bodyType(frame, table, token + 1, archive, strings);
    assert((type & TYPE_KIND_MASK) == TYPE_VARIANT);
    assert(type == frame[LOCAL_TYPE + selector]);
    long name = frame[REFERENCE + token + 1] + 2;
    assert(frame[SYMBOL + name - 1] == PUNCTUATION_DOT);
    long tag = bodyMember(
      table,
      type,
      strings,
      archive,
      frame[POSITION + name],
      frame[TOKEN_SIZE + name]
    );
    assert(-1 < tag);
    return tag;
  }

  /// Each field read declares the user local directly. A separate move
  /// would shift all following frame coordinates by one slot per field.
  public void bindBodyPayload(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview strings,
    borrow mut bytes code,
    long selector,
    long tag,
    long open
  ) {
    long descriptor = bodyDescriptor(table, frame[LOCAL_TYPE + selector]);
    long arm = table[BODY_CHILD + descriptor] + tag;
    long count = table[ARM_WIDTH + arm];
    long first = table[ARM_FIRST + arm];
    long end = frame[MATE + open];
    long token = open + 1;
    long index = 0;
    while (index < count) limit INTERPRETER_LOCAL_WIDTH {
      if (0 < index) {
        assert(frame[SYMBOL + token] == PUNCTUATION_COMMA);
        token += 1;
      }

      assert(token < end);
      long type = bodyType(frame, table, token, archive, strings);
      assert(type == table[FIELD_TYPE + first + index]);
      long name = afterBodyType(frame, token);
      assert(name < end);
      long local = bodyBinding(frame, archive, name, type);
      long cursor = writeQuaternary(
        code,
        frame[CODE_END],
        OPCODE_VARIANT_GET,
        local,
        selector,
        tag,
        index
      );
      bodyInstruction(frame, cursor);
      token = name + 1;
      index += 1;
    }

    assert(token == end);
  }

  /// Advance byte and instruction coordinates together after a checked write.
  public void bodyInstruction(borrow mut words frame, long end) {
    assert(frame[CODE_END] < end);
    set(frame, CODE_END, end);
    set(frame, BODY_PC, frame[BODY_PC] + 1);
  }

  /// Literal bits and load coordinates both occupy the last operand.
  public long bodyLoad(
    borrow mut words frame,
    borrow mut bytes code,
    long opcode,
    long type,
    long operand
  ) {
    long result = bodyTemporary(frame, type);
    bodyInstruction(frame, writeBinary(code, frame[CODE_END], opcode, result, operand));
    return result;
  }

  /// Arithmetic, field reads and indexed loads all produce one fresh value.
  public long bodyOperation(
    borrow mut words frame,
    borrow mut bytes code,
    long opcode,
    long type,
    long left,
    long right
  ) {
    long result = bodyTemporary(frame, type);
    bodyInstruction(
      frame,
      writeTernary(code, frame[CODE_END], opcode, result, left, right)
    );
    return result;
  }
}
