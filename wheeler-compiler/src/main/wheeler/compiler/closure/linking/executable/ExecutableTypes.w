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

  // A type spelling ends before the declared name or the constructor's
  // opening parenthesis. An index such as values[1] creates no descriptor.
  private boolean sequenceSite(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long count
  ) {
    if (kinds[token] != 1) {
      return false;
    }

    if (count < token + 4) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_SQUARE) == false
    ) {
      return false;
    }

    long close = token + 2;
    if (kinds[close] == 2) {
      close += 1;
    }

    if (count < close + 2) {
      return false;
    }

    if (
      punctuationAt(source, kinds, starts, close, PUNCTUATION_CLOSE_SQUARE) == false
    ) {
      return false;
    }

    if (kinds[close + 1] == 1) {
      return true;
    }

    if (0 < token) {
      return sourceTokenCode(source, starts, lengths, token - 1) == TOKEN_NEW;
    }

    return false;
  }

  // The token walk has numbered every shape, including arrays used only
  // inside a method. Field binding must find a row in that frozen prefix.
  private void bindArrays(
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

  private long sequence(
    borrow utf8 source,
    SourceTypeFront type,
    SourceAggregateProductPlan named,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates
  ) {
    long token = type.nameStartToken;
    assert(type.nameEndToken == token + 1);
    long extent = 0;
    if (type.nextToken == token + 4) {
      extent = parsedSignedNumber(source, starts, lengths, token + 2);
      assert(0 < extent);
    } else {
      assert(type.nextToken == token + 3);
    }

    long last = type.nextToken - 1;
    return sourceSequenceRow(
      named,
      count,
      type.baseType,
      extent,
      starts[token],
      starts[last] + lengths[last] - starts[token],
      aggregates
    );
  }

  /// Walk forward through the original tokens once. Keep qualified names
  /// as token ranges for the same import lookup that binds record fields.
  public long stageSignatureShapes(
    borrow utf8 source,
    long base,
    long owner,
    long firstRow,
    SourceAggregateProductPlan named,
    long tokenCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words uses
  ) {
    long count = named.aggregateCount;
    long token = 0;
    long row = uses[owner];
    long lastRow = uses[TYPE_USE_END + owner];
    while (token < tokenCount) limit MAX_COMPILER_TOKENS {
      boolean signature = false;
      if (row < lastRow) {
        signature = starts[token] == uses[TYPE_USE_START + row] - base;
      }

      if (signature == false) {
        if (
          sequenceSite(source, kinds, starts, lengths, token, tokenCount) == false
        ) {
          token += 1;
          continue;
        }
      }

      SourceTypeFront type = sourceTypeFront(
        source,
        kinds,
        starts,
        lengths,
        tokenCount,
        token,
        false
      );
      assert(type.valid);
      assert(type.nameStartToken == token);
      long local = -1;
      if (type.compound) {
        local = sequence(source, type, named, count, starts, lengths, aggregates);
        assert(-1 < local);
        if (local == count) {
          count += 1;
        }
      }

      if (signature) {
        long last = type.nextToken - 1;
        assert(starts[last] + lengths[last] == uses[TYPE_USE_LIMIT + row] - base);
        if (type.compound) {
          set(uses, TYPE_USE_START + row, firstRow + local);
          set(uses, TYPE_USE_LIMIT + row, -1);
        } else {
          assert(type.baseType < 0);
          set(uses, TYPE_USE_START + row, token);
          set(uses, TYPE_USE_LIMIT + row, type.nameEndToken);
        }

        row += 1;
      }

      token = type.nextToken;
    }

    assert(row == lastRow);
    bindArrays(named, count, aggregates, members);
    return count;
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
