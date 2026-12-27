//! Emits canonical global and aggregate sections from counted closure products.

module wheeler.compiler.closure.linked_aggregate_sections;

import wheeler.compiler.closure.aggregate_descriptor_rows;
import wheeler.compiler.closure.linked_local_types;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.type_codes;

classical class LinkedAggregateSections {
  private const long AGGREGATE_ROWS = 9 * MAX_AGGREGATES;
  private const long CASE_ROWS = 4 * MAX_CASES;
  private const long GLOBAL_ROWS = 5 * MAX_GLOBALS;
  private const long MEMBER_ROWS = 4 * MAX_MEMBERS;
  private const long MAX_MODULES = 512;
  private const long MAX_STRINGS = 16384;
  private const long WORD_BYTES = 4;
  private const long WORD_LIMIT = 4294967296;

  private record Tables(long aggregates, long strings) {}

  // Walk exactly the same words twice. The first pass checks every name,
  // owner, type and byte extent before the second pass writes the header.
  private long word(borrow mut bytes output, long cursor, long value, boolean emit) {
    assert(-1 < value);
    assert(value < WORD_LIMIT);
    if (emit) {
      return writeUnsignedLittleEndian(output, cursor, value, WORD_BYTES);
    }

    return cursor + WORD_BYTES;
  }

  private void requireTables(
    Tables tables,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids,
    long start,
    long capacity
  ) {
    assert(-1 < start);
    assert(start < capacity + 1);
    assert(-1 < tables.aggregates);
    assert(tables.aggregates < MAX_AGGREGATES + 1);
    assert(-1 < tables.strings);
    assert(tables.strings < MAX_STRINGS + 1);
    assert(bufferLength(bases) == MAX_MODULES);
    assert(bufferLength(strings) == MAX_STRINGS);
    assert(bufferLength(aggregates) == AGGREGATE_ROWS);
    assert(bufferLength(members) == MEMBER_ROWS);
    assert(bufferLength(ids) == MAX_AGGREGATES);
  }

  private long stringId(long base, long local, long count, borrow mut words strings) {
    assert(-1 < base);
    assert(-1 < local);
    assert(local < count - base);
    long selected = strings[base + local];
    assert(-1 < selected);
    assert(selected < count);
    return selected;
  }

  private long globalsAt(
    long count,
    borrow mut words globals,
    Tables tables,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words ids,
    borrow mut bytes output,
    long cursor,
    boolean emit
  ) {
    cursor = word(output, cursor, count, emit);
    long row = 0;
    while (row < count) limit MAX_GLOBALS {
      long name = stringId(/* base= */ 0, globals[row], tables.strings, strings);
      long type = linkedTypeCode(
        globals[MAX_GLOBALS + row],
        globals[4 * MAX_GLOBALS + row],
        tables.aggregates,
        aggregates,
        ids
      );
      cursor = word(output, cursor, name, emit);
      cursor = word(output, cursor, type, emit);
      cursor = word(output, cursor, globals[2 * MAX_GLOBALS + row], emit);
      cursor = word(output, cursor, globals[3 * MAX_GLOBALS + row], emit);
      row += 1;
    }

    return cursor;
  }

  /// Resolve fields for both the instruction writer and the type section.
  /// A public import names a closure row. Local references use the
  /// declaring module's type map even when the reader lives elsewhere.
  public long linkedFieldType(
    long type,
    long row,
    long total,
    borrow mut words aggregates,
    borrow mut words ids
  ) {
    long owner = aggregates[MAX_AGGREGATES + row];
    assert(0 < type);
    if (type < TYPE_SOURCE_METADATA_SCALE) {
      return linkedTypeCode(type, owner, total, aggregates, ids);
    }

    long target = type - TYPE_SOURCE_METADATA_SCALE;
    assert(target < row);
    if (aggregates[MAX_AGGREGATES + target] == owner) {
      // A sequence uses a closure reference even for a local element.
      // Named fields in this module must use their local type IDs.
      assert(1 < aggregates[row]);
      assert(aggregates[row] < 4);
    }

    long id = ids[target];
    assert(-1 < id);
    assert(id < total);
    if (aggregates[target] == 1) {
      return TYPE_RECORD + id;
    }

    assert(aggregates[target] == 4);
    return TYPE_VARIANT + id;
  }

  // A record and a variant arm have the same field encoding. The owner
  // pair prevents a forged range from stealing another arm's fields.
  private long fieldsAt(
    long row,
    long arm,
    long first,
    long count,
    Tables tables,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long cursor,
    boolean emit
  ) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_MEMBERS - first + 1);
    long owner = aggregates[MAX_AGGREGATES + row];
    long base = bases[owner];
    cursor = word(output, cursor, count, emit);
    long field = first;
    while (field < first + count) limit MAX_MEMBERS {
      assert(members[field] == row);
      assert(members[MAX_MEMBERS + field] == arm);
      long name = stringId(base, members[2 * MAX_MEMBERS + field], tables.strings, strings);
      long type = linkedFieldType(
        members[3 * MAX_MEMBERS + field],
        row,
        tables.aggregates,
        aggregates,
        ids
      );
      cursor = word(output, cursor, name, emit);
      cursor = word(output, cursor, type, emit);
      field += 1;
    }

    return cursor;
  }

  private long namedHeader(
    long row,
    long id,
    Tables tables,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut bytes output,
    long cursor,
    boolean emit
  ) {
    long owner = aggregates[MAX_AGGREGATES + row];
    assert(-1 < owner);
    assert(owner < MAX_MODULES);
    long local = aggregates[3 * MAX_AGGREGATES + row];
    long name = stringId(bases[owner], local, tables.strings, strings);
    cursor = word(output, cursor, id, emit);
    return word(output, cursor, name, emit);
  }

  // Section three can be requested on its own. Reject a broken member
  // type even when section four will carry its case and field name.
  private void checkVariantTypes(
    long row,
    long total,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids
  ) {
    long first = aggregates[6 * MAX_AGGREGATES + row];
    long count = aggregates[7 * MAX_AGGREGATES + row];
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_MEMBERS - first + 1);

    long field = first;
    while (field < first + count) limit MAX_MEMBERS {
      assert(members[field] == row);
      long type = members[3 * MAX_MEMBERS + field];
      assert(0 < linkedFieldType(type, row, total, aggregates, ids));
      field += 1;
    }
  }

  private long recordsAt(
    Tables tables,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long start,
    boolean emit
  ) {
    long cursor = start + WORD_BYTES;
    long count = 0;
    long row = 0;
    while (row < tables.aggregates) limit MAX_AGGREGATES {
      long kind = aggregates[row];
      assert(0 < kind);
      assert(kind < 5);
      assert(-1 < ids[row]);
      if (kind == 4) {
        if (emit == false) {
          checkVariantTypes(row, tables.aggregates, aggregates, members, ids);
        }
      }

      if (kind == 1) {
        assert(ids[row] == count);
        cursor = namedHeader(
          row,
          count,
          tables,
          bases,
          strings,
          aggregates,
          output,
          cursor,
          emit
        );
        cursor = fieldsAt(
          row,
          /* arm= */ -1,
          aggregates[6 * MAX_AGGREGATES + row],
          aggregates[7 * MAX_AGGREGATES + row],
          tables,
          bases,
          strings,
          aggregates,
          members,
          ids,
          output,
          cursor,
          emit
        );
        count += 1;
      }

      row += 1;
    }

    assert(word(output, start, count, emit) == start + WORD_BYTES);
    return cursor;
  }

  private long sequencesAt(
    long kind,
    long total,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long start,
    boolean emit
  ) {
    // Keep one local row per declaring module for type lookup. Only the
    // first occurrence contributes a descriptor to the final byte stream.
    long cursor = start + WORD_BYTES;
    long count = 0;
    long row = 0;
    while (row < total) limit MAX_AGGREGATES {
      if (aggregates[row] == kind) {
        long first = firstSequenceRow(row, aggregates, members);
        assert(ids[first] == ids[row]);
        if (first == row) {
          assert(ids[row] == count);
          long field = aggregates[6 * MAX_AGGREGATES + row];
          long type = linkedFieldType(
            members[3 * MAX_MEMBERS + field],
            row,
            total,
            aggregates,
            ids
          );
          cursor = word(output, cursor, count, emit);
          cursor = word(output, cursor, type, emit);
          if (kind == 2) {
            long extent = aggregates[8 * MAX_AGGREGATES + row];
            assert(0 < extent);
            cursor = word(output, cursor, extent, emit);
          }

          count += 1;
        }
      }

      row += 1;
    }

    assert(word(output, start, count, emit) == start + WORD_BYTES);
    return cursor;
  }

  /// Emits section type 3: globals, records, arrays and slices.
  public long emitLinkedTypeSection(
    long globalCount,
    borrow mut words globals,
    long aggregateCount,
    long stringCount,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long start
  ) {
    Tables tables = new Tables(aggregateCount, stringCount);
    requireTables(
      tables,
      bases,
      strings,
      aggregates,
      members,
      ids,
      start,
      bufferLength(output)
    );
    assert(-1 < globalCount);
    assert(globalCount < MAX_GLOBALS + 1);
    assert(bufferLength(globals) == GLOBAL_ROWS);

    long length = 0;
    long pass = 0;
    while (pass < 2) limit 2 {
      boolean emit = pass == 1;
      long cursor = globalsAt(
        globalCount,
        globals,
        tables,
        strings,
        aggregates,
        ids,
        output,
        start,
        emit
      );
      cursor = recordsAt(
        tables,
        bases,
        strings,
        aggregates,
        members,
        ids,
        output,
        cursor,
        emit
      );
      cursor = sequencesAt(
        2,
        aggregateCount,
        aggregates,
        members,
        ids,
        output,
        cursor,
        emit
      );
      cursor = sequencesAt(
        3,
        aggregateCount,
        aggregates,
        members,
        ids,
        output,
        cursor,
        emit
      );
      assert(cursor < bufferLength(output) + 1);
      length = cursor - start;
      pass += 1;
    }

    return length;
  }

  private long casesAt(
    long row,
    long total,
    Tables tables,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long cursor,
    boolean emit
  ) {
    long base = bases[aggregates[MAX_AGGREGATES + row]];
    long first = aggregates[4 * MAX_AGGREGATES + row];
    long count = aggregates[5 * MAX_AGGREGATES + row];
    assert(-1 < first);
    assert(0 < count);
    assert(count < total - first + 1);
    cursor = word(output, cursor, count, emit);

    long field = aggregates[6 * MAX_AGGREGATES + row];
    long arm = first;
    while (arm < first + count) limit MAX_CASES {
      assert(cases[arm] == row);
      assert(cases[2 * MAX_CASES + arm] == field);
      long width = cases[3 * MAX_CASES + arm];
      long name = stringId(base, cases[MAX_CASES + arm], tables.strings, strings);
      cursor = word(output, cursor, name, emit);
      cursor = fieldsAt(
        row,
        arm,
        field,
        width,
        tables,
        bases,
        strings,
        aggregates,
        members,
        ids,
        output,
        cursor,
        emit
      );
      field += width;
      arm += 1;
    }

    assert(field - aggregates[6 * MAX_AGGREGATES + row] == aggregates[7 * MAX_AGGREGATES + row]);
    return cursor;
  }

  /// Emits section type 4: variants, cases and fields.
  public long emitLinkedVariantSection(
    long aggregateCount,
    long caseCount,
    long stringCount,
    borrow mut words bases,
    borrow mut words strings,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words ids,
    borrow mut bytes output,
    long start
  ) {
    Tables tables = new Tables(aggregateCount, stringCount);
    requireTables(
      tables,
      bases,
      strings,
      aggregates,
      members,
      ids,
      start,
      bufferLength(output)
    );
    assert(-1 < caseCount);
    assert(caseCount < MAX_CASES + 1);
    assert(bufferLength(cases) == CASE_ROWS);

    long length = 0;
    long pass = 0;
    while (pass < 2) limit 2 {
      boolean emit = pass == 1;
      long cursor = start + WORD_BYTES;
      long count = 0;
      long covered = 0;
      long row = 0;
      while (row < aggregateCount) limit MAX_AGGREGATES {
        if (aggregates[row] == 4) {
          assert(ids[row] == count);
          assert(aggregates[4 * MAX_AGGREGATES + row] == covered);
          cursor = namedHeader(
            row,
            count,
            tables,
            bases,
            strings,
            aggregates,
            output,
            cursor,
            emit
          );
          cursor = casesAt(
            row,
            caseCount,
            tables,
            bases,
            strings,
            aggregates,
            cases,
            members,
            ids,
            output,
            cursor,
            emit
          );
          covered += aggregates[5 * MAX_AGGREGATES + row];
          count += 1;
        }

        row += 1;
      }

      assert(covered == caseCount);
      assert(cursor < bufferLength(output) + 1);
      assert(word(output, start, count, emit) == start + WORD_BYTES);
      length = cursor - start;
      pass += 1;
    }

    return length;
  }
}
