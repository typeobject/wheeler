//! Publishes callable value coordinates from source statement products.

module wheeler.compiler.closure.source_value_products;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_global_assertion_profile;
import wheeler.compiler.closure.statement_frames;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceValueProducts {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_LOCAL_CALLABLES = 64;
  private const long MAX_FRAME_LOCALS = 256;
  private const long MAX_STATEMENTS = 4096;
  private const long MAX_CALLS = 256;
  private const long SOURCE_STATEMENT_ROWS = 6 * MAX_STATEMENTS;
  private const long STATEMENT_LOCAL_ROWS = 2 * MAX_STATEMENTS;
  private const long STAGING_WORDS = MAX_COMPILER_TOKENS * 3 + LOOP_VALUE_ROWS + MAX_LOCAL_CALLABLES
    + STATEMENT_LOCAL_ROWS;
  private const long STAGING_BYTES = STAGING_WORDS * 8;

  /// The instruction pass still has to bind every operand. Frame planning
  /// publishes the names and widths it needs to do that work.
  public record SourceValueProductPlan(
    long valueCount,
    long failureFunction,
    long failureStatement,
    long failureCode,
    boolean valid
  ) {}

  private record SourceWindow(
    long archiveStart,
    long firstCallable,
    long callableCount,
    long statementCount,
    long startRow,
    long lengthRow,
    long callCount,
    long globalCount,
    long globalStart
  ) {}

  private SourceValueProductPlan failure(long owner, long statement, long code) {
    return new SourceValueProductPlan(0, owner, statement, code, false);
  }

  private void requireWindow(
    SourceWindow window,
    borrow utf8 source,
    borrow mut words globals,
    borrow mut words effects,
    borrow mut words bodies,
    borrow mut words statements,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words values,
    borrow mut words counts,
    borrow mut words locals
  ) {
    assert(-1 < window.archiveStart);
    assert(-1 < window.firstCallable);
    assert(-1 < window.callableCount);
    assert(window.callableCount < MAX_LOCAL_CALLABLES + 1);
    assert(window.firstCallable < MAX_CALLABLES - window.callableCount + 1);
    assert(window.callableCount < bufferLength(effects) + 1);
    assert(bufferLength(bodies) == MAX_CALLABLES);

    assert(-1 < window.statementCount);
    assert(window.statementCount < MAX_STATEMENTS + 1);
    long rows = bufferLength(statements);
    if (rows != SOURCE_STATEMENT_ROWS) {
      assert(rows == LOOP_STATEMENT_ROWS);
    }

    assert(-1 < window.startRow);
    assert(-1 < window.lengthRow);
    assert(window.startRow < rows - window.statementCount + 1);
    assert(window.lengthRow < rows - window.statementCount + 1);
    assert(-1 < window.callCount);
    assert(window.callCount < MAX_CALLS + 1);
    assert(bufferLength(calls) == MAX_CALLS * 4);
    assert(bufferLength(callStatements) == MAX_CALLS);
    assert(bufferLength(values) == LOOP_VALUE_ROWS);
    assert(bufferLength(counts) == MAX_LOCAL_CALLABLES);
    assert(bufferLength(locals) == STATEMENT_LOCAL_ROWS);
    requireSourceGlobalDeclarationRanges(
      source,
      window.globalCount,
      window.globalStart,
      globals
    );
  }

  // The block pass groups siblings together. Index its rows by source
  // ordinal so a nested declaration precedes the next outer statement.
  // Plain statement tables number from one. Loop tables number from zero.
  private boolean schedule(
    SourceWindow window,
    borrow mut words statements,
    borrow mut words callStatements,
    borrow mut words ends,
    borrow mut words work
  ) {
    long owner = 0;
    long row = 0;
    while (row < window.statementCount) limit MAX_STATEMENTS {
      owner = statements[row];
      if (owner < 0) {
        return false;
      }

      if (window.callableCount - 1 < owner) {
        return false;
      }

      set(ends, owner, ends[owner] + 1);
      row += 1;
    }

    owner = 1;
    while (owner < window.callableCount) limit MAX_LOCAL_CALLABLES {
      set(ends, owner, ends[owner - 1] + ends[owner]);
      owner += 1;
    }

    long first = 0;
    if (bufferLength(statements) == SOURCE_STATEMENT_ROWS) {
      first = 1;
    }

    row = 0;
    while (row < window.statementCount) limit MAX_STATEMENTS {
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

    // Both indexes use one-based references so zero can mean absent.
    // Each call must have its own statement before the base replaces it.
    long call = 0;
    while (call < window.callCount) limit MAX_CALLS {
      long statement = callStatements[call];
      if (statement < 0) {
        return false;
      }

      if (window.statementCount - 1 < statement) {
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

  private void bind(
    borrow mut words values,
    long row,
    long owner,
    long name,
    long size,
    long local,
    long ordinal,
    long start,
    long length
  ) {
    set(values, row, owner);
    set(values, LOOP_VALUE_COUNT_LIMIT + row, name);
    set(values, 2 * LOOP_VALUE_COUNT_LIMIT + row, size);
    set(values, 3 * LOOP_VALUE_COUNT_LIMIT + row, local);
    set(values, 4 * LOOP_VALUE_COUNT_LIMIT + row, ordinal);
    set(values, 5 * LOOP_VALUE_COUNT_LIMIT + row, start);
    set(values, 6 * LOOP_VALUE_COUNT_LIMIT + row, length);
  }

  // The callable front already checked the header. Walk back from the
  // opening brace to find its matching parameter list in scanner storage.
  private long parameterOpen(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long body
  ) {
    if (body < 2) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, body, PUNCTUATION_OPEN_BRACE) == false) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, body - 1, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return -1;
    }

    long depth = 1;
    long token = body - 2;
    while (-1 < token) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_CLOSE_PAREN)) {
        depth += 1;
      }

      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_OPEN_PAREN)) {
        depth -= 1;
        if (depth == 0) {
          return token;
        }
      }

      token -= 1;
    }

    return -1;
  }

  private long parameters(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long owner,
    long bodyStart,
    long valueCount,
    borrow mut words values
  ) {
    long body = tokenAtStart(bodyStart, count, starts);
    long open = parameterOpen(source, kinds, starts, body);
    if (open < 0) {
      return -1;
    }

    long close = body - 1;
    long total = parameterCount(source, kinds, starts, open, close);
    if (total < 0) {
      return -1;
    }

    if (LOOP_VALUE_COUNT_LIMIT - valueCount < total) {
      return -1;
    }

    long local = 0;
    long cursor = open + 1;
    while (cursor < close) limit MAX_CALLABLE_PARAMETERS {
      long first = cursor;
      while (cursor < close) limit MAX_COMPILER_TOKENS {
        if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COMMA)) {
          break;
        }

        cursor += 1;
      }

      long token = cursor - 1;
      if (token < first + 1) {
        return -1;
      }

      if (kinds[token] != 1) {
        return -1;
      }

      if (total - 1 < local) {
        return -1;
      }

      long start = starts[token];
      long length = lengths[token];
      bind(values, valueCount + local, owner, start, length, local, 0, start, length);
      local += 1;
      cursor += 1;
    }

    if (local != total) {
      return -1;
    }

    return total;
  }

  private long measure(
    SourceWindow window,
    borrow utf8 source,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words statements,
    borrow mut words calls,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long row,
    long rootBlock,
    long effect,
    long base,
    long valueCount,
    borrow mut words values,
    borrow mut words work
  ) {
    long token = tokenAtStart(statements[window.startRow + row], count, starts);
    if (token < 0) {
      return -1;
    }

    if (count - 2 < token) {
      return -1;
    }

    long word = sourceTokenCode(source, starts, lengths, token);
    boolean root = statements[MAX_STATEMENTS + row] == rootBlock;
    boolean guarded = false;
    if (root) {
      if (word == TOKEN_IF) {
        if (bufferLength(statements) == LOOP_STATEMENT_ROWS) {
          guarded = statements[LOOP_STATEMENT_CHILD_COUNT_ROW + row] == 1;
        }
      }
    }

    FrameInput input = new FrameInput(
      token,
      statements[window.lengthRow + row],
      count,
      word,
      statements[row],
      statements[LOOP_STATEMENT_ORDINAL_ROW + row],
      work[MAX_STATEMENTS + row] - 1,
      effect,
      root,
      guarded
    );
    StatementFrame frame = statementFrame(
      input,
      source,
      kinds,
      starts,
      lengths,
      globalNames,
      window.globalCount,
      window.globalStart,
      globals,
      calls,
      valueCount,
      values
    );
    if (frame.width < 0) {
      return -1;
    }

    if (MAX_FRAME_LOCALS - base < frame.width) {
      return -1;
    }

    if (-1 < frame.destination) {
      if (frame.width - 1 < frame.destination) {
        return -1;
      }

      if (kinds[token + 1] != 1) {
        return -1;
      }

      if (valueCount == LOOP_VALUE_COUNT_LIMIT) {
        return -1;
      }

      bind(
        values,
        valueCount,
        input.owner,
        starts[token + 1],
        lengths[token + 1],
        base + frame.destination,
        input.ordinal,
        starts[token],
        input.length
      );
      valueCount += 1;
    }

    // The caller consumes this width before replacing it with the base.
    set(work, MAX_STATEMENTS + row, frame.width);
    return valueCount;
  }

  // An ordinal can order a nested statement before the next sibling.
  // Check the result against the original bytes before allowing one
  // declaration to enter another statement's scope.
  private boolean ordered(
    SourceWindow window,
    long extent,
    long prior,
    long position,
    long end,
    borrow mut words statements,
    borrow mut words work
  ) {
    while (position < end) limit MAX_STATEMENTS {
      long row = work[position] - 1;
      long offset = statements[window.startRow + row];
      long size = statements[window.lengthRow + row];
      if (offset < prior + 1) {
        return false;
      }

      if (size < 1) {
        return false;
      }

      if (extent - size < offset) {
        return false;
      }

      prior = offset;
      position += 1;
    }

    return true;
  }

  private SourceValueProductPlan planFrames(
    SourceWindow window,
    borrow utf8 source,
    borrow byteview globalNames,
    borrow mut words globals,
    borrow mut words effects,
    borrow mut words bodies,
    borrow mut words statements,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words values,
    borrow mut words counts,
    borrow mut words work
  ) {
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    if (count < 0) {
      return failure(-1, -1, 1);
    }

    if (schedule(window, statements, callStatements, counts, work) == false) {
      return failure(-1, -1, 2);
    }

    long owner = 0;
    long position = 0;
    long valueCount = 0;
    while (owner < window.callableCount) limit MAX_LOCAL_CALLABLES {
      long start = bodies[window.firstCallable + owner];
      if (start < window.archiveStart) {
        return failure(owner, -1, 1);
      }

      long base = parameters(
        source,
        kinds,
        starts,
        lengths,
        count,
        owner,
        start - window.archiveStart,
        valueCount,
        values
      );
      if (base < 0) {
        return failure(owner, -1, 1);
      }

      valueCount += base;
      long root = loopBodyRootBlockForOwner(owner, window.statementCount, statements);
      long end = counts[owner];
      if (
        ordered(
          window,
          bufferLength(source),
          start - window.archiveStart,
          position,
          end,
          statements,
          work
        ) == false
      ) {
        return failure(owner, -1, 2);
      }

      while (position < end) limit MAX_STATEMENTS {
        long row = work[position] - 1;
        valueCount = measure(
          window,
          source,
          globalNames,
          globals,
          statements,
          calls,
          kinds,
          starts,
          lengths,
          count,
          row,
          root,
          effects[owner],
          base,
          valueCount,
          values,
          work
        );
        if (valueCount < 0) {
          return failure(owner, row, 2);
        }

        // The schedule still gives the next row. Store this row's base
        // in place of its width so the next base also marks its end.
        long width = work[MAX_STATEMENTS + row];
        set(work, MAX_STATEMENTS + row, base);
        base += width;
        position += 1;
      }

      set(counts, owner, base);
      owner += 1;
    }

    return new SourceValueProductPlan(valueCount, -1, -1, 0, true);
  }

  private void publish(
    SourceWindow window,
    long valueCount,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words counts,
    borrow mut words work,
    borrow mut words valueRows,
    borrow mut words functionLocalCounts,
    borrow mut words statementLocalRows
  ) {
    long column = 0;
    while (column < 7) limit 7 {
      long value = 0;
      while (value < valueCount) limit LOOP_VALUE_COUNT_LIMIT {
        long cell = column * LOOP_VALUE_COUNT_LIMIT + value;
        set(valueRows, cell, values[cell]);
        value += 1;
      }

      column += 1;
    }

    long owner = 0;
    while (owner < window.callableCount) limit MAX_LOCAL_CALLABLES {
      set(functionLocalCounts, owner, counts[owner]);
      owner += 1;
    }

    long position = window.statementCount;
    long end = 0;
    while (0 < position) limit MAX_STATEMENTS {
      position -= 1;
      long row = work[position] - 1;
      if (owner != statements[row]) {
        owner = statements[row];
        end = counts[owner];
      }

      long base = work[MAX_STATEMENTS + row];
      set(statementLocalRows, row, base);
      set(statementLocalRows, MAX_STATEMENTS + row, end - base);
      end = base;
    }
  }

  /// Publishes named locals from statement and exact source-call products.
  public SourceValueProductPlan materializeSourceValueProductsWithCalls(
    borrow utf8 source,
    borrow byteview globalNames,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words effects,
    borrow mut words bodyStarts,
    long statementCount,
    borrow mut words statementRows,
    long statementStartRow,
    long statementLengthRow,
    long callCount,
    borrow mut words callRows,
    borrow mut words callStatements,
    borrow mut words valueRows,
    borrow mut words functionLocalCounts,
    borrow mut words statementLocalRows
  ) {
    SourceWindow window = new SourceWindow(
      archiveSourceStart,
      firstCallable,
      callableCount,
      statementCount,
      statementStartRow,
      statementLengthRow,
      callCount,
      globalCount,
      globalProductStart
    );
    requireWindow(
      window,
      source,
      globals,
      effects,
      bodyStarts,
      statementRows,
      callRows,
      callStatements,
      valueRows,
      functionLocalCounts,
      statementLocalRows
    );

    region staging = new region(STAGING_BYTES, /* allocations= */ 6);
    words kinds = allocate(staging, MAX_COMPILER_TOKENS);
    words starts = allocate(staging, MAX_COMPILER_TOKENS);
    words lengths = allocate(staging, MAX_COMPILER_TOKENS);
    words values = allocate(staging, LOOP_VALUE_ROWS);
    words counts = allocate(staging, MAX_LOCAL_CALLABLES);
    words work = allocate(staging, STATEMENT_LOCAL_ROWS);

    SourceValueProductPlan result = planFrames(
      window,
      source,
      globalNames,
      globals,
      effects,
      bodyStarts,
      statementRows,
      callRows,
      callStatements,
      kinds,
      starts,
      lengths,
      values,
      counts,
      work
    );
    if (result.valid) {
      publish(
        window,
        result.valueCount,
        statementRows,
        values,
        counts,
        work,
        valueRows,
        functionLocalCounts,
        statementLocalRows
      );
    }

    drop(work);
    drop(counts);
    drop(values);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(staging);
    return result;
  }

  /// Publishes named locals for ordinary bodies that contain no calls.
  public SourceValueProductPlan materializeSourceValueProducts(
    borrow utf8 source,
    borrow byteview globalNames,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words bodyStarts,
    long statementCount,
    borrow mut words statementRows,
    long statementStartRow,
    long statementLengthRow,
    borrow mut words valueRows,
    borrow mut words functionLocalCounts,
    borrow mut words statementLocalRows
  ) {
    region noCalls = new region(/* bytes= */ 10752, /* allocations= */ 3);
    words effects = allocate(noCalls, MAX_LOCAL_CALLABLES);
    words callRows = allocate(noCalls, MAX_CALLS * 4);
    words callStatements = allocate(noCalls, MAX_CALLS);
    SourceValueProductPlan plan = materializeSourceValueProductsWithCalls(
      source,
      globalNames,
      globalCount,
      globalProductStart,
      globals,
      archiveSourceStart,
      firstCallable,
      callableCount,
      effects,
      bodyStarts,
      statementCount,
      statementRows,
      statementStartRow,
      statementLengthRow,
      /* callCount= */ 0,
      callRows,
      callStatements,
      valueRows,
      functionLocalCounts,
      statementLocalRows
    );

    drop(callStatements);
    drop(callRows);
    drop(effects);
    drop(noCalls);
    return plan;
  }
}
