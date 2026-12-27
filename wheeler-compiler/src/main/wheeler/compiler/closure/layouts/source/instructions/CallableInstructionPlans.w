//! Composes callable-local direct and structured-loop instruction windows.

module wheeler.compiler.closure.callable_instruction_plans;

classical class CallableInstructionPlans {
  private const long CALLABLES = 64;
  private const long BLOCKS = 1024;
  private const long CODE_CAPACITY = 262144;
  private const long INSTRUCTION_CAPACITY = 65535;
  private const long STATEMENTS = 4096;
  private const long HEADERS = 8 * STATEMENTS;
  private const long STAGING_BYTES = 2 * STATEMENTS * 8;

  /// Reports one complete callable-local instruction composition.
  public record CallableInstructionPlan(
    long productCount,
    long instructionCount,
    long directLength,
    long loopLength,
    boolean valid
  ) {}

  /// Only a nonempty run within one callable can carry an instruction identity.
  public boolean callableInstructionRun(long first, long count) {
    if (first < 0) {
      return false;
    }

    if (count < 1) {
      return false;
    }

    return count < INSTRUCTION_CAPACITY - first + 1;
  }

  private CallableInstructionPlan invalid() {
    return new CallableInstructionPlan(0, 0, 0, 0, false);
  }

  // Direct and loop bytes live in separate streams. Validate each prefix in
  // storage order and map each root statement to its one-based window row.
  private CallableInstructionPlan indexWindows(
    long statementCount,
    long count,
    borrow mut words windows,
    borrow mut words byStatement
  ) {
    long direct = 0;
    long loops = 0;
    long total = 0;
    long row = 0;
    while (row < count) limit STATEMENTS {
      long statement = windows[row];
      if (statement < 0) {
        return invalid();
      }

      if (statementCount - 1 < statement) {
        return invalid();
      }

      if (byStatement[statement] != 0) {
        return invalid();
      }

      long instructions = windows[2 * STATEMENTS + row];
      if (!callableInstructionRun(0, instructions)) {
        return invalid();
      }

      long kind = windows[STATEMENTS + row];
      long start = windows[3 * STATEMENTS + row];
      long length = windows[4 * STATEMENTS + row];
      if (length < 1) {
        return invalid();
      }

      if (kind == 0) {
        if (start != direct) {
          return invalid();
        }

        if (CODE_CAPACITY - direct < length) {
          return invalid();
        }

        direct += length;
      } else {
        if (kind != 1) {
          return invalid();
        }

        if (start != loops) {
          return invalid();
        }

        if (CODE_CAPACITY - loops < length) {
          return invalid();
        }

        loops += length;
      }

      total += instructions;
      set(byStatement, statement, row + 1);
      row += 1;
    }

    return new CallableInstructionPlan(count, total, direct, loops, true);
  }

  // The loop frontend groups rows by block and assigns a zero-based lexical
  // ordinal to every statement in a callable. Index nested rows too. They
  // occupy ordinals, though their enclosing loop owns their code window.
  private boolean indexOwner(
    long owner,
    long root,
    long blockEnd,
    long first,
    long count,
    borrow mut words statements,
    borrow mut words windows,
    borrow mut words byStatement,
    borrow mut words byOrdinal
  ) {
    long total = 0;
    long row = first;
    while (row < first + count) limit STATEMENTS {
      if (statements[row] != owner) {
        return false;
      }

      long block = statements[STATEMENTS + row];
      if (block < root) {
        return false;
      }

      if (blockEnd - 1 < block) {
        return false;
      }

      long ordinal = statements[2 * STATEMENTS + row];
      if (ordinal < 0) {
        return false;
      }

      if (count - 1 < ordinal) {
        return false;
      }

      if (byOrdinal[first + ordinal] != 0) {
        return false;
      }

      long window = byStatement[row] - 1;
      if (block == root) {
        if (window < 0) {
          return false;
        }

        long width = windows[2 * STATEMENTS + window];
        if (!callableInstructionRun(total, width)) {
          return false;
        }

        total += width;
      } else {
        if (window != -1) {
          return false;
        }
      }

      set(byOrdinal, first + ordinal, row + 1);
      row += 1;
    }

    return true;
  }

  private boolean indexStatements(
    long count,
    borrow mut words plans,
    long statementCount,
    borrow mut words statements,
    borrow mut words windows,
    borrow mut words byStatement,
    borrow mut words byOrdinal
  ) {
    long root = 0;
    long first = 0;
    long owner = 0;
    while (owner < count) limit CALLABLES {
      if (plans[owner] != root) {
        return false;
      }

      long blocks = plans[CALLABLES + owner];
      if (blocks < 1) {
        return false;
      }

      if (BLOCKS - root < blocks) {
        return false;
      }

      if (plans[2 * CALLABLES + owner] != first) {
        return false;
      }

      long size = plans[3 * CALLABLES + owner];
      if (size < 0) {
        return false;
      }

      if (statementCount - first < size) {
        return false;
      }

      if (
        !indexOwner(
          owner,
          root,
          root + blocks,
          first,
          size,
          statements,
          windows,
          byStatement,
          byOrdinal
        )
      ) {
        return false;
      }

      root += blocks;
      first += size;
      owner += 1;
    }

    return first == statementCount;
  }

  // All ordinals are covered and every root has one window. The two
  // indexes now suffice to emit in source order without a second scan.
  private void publish(
    long count,
    borrow mut words plans,
    borrow mut words windows,
    borrow mut words byStatement,
    borrow mut words byOrdinal,
    borrow mut words output
  ) {
    long product = 0;
    long owner = 0;
    while (owner < count) limit CALLABLES {
      long first = product;
      long instruction = 0;
      long position = plans[2 * CALLABLES + owner];
      long end = position + plans[3 * CALLABLES + owner];
      while (position < end) limit STATEMENTS {
        long row = byOrdinal[position] - 1;
        long window = byStatement[row] - 1;
        if (-1 < window) {
          long width = windows[2 * STATEMENTS + window];
          set(output, product, owner);
          set(output, STATEMENTS + product, row);
          set(output, 2 * STATEMENTS + product, windows[STATEMENTS + window]);
          set(output, 3 * STATEMENTS + product, window);
          set(output, 4 * STATEMENTS + product, instruction);
          set(output, 5 * STATEMENTS + product, width);
          set(output, 6 * STATEMENTS + product, windows[3 * STATEMENTS + window]);
          set(output, 7 * STATEMENTS + product, windows[4 * STATEMENTS + window]);
          instruction += width;
          product += 1;
        }

        position += 1;
      }

      set(output, HEADERS + owner, first);
      set(output, HEADERS + CALLABLES + owner, product - first);
      set(output, HEADERS + 2 * CALLABLES + owner, instruction);
      set(output, HEADERS + 3 * CALLABLES + owner, product);
      owner += 1;
    }
  }

  /// Publishes root-statement instruction windows in exact source order.
  public CallableInstructionPlan materializeCallableInstructionPlans(
    long callableCount,
    borrow mut words callablePlanRows,
    long statementCount,
    borrow mut words statementRows,
    long windowCount,
    borrow mut words windowRows,
    borrow mut words compositionRows
  ) {
    assert(-1 < callableCount);
    assert(callableCount < CALLABLES + 1);
    assert(bufferLength(callablePlanRows) == 4 * CALLABLES);
    assert(-1 < statementCount);
    assert(statementCount < STATEMENTS + 1);
    assert(bufferLength(statementRows) == 7 * STATEMENTS);
    assert(-1 < windowCount);
    assert(windowCount < STATEMENTS + 1);
    assert(bufferLength(windowRows) == 5 * STATEMENTS);
    assert(bufferLength(compositionRows) == HEADERS + 4 * CALLABLES);

    region staging = new region(STAGING_BYTES, 2);
    words byStatement = allocate(staging, STATEMENTS);
    words byOrdinal = allocate(staging, STATEMENTS);
    CallableInstructionPlan result = indexWindows(
      statementCount,
      windowCount,
      windowRows,
      byStatement
    );
    if (result.valid) {
      if (
        indexStatements(
          callableCount,
          callablePlanRows,
          statementCount,
          statementRows,
          windowRows,
          byStatement,
          byOrdinal
        )
      ) {
        publish(
          callableCount,
          callablePlanRows,
          windowRows,
          byStatement,
          byOrdinal,
          compositionRows
        );
      } else {
        result = invalid();
      }
    }

    drop(byOrdinal);
    drop(byStatement);
    drop(staging);
    return result;
  }
}
