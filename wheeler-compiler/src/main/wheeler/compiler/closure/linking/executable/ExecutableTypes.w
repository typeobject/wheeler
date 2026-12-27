//! Binds signature ranges to the same descriptors used by fields and frames.

module wheeler.compiler.closure.executable_types;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.callable_type_products;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_products;
import wheeler.compiler.closure.source_aggregate_strings;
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

    if (lengths[token] == 4) {
      if (punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_LESS_THAN)) {
        if (sourceTokenCode(source, starts, lengths, token) == TOKEN_SLOT) {
          SourceTypeFront slot = sourceTypeFront(
            source,
            kinds,
            starts,
            lengths,
            count,
            token,
            false
          );
          if (slot.valid) {
            return token;
          }
        }
      }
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

  /// The payload array and the outer sequence each have their own row.
  public record SequenceUse(long row, long count) {}

  /// Resolve Slot payloads before the sequence that can wrap the variant.
  /// The first pass already numbered the private variants in source order.
  public SequenceUse stageSequence(
    borrow utf8 source,
    long first,
    SourceTypeFront type,
    long element,
    long base,
    SourceAggregateProductPlan named,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words aggregates
  ) {
    long token = type.nameStartToken;
    long open = type.nameEndToken;
    if (first < token) {
      SlotUse use = sourceSlotUse(source, starts, lengths, first, type);
      long slot = sourceSlotRow(use, use.depth, named.aggregateCount, aggregates);
      assert(-1 < slot);
      if (0 < use.extent) {
        long array = sourceSequenceRow(
          named,
          count,
          element,
          use.extent,
          starts[token],
          lengths[token],
          aggregates
        );
        assert(-1 < array);
        if (count == array) {
          count += 1;
        }
      }

      open = use.close + 1;
      if (open == type.nextToken) {
        return new SequenceUse(slot, count);
      }

      element = TYPE_SOURCE_METADATA_SCALE + base + slot;
    }

    long extent = 0;
    if (type.nextToken == open + 3) {
      extent = parsedSignedNumber(source, starts, lengths, open + 1);
      assert(0 < extent);
    } else {
      assert(type.nextToken == open + 2);
    }

    long last = type.nextToken - 1;
    long row = sourceSequenceRow(
      named,
      count,
      element,
      extent,
      starts[first],
      starts[last] + lengths[last] - starts[first],
      aggregates
    );
    assert(-1 < row);
    if (row == count) {
      count += 1;
    }

    return new SequenceUse(row, count);
  }

  // The parser has checked the scalar and the native array width. Use
  // decimal extents and omit trivia from the generated variant name.
  private long slotName(
    borrow mut bytes pool,
    long cursor,
    long depth,
    long scalar,
    long extent
  ) {
    long first = cursor;
    long level = 0;
    while (level < depth) limit 64 {
      writeAscii(pool, cursor, "Slot<");
      cursor += 5;
      level += 1;
    }

    if (scalar == TYPE_BOOLEAN) {
      writeAscii(pool, cursor, "boolean");
      cursor += 7;
    } else {
      if (scalar == TYPE_DONE) {
        writeAscii(pool, cursor, "Done");
      } else {
        assert(scalar == TYPE_SIGNED);
        writeAscii(pool, cursor, "long");
      }

      cursor += 4;
    }

    if (0 < extent) {
      assert(extent < MAX_NATIVE_FIXED_ARRAY_LENGTH + 1);
      setByte(pool, cursor, PUNCTUATION_OPEN_SQUARE);
      cursor += 1;
      if (9 < extent) {
        setByte(pool, cursor, 48 + extent / 10);
        cursor += 1;
      }

      setByte(pool, cursor, 48 + extent % 10);
      setByte(pool, cursor + 1, PUNCTUATION_CLOSE_SQUARE);
      cursor += 2;
    }

    while (0 < level) limit 64 {
      setByte(pool, cursor, PUNCTUATION_GREATER_THAN);
      cursor += 1;
      level -= 1;
    }

    assert(cursor - first < 257);
    return cursor;
  }

  // Only names use this pool. The source and its scanner coordinates
  // stay unchanged. Shared arm and field names occupy the first 18 bytes
  // after the original ranges. No parser consumes the pool.
  private utf8 slotNames(
    borrow mut region arena,
    borrow byteview archive,
    long base,
    long size,
    long count,
    borrow mut words rows,
    borrow mut words cases,
    borrow mut words members
  ) {
    bytes pool = allocateBytes(arena, size + 18 + 256 * count);
    long i = 0;
    while (i < size) limit 32768 {
      setByte(pool, i, archive[base + i]);
      i += 1;
    }

    writeAscii(pool, size, "VacantHoldingvalue");
    long cursor = size + 18;
    long row = 0;
    while (row < count) limit 64 {
      long depth = rows[576 + row];
      if (0 < depth) {
        long start = cursor;
        cursor = slotName(pool, start, depth, rows[640 + row], rows[704 + row]);
        set(rows, 64 + row, start);
        set(rows, 128 + row, cursor - start);

        long arm = rows[192 + row];
        set(cases, 128 + arm, size);
        set(cases, 256 + arm, 6);
        set(cases, 128 + arm + 1, size + 6);
        set(cases, 256 + arm + 1, 7);
        long field = rows[320 + row];
        set(members, 512 + field, size + 13);
        set(members, 768 + field, 5);
      }

      row += 1;
    }

    return freezeUtf8(pool);
  }

  /// The caller uses the expanded nominal count when searching imports.
  public record ModuleLayouts(
    ProjectedSourceAggregatePlan layout,
    SourceAggregateStringPlan strings,
    long named
  ) {}

  private ModuleLayouts publishLayouts(
    borrow utf8 pool,
    long owner,
    long named,
    SourceAggregateProductPlan plan,
    borrow mut words rows,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words projected,
    borrow mut words arms,
    borrow mut words fields,
    borrow mut words localStarts,
    borrow mut words localLengths,
    SourceAggregateStringPlan before,
    borrow mut bytes names,
    borrow mut words ranks,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    ProjectedSourceAggregatePlan layout = projectSourceAggregateLayouts(
      pool,
      owner,
      plan.aggregateCount,
      plan.caseCount,
      plan.memberCount,
      rows,
      cases,
      members,
      projected,
      arms,
      fields,
      localStarts,
      localLengths
    );

    // Structural descriptors have no string in the final container.
    SourceAggregateStringPlan strings = appendSourceAggregateStrings(
      pool,
      owner,
      layout.stringCount - (layout.aggregateCount - named),
      localStarts,
      localLengths,
      before.archiveBytes,
      before.stringCount,
      names,
      ranks,
      starts,
      lengths
    );
    return new ModuleLayouts(layout, strings, named);
  }

  /// Only a module with generated variants needs a second name window.
  public ModuleLayouts projectExecutableTypes(
    borrow utf8 source,
    borrow byteview archive,
    long base,
    long owner,
    long declared,
    long named,
    SourceAggregateProductPlan plan,
    borrow mut words rows,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words projected,
    borrow mut words arms,
    borrow mut words fields,
    borrow mut words localStarts,
    borrow mut words localLengths,
    SourceAggregateStringPlan before,
    borrow mut bytes names,
    borrow mut words ranks,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (declared == named) {
      return publishLayouts(
        source,
        owner,
        named,
        plan,
        rows,
        cases,
        members,
        projected,
        arms,
        fields,
        localStarts,
        localLengths,
        before,
        names,
        ranks,
        starts,
        lengths
      );
    }

    // The three shared spellings take 18 bytes. Each of the 64
    // descriptors can add at most one 256-byte name to the source.
    region arena = new region(/* bytes= */ 49170, /* allocations= */ 1);
    utf8 pool = slotNames(
      arena,
      archive,
      base,
      bufferLength(source),
      named,
      rows,
      cases,
      members
    );
    ModuleLayouts result = publishLayouts(
      pool,
      owner,
      named,
      plan,
      rows,
      cases,
      members,
      projected,
      arms,
      fields,
      localStarts,
      localLengths,
      before,
      names,
      ranks,
      starts,
      lengths
    );
    drop(pool);
    drop(arena);
    return result;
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
