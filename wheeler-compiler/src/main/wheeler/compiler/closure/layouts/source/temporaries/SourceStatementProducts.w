//! Checks callable body windows before publishing blocks or flat statements.

module wheeler.compiler.closure.source_statement_products;

import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceStatementProducts {
  /// Counts nested blocks below the callable body at depth zero.
  public const long MAX_BLOCK_DEPTH = 4;
  private const long MAX_BLOCKS = 1024;
  private const long MAX_CALLABLES = 4096;
  private const long MAX_LOCAL_CALLABLES = 64;
  private const long MAX_STATEMENTS = 4096;
  private const long MAX_STATEMENTS_PER_BODY = 64;
  private const long COLUMNS = 6;
  private const long STAGING_BYTES = (MAX_COMPILER_TOKENS * 3 + COLUMNS * MAX_STATEMENTS) * 8;

  /// Reports balanced callable-local source block products.
  public record SourceBlockProductPlan(long blockCount, boolean valid) {}

  /// Reports the complete source statement extent.
  public record SourceStatementProductPlan(long statementCount, boolean valid) {}

  private record Body(long owner, long open, long close) {}

  // The archive can start at a nonzero offset. Check the subtraction
  // before converting the body to a local, half-open byte range.
  private long bodyStart(
    long sourceLength,
    long archiveStart,
    long first,
    long callable,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (starts[callable] < archiveStart) {
      return -1;
    }

    long start = starts[callable] - archiveStart;
    long length = lengths[callable];
    if (length < 2) {
      return -1;
    }

    if (sourceLength - length < start) {
      return -1;
    }

    // Every preceding window passed the same checks. The declaration
    // order need not be the physical order of those windows.
    long prior = first;
    while (prior < callable) limit MAX_LOCAL_CALLABLES {
      long other = starts[prior] - archiveStart;
      if (start < other + lengths[prior]) {
        if (other < start + length) {
          return -1;
        }
      }

      prior += 1;
    }

    return start;
  }

  private long blocksFor(
    Body body,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    borrow mut words rows,
    long first
  ) {
    long parent = -1;
    long depth = 0;
    long row = first;
    long token = body.open;
    while (token < body.close + 1) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_OPEN_BRACE)) {
        if (MAX_BLOCK_DEPTH < depth) {
          return -1;
        }

        if (row == MAX_BLOCKS) {
          return -1;
        }

        set(rows, row, body.owner);
        set(rows, MAX_BLOCKS + row, parent);
        set(rows, 2 * MAX_BLOCKS + row, depth);
        set(rows, 3 * MAX_BLOCKS + row, starts[token]);
        set(rows, 4 * MAX_BLOCKS + row, starts[pairs[token]] + 1 - starts[token]);
        set(rows, 5 * MAX_BLOCKS + row, row - first);

        parent = row;
        depth += 1;
        row += 1;
      }

      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_CLOSE_BRACE)) {
        // The opening token already fixed this block's extent. Its
        // parent link is the only stack we need to resume the walk.
        parent = rows[MAX_BLOCKS + parent];
        depth -= 1;
      }

      token += 1;
    }

    return row;
  }

  /// Finds the semicolon or body opener at the current level. The
  /// matching token ends the statement in either case. The caller passes
  /// a complete group table and the enclosing block's closing token.
  public long statementBoundary(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    long token,
    long close
  ) {
    while (token < close) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_SEMICOLON)) {
        return token;
      }

      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_OPEN_BRACE)) {
        return token;
      }

      token = pairs[token] + 1;
    }

    return -1;
  }

  private long statementsFor(
    Body body,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    borrow mut words rows,
    long first
  ) {
    long token = body.open + 1;
    long row = first;
    while (token < body.close) limit MAX_STATEMENTS_PER_BODY {
      if (row == MAX_STATEMENTS) {
        return -1;
      }

      long boundary = statementBoundary(source, kinds, starts, pairs, token, body.close);
      if (boundary < 0) {
        return -1;
      }

      long end = pairs[boundary];
      set(rows, row, body.owner);
      set(rows, 2 * MAX_STATEMENTS + row, row - first + 1);
      set(rows, 4 * MAX_STATEMENTS + row, starts[token]);
      set(rows, 5 * MAX_STATEMENTS + row, starts[end] + 1 - starts[token]);
      row += 1;
      token = end + 1;
      if (row - first == MAX_STATEMENTS_PER_BODY) {
        if (token < body.close) {
          return -1;
        }
      }
    }

    return row;
  }

  private long collect(
    borrow utf8 source,
    long archiveStart,
    long first,
    long count,
    borrow mut words bodies,
    borrow mut words sizes,
    borrow mut words kinds,
    borrow mut words starts,
    long tokens,
    borrow mut words pairs,
    borrow mut words rows,
    long stride
  ) {
    if (pairSourceGroups(source, kinds, starts, tokens, pairs) == false) {
      return -1;
    }

    long owner = 0;
    long total = 0;
    while (owner < count) limit MAX_LOCAL_CALLABLES {
      long callable = first + owner;
      long start = bodyStart(
        bufferLength(source),
        archiveStart,
        first,
        callable,
        bodies,
        sizes
      );
      if (start < 0) {
        return -1;
      }

      long open = tokenAtStart(start, tokens, starts);
      if (open < 0) {
        return -1;
      }

      if (
        punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_BRACE) == false
      ) {
        return -1;
      }

      long close = pairs[open];
      if (starts[close] + 1 != start + sizes[callable]) {
        return -1;
      }

      Body body = new Body(owner, open, close);
      if (stride == MAX_BLOCKS) {
        total = blocksFor(body, source, kinds, starts, pairs, rows, total);
      } else {
        total = statementsFor(body, source, kinds, starts, pairs, rows, total);
      }

      if (total < 0) {
        return -1;
      }

      owner += 1;
    }

    return total;
  }

  /// Copies only complete statement, condition, loop or block rows.
  /// Callers validate all related tables before publishing the first one.
  public void publishStatementRows(
    borrow mut words rows,
    borrow mut words output,
    long stride,
    long total
  ) {
    assert(0 < stride);
    assert(stride < MAX_STATEMENTS + 1);
    assert(-1 < total);
    assert(total < stride + 1);
    long size = bufferLength(rows);
    assert(size == bufferLength(output));
    assert(size % stride == 0);
    assert(size / stride < 10);

    long column = 0;
    while (column < size) limit 9 {
      long row = 0;
      while (row < total) limit MAX_STATEMENTS {
        set(output, column + row, rows[column + row]);
        row += 1;
      }

      column += stride;
    }
  }

  private long materialize(
    borrow utf8 source,
    long archiveStart,
    long first,
    long count,
    borrow mut words bodies,
    borrow mut words sizes,
    long stride,
    borrow mut words output
  ) {
    assert(-1 < archiveStart);
    assert(-1 < first);
    assert(-1 < count);
    assert(count < MAX_LOCAL_CALLABLES + 1);
    assert(first < MAX_CALLABLES - count + 1);
    assert(bufferLength(bodies) == MAX_CALLABLES);
    assert(bufferLength(sizes) == MAX_CALLABLES);
    assert(bufferLength(output) == COLUMNS * stride);

    region staging = new region(STAGING_BYTES, /* allocations= */ 4);
    words kinds = allocate(staging, MAX_COMPILER_TOKENS);
    words starts = allocate(staging, MAX_COMPILER_TOKENS);
    words pairs = allocate(staging, MAX_COMPILER_TOKENS);
    words rows = allocate(staging, COLUMNS * stride);

    // The pass needs only the start of each punctuation token. Reuse
    // scanner lengths for delimiter links once comments have gone.
    long tokens = scanSemanticTokens(source, kinds, starts, pairs);
    long total = collect(
      source,
      archiveStart,
      first,
      count,
      bodies,
      sizes,
      kinds,
      starts,
      tokens,
      pairs,
      rows,
      stride
    );
    if (-1 < total) {
      publishStatementRows(rows, output, stride, total);
    }

    drop(rows);
    drop(pairs);
    drop(starts);
    drop(kinds);
    drop(staging);
    return total;
  }

  /// Publishes local function, source ordinal and exact statement ranges.
  public SourceStatementProductPlan materializeSourceStatementProducts(
    borrow utf8 source,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words statementRows
  ) {
    long count = materialize(
      source,
      archiveSourceStart,
      firstCallable,
      callableCount,
      bodyStarts,
      bodyLengths,
      MAX_STATEMENTS,
      statementRows
    );
    if (count < 0) {
      return new SourceStatementProductPlan(0, false);
    }

    return new SourceStatementProductPlan(count, true);
  }

  /// Publishes balanced block owners, parents, depths, extents and local ordinals.
  public SourceBlockProductPlan materializeSourceBlockProducts(
    borrow utf8 source,
    long archiveSourceStart,
    long firstCallable,
    long callableCount,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words blockRows
  ) {
    long count = materialize(
      source,
      archiveSourceStart,
      firstCallable,
      callableCount,
      bodyStarts,
      bodyLengths,
      MAX_BLOCKS,
      blockRows
    );
    if (count < 0) {
      return new SourceBlockProductPlan(0, false);
    }

    return new SourceBlockProductPlan(count, true);
  }
}
