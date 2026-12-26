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

  /// Calls and loop operands share one map. Each declaration leaves its
  /// named value after its temporaries, including any owner reborrow.
  /// Parameter rows describe the name alone and have no initializer.
  public void mapSourceValues(
    long statementCount,
    borrow mut words statements,
    borrow mut words physical,
    borrow mut words widths,
    long valueCount,
    borrow mut words values,
    borrow mut words positions
  ) {
    long row = 0;
    while (row < valueCount) limit LOOP_VALUE_COUNT_LIMIT {
      long start = values[3 * LOOP_VALUE_COUNT_LIMIT + row];
      long name = values[LOOP_VALUE_COUNT_LIMIT + row];
      if (values[5 * LOOP_VALUE_COUNT_LIMIT + row] != name) {
        long ordinal = values[4 * LOOP_VALUE_COUNT_LIMIT + row];
        long statement = statementAtOrdinal(values[row], ordinal, statementCount, statements);
        assert(-1 < statement);
        assert(0 < widths[statement]);
        assert(-1 < physical[statement]);
        assert(widths[statement] < 257 - physical[statement]);
        start = physical[statement] + widths[statement] - 1;
      }

      assert(-1 < start);
      assert(start < 256);
      set(positions, row, start);
      row += 1;
    }
  }

  private long valueRow(long owner, long local, long valueCount, borrow mut words valueRows) {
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

    return selected;
  }

  /// The two sides of a loop condition use the same named slots as its
  /// body. A literal has no slot, even when its bits match a local number.
  public void mapLoopConditions(
    long loopCount,
    borrow mut words loops,
    borrow mut words conditions,
    long valueCount,
    borrow mut words values,
    borrow mut words positions
  ) {
    long loop = 0;
    while (loop < loopCount) limit 256 {
      long condition = loops[768 + loop];
      long kind = 256 + condition;
      while (kind < 1024 + condition) limit 2 {
        if (conditions[kind] == 1) {
          long local = conditions[kind + 256];
          long row = valueRow(loops[loop], local, valueCount, values);
          assert(-1 < row);
          set(conditions, kind + 256, positions[row]);
        }

        kind += 512;
      }

      loop += 1;
    }
  }

  /// Direct statement widths agree with their logical layouts. Shift
  /// each declaration by the start of its planned physical frame.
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
    long selected = valueRow(owner, local, valueCount, valueRows);
    if (selected < 0) {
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
