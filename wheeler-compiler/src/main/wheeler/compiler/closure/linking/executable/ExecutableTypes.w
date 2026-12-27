//! Binds signature ranges to the same descriptors used by fields and frames.

module wheeler.compiler.closure.executable_types;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.callable_type_products;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_products;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class ExecutableTypes {
  private const long MODULES = 512;
  private const long REFERENCES = MAX_CLOSURE_FUNCTIONS + MAX_CLOSURE_PARAMETERS;
  private const long MEMBERS = 256;

  /// Each module owns a run of nonprimitive types in source order. Each
  /// reference starts with byte coordinates and ends with a closure row.
  public const long TYPE_USE_END = MODULES;
  /// First byte, then first token, then the selected aggregate row.
  public const long TYPE_USE_START = 2 * MODULES;
  /// The exclusive end follows the start through both coordinate spaces.
  /// A negative end marks a completed reference.
  public const long TYPE_USE_LIMIT = TYPE_USE_START + REFERENCES;
  /// A public callable cannot expose a private local declaration.
  public const long TYPE_USE_PUBLIC = TYPE_USE_LIMIT + REFERENCES;
  /// One result per callable and one type per parameter can need a lookup.
  public const long TYPE_USE_ROWS = TYPE_USE_PUBLIC + REFERENCES;

  // Signature fronts have checked the source ranges and loan modes.
  // Leave a negative reference in private storage until all declarations
  // have final IDs. Void keeps its separate type code of zero.
  private long stageType(
    borrow byteview archive,
    long start,
    long length,
    long owner,
    long exported,
    borrow mut words uses
  ) {
    long type = sourcePrimitiveType(archive, start, length);
    if (-1 < type) {
      return type;
    }

    long row = uses[TYPE_USE_END + owner];
    assert(row < REFERENCES);
    set(uses, TYPE_USE_START + row, start);
    set(uses, TYPE_USE_LIMIT + row, start + length);
    set(uses, TYPE_USE_PUBLIC + row, exported);
    set(uses, TYPE_USE_END + owner, row + 1);
    return -1 - row;
  }

  /// Stage only the types that need a declaration lookup. Owners with no
  /// callables have empty runs in the fresh reference table.
  public void stageExecutableTypes(
    borrow byteview archive,
    long count,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words resultStarts,
    borrow mut words resultLengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words parameterStarts,
    borrow mut words parameterLengths,
    borrow mut words modes,
    borrow mut words results,
    borrow mut words parameters,
    borrow mut words uses
  ) {
    assert(bufferLength(uses) == TYPE_USE_ROWS);
    long previous = -1;
    long row = 0;
    while (row < count) limit MAX_CLOSURE_FUNCTIONS {
      long owner = owners[row];
      if (owner != previous) {
        long next = 0;
        if (-1 < previous) {
          next = uses[TYPE_USE_END + previous];
        }

        set(uses, owner, next);
        set(uses, TYPE_USE_END + owner, next);
        previous = owner;
      }

      long result = stageType(
        archive,
        resultStarts[row],
        resultLengths[row],
        owner,
        visibility[row],
        uses
      );
      set(results, row, result);
      long parameter = first[row];
      long end = parameter + counts[row];
      while (parameter < end) limit MAX_CALLABLE_PARAMETERS {
        long type = stageType(
          archive,
          parameterStarts[parameter],
          parameterLengths[parameter],
          owner,
          visibility[row],
          uses
        );
        assert(type != 0);
        if (type < 0) {
          assert(modes[parameter] == 0);
        }

        set(parameters, parameter, type);
        parameter += 1;
      }

      row += 1;
    }
  }

  /// Probe at the identifier next to the bracket. Only a declaration or
  /// a constructor can introduce a sequence. An index such as values[1]
  /// has neither a declared name nor a preceding `new`.
  public long sequenceStart(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long count
  ) {
    if (kinds[token] != 1) {
      return -1;
    }

    if (count < token + 4) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_SQUARE) == false
    ) {
      return -1;
    }

    long close = token + 2;
    if (kinds[close] == 2) {
      close += 1;
    }

    if (count < close + 2) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, close, PUNCTUATION_CLOSE_SQUARE) == false
    ) {
      return -1;
    }

    // Recover the full qualifier before asking the shared type parser to
    // check both colons and every intervening identifier.
    long first = token;
    if (2 < first) {
      if (punctuationAt(source, kinds, starts, first - 1, PUNCTUATION_COLON)) {
        first -= 3;
        while (1 < first) limit MAX_QUALIFIED_NAME_TOKENS {
          if (
            punctuationAt(source, kinds, starts, first - 1, PUNCTUATION_DOT) == false
          ) {
            break;
          }

          first -= 2;
        }
      }
    }

    if (kinds[close + 1] == 1) {
      return first;
    }

    if (0 < first) {
      if (sourceTokenCode(source, starts, lengths, first - 1) == TOKEN_NEW) {
        return first;
      }
    }

    return -1;
  }

  /// The token walk has numbered every shape, including arrays used only
  /// inside a method. Field binding must find a row in that frozen prefix.
  public void bindArrayFields(
    SourceAggregateProductPlan named,
    long count,
    borrow mut words aggregates,
    borrow mut words members
  ) {
    long field = 0;
    while (field < named.memberCount) limit MEMBERS {
      if (members[1536 + field] < 0) {
        long row = sourceArrayFieldRow(named, count, field, aggregates, members);
        assert(-1 < row);
        assert(row < count);
        set(members, 1536 + field, 1);
        set(members, 1792 + field, row);
      }

      field += 1;
    }
  }

  /// The bracket follows the last name token even for a dotted qualifier.
  /// A nominal element uses its closure row until final IDs are available.
  public long stageSequence(
    borrow utf8 source,
    SourceTypeFront type,
    long element,
    SourceAggregateProductPlan named,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates
  ) {
    long token = type.nameStartToken;
    long open = type.nameEndToken;
    long extent = 0;
    if (type.nextToken == open + 3) {
      extent = parsedSignedNumber(source, starts, lengths, open + 1);
      assert(0 < extent);
    } else {
      assert(type.nextToken == open + 2);
    }

    long last = type.nextToken - 1;
    return sourceSequenceRow(
      named,
      count,
      element,
      extent,
      starts[token],
      starts[last] + lengths[last] - starts[token],
      aggregates
    );
  }

  /// Both results and arguments use closure IDs. Local ordinal zero can
  /// name different declarations in two modules, even of the same kind.
  public void finishExecutableTypes(
    long count,
    boolean results,
    borrow mut words types,
    borrow mut words uses,
    long aggregateCount,
    borrow mut words aggregates,
    borrow mut words descriptors
  ) {
    long index = 0;
    while (index < count) limit MAX_CLOSURE_PARAMETERS {
      long type = types[index];
      if (type < 0) {
        long reference = -1 - type;
        assert(uses[TYPE_USE_LIMIT + reference] == -1);
        long row = uses[TYPE_USE_START + reference];
        assert(-1 < row);
        assert(row < aggregateCount);
        type = aggregateTypeTag(aggregates[row]) + descriptors[row];
        set(types, index, type);
      }

      // A view or slice borrows its caller's storage. Neither can escape
      // through a result. Other loans need a parameter mode in the source.
      if (results) {
        assert(type != TYPE_BYTE_VIEW);
        assert(type < TYPE_SLICE);
      }

      index += 1;
    }
  }
}
