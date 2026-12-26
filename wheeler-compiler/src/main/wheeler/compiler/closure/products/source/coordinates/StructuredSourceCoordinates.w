//! Resolves exact statement, loop, call, and physical-value coordinates.

module wheeler.compiler.closure.structured_source_coordinates;

import wheeler.compiler.closure.loop_body_layouts;

classical class StructuredSourceCoordinates {
  private const long MAX_STATEMENTS = 4096;

  /// The block pass groups siblings together. Frame planning and code
  /// composition need the same order across blocks. Both callers pass
  /// zeroed scratch for the callable ends and two one-based indexes.
  public boolean scheduleSourceStatements(
    long callableCount,
    long statementCount,
    borrow mut words statements,
    long callCount,
    borrow mut words callStatements,
    borrow mut words ends,
    borrow mut words work
  ) {
    long owner = 0;
    long row = 0;
    while (row < statementCount) limit MAX_STATEMENTS {
      owner = statements[row];
      if (owner < 0) {
        return false;
      }

      if (callableCount - 1 < owner) {
        return false;
      }

      set(ends, owner, ends[owner] + 1);
      row += 1;
    }

    owner = 1;
    while (owner < callableCount) limit 64 {
      set(ends, owner, ends[owner - 1] + ends[owner]);
      owner += 1;
    }

    // Plain statement tables number from one. Loop tables start at zero.
    long first = 0;
    if (bufferLength(statements) == 6 * MAX_STATEMENTS) {
      first = 1;
    }

    row = 0;
    while (row < statementCount) limit MAX_STATEMENTS {
      owner = statements[row];
      long start = 0;
      if (0 < owner) {
        start = ends[owner - 1];
      }

      long ordinal = statements[LOOP_STATEMENT_ORDINAL_ROW + row];
      if (ordinal < first) {
        return false;
      }

      if (ends[owner] - start + first - 1 < ordinal) {
        return false;
      }

      long position = start + ordinal - first;
      if (work[position] != 0) {
        return false;
      }

      set(work, position, row + 1);
      row += 1;
    }

    // Each statement can own at most one call transfer.
    long call = 0;
    while (call < callCount) limit 256 {
      long statement = callStatements[call];
      if (statement < 0) {
        return false;
      }

      if (statementCount - 1 < statement) {
        return false;
      }

      if (work[MAX_STATEMENTS + statement] != 0) {
        return false;
      }

      set(work, MAX_STATEMENTS + statement, call + 1);
      call += 1;
    }

    return true;
  }

  /// Returns the sole call owned by a statement, or minus one.
  public long callAtStatement(long statement, long callCount, borrow mut words callStatements) {
    long selected = -1;
    long matches = 0;
    long call = 0;
    while (call < callCount) limit 256 {
      if (callStatements[call] == statement) {
        selected = call;
        matches += 1;
      }

      call += 1;
    }

    if (matches != 1) {
      return -1;
    }

    return selected;
  }

  /// Returns the sole child-owning statement at one source ordinal.
  public long statementAtLoop(
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statementRows
  ) {
    long selected = -1;
    long matches = 0;
    long statement = 0;
    while (statement < statementCount) limit MAX_STATEMENTS {
      if (statementRows[statement] == owner) {
        if (statementRows[LOOP_STATEMENT_ORDINAL_ROW + statement] == ordinal) {
          if (0 < statementRows[LOOP_STATEMENT_CHILD_COUNT_ROW + statement]) {
            selected = statement;
            matches += 1;
          }
        }
      }

      statement += 1;
    }

    if (matches != 1) {
      return -1;
    }

    return selected;
  }

  /// Returns the sole statement at one owner-local source ordinal.
  public long statementAtOrdinal(
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statementRows
  ) {
    long selected = -1;
    long matches = 0;
    long statement = 0;
    while (statement < statementCount) limit MAX_STATEMENTS {
      if (statementRows[statement] == owner) {
        if (statementRows[LOOP_STATEMENT_ORDINAL_ROW + statement] == ordinal) {
          selected = statement;
          matches += 1;
        }
      }

      statement += 1;
    }

    if (matches != 1) {
      return -1;
    }

    return selected;
  }

  /// The argument writer needs a physical slot for each named value.
  /// A call leaves its result after the evaluation and transfer windows.
  /// Parameters and ordinary declarations use their mapped local directly.
  public void mapSourceCallValues(
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long callCount,
    borrow mut words callStatements,
    borrow mut words calls,
    borrow mut words widths,
    long valueCount,
    borrow mut words values,
    borrow mut words positions
  ) {
    long row = 0;
    while (row < valueCount) limit LOOP_VALUE_COUNT_LIMIT {
      long owner = values[row];
      long local = values[3 * LOOP_VALUE_COUNT_LIMIT + row];
      long start = physicalValueLocal(
        owner,
        local,
        statementCount,
        statements,
        locals,
        valueCount,
        values,
        physical
      );
      assert(-1 < start);

      long ordinal = values[4 * LOOP_VALUE_COUNT_LIMIT + row];
      if (0 < ordinal) {
        long statement = statementAtOrdinal(owner, ordinal, statementCount, statements);
        assert(-1 < statement);

        long call = callAtStatement(statement, callCount, callStatements);
        if (-1 < call) {
          assert(calls[256 + call] != 0);
          assert(0 < widths[call]);
          start = physical[statement] + widths[call] - 1;
        }
      }

      assert(-1 < start);
      assert(start < 256);
      set(positions, row, start);
      row += 1;
    }
  }

  /// Maps one exact logical value product onto its planned physical local.
  public long physicalValueLocal(
    long owner,
    long local,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words statementLocalRows,
    long valueCount,
    borrow mut words valueRows,
    borrow mut words statementPhysicalStarts
  ) {
    long selected = -1;
    long matches = 0;
    long value = 0;
    while (value < valueCount) limit 1024 {
      if (valueRows[value] == owner) {
        if (valueRows[3072 + value] == local) {
          selected = value;
          matches += 1;
        }
      }

      value += 1;
    }

    if (matches != 1) {
      return -1;
    }

    long ordinal = valueRows[4096 + selected];
    if (ordinal == 0) {
      return local;
    }

    long statement = statementAtOrdinal(owner, ordinal, statementCount, statementRows);
    if (statement < 0) {
      return -1;
    }

    long logicalBase = statementLocalRows[statement];
    if (local < logicalBase) {
      return -1;
    }

    return statementPhysicalStarts[statement] + local - logicalBase;
  }
}
