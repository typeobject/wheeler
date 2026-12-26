//! Indexes statements by block and numbers them in callable source order.

module wheeler.compiler.closure.source_loop_products;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_statement_products;
import wheeler.compiler.closure.structured_source_coordinates;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceLoopProducts {
  private const long BLOCKS = 1024;
  private const long CALLABLES = 64;
  private const long LOOPS = 256;
  /// Literal and named loop limits share the same upper bound.
  public const long MAX_LOOP_LIMIT = 16777216;
  private const long STATEMENTS = 4096;
  private const long PER_BLOCK = 64;
  private const long CONDITIONS = 6 * LOOPS;
  private const long LOOP_ROWS = 9 * LOOPS;
  private const long SCRATCH_WORDS = 5 * MAX_COMPILER_TOKENS + 3 * BLOCKS + CALLABLES
    + LOOP_STATEMENT_ROWS + CONDITIONS + LOOP_ROWS;
  private const long SCRATCH_BYTES = SCRATCH_WORDS * 8;

  /// Reports one complete structural statement and loop indexing pass.
  public record SourceLoopProductPlan(
    long statementCount,
    long conditionCount,
    long loopCount,
    boolean valid
  ) {}

  private SourceLoopProductPlan rejected() {
    return new SourceLoopProductPlan(0, 0, 0, false);
  }

  /// An operand ends before the caller's first unread token. A negative
  /// literal spans both tokens, including the gap between sign and digits.
  public long loopOperandEnd(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long open
  ) {
    if (token < 0) {
      return -1;
    }

    if (open - 1 < token) {
      return -1;
    }

    if (kinds[token] == 1) {
      return token;
    }

    if (kinds[token] != 2) {
      if (open - 2 < token) {
        return -1;
      }
    }

    long width = signedNumberWidth(source, kinds, starts, token);
    if (width < 1) {
      return -1;
    }

    if (open < token + width) {
      return -1;
    }

    if (signedNumberValid(source, starts, lengths, token) == false) {
      return -1;
    }

    return token + width - 1;
  }

  private record Header(
    long left,
    long leftEnd,
    long right,
    long rightEnd,
    long bound,
    long reversed
  ) {}

  private Header invalid() {
    return new Header(-1, -1, -1, -1, -1, 0);
  }

  private Header header(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long open
  ) {
    if (open < token + 8) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return invalid();
    }

    long left = token + 2;
    long leftEnd = loopOperandEnd(source, kinds, starts, lengths, left, open);
    if (leftEnd < 0) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, leftEnd + 1, PUNCTUATION_LESS_THAN) == false
    ) {
      return invalid();
    }

    long right = leftEnd + 2;
    long rightEnd = loopOperandEnd(source, kinds, starts, lengths, right, open);
    if (rightEnd < 0) {
      return invalid();
    }

    if (open < rightEnd + 4) {
      return invalid();
    }

    if (
      punctuationAt(source, kinds, starts, rightEnd + 1, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return invalid();
    }

    if (sourceTokenCode(source, starts, lengths, rightEnd + 2) != TOKEN_LIMIT) {
      return invalid();
    }

    long bound = rightEnd + 3;
    if (loopOperandEnd(source, kinds, starts, lengths, bound, open) != open - 1) {
      return invalid();
    }

    if (kinds[bound] != 1) {
      long limit = parsedSignedNumber(source, starts, lengths, bound);
      if (limit < 1) {
        return invalid();
      }

      if (MAX_LOOP_LIMIT < limit) {
        return invalid();
      }
    }

    long reversed = 0;
    if (kinds[left] != 1) {
      if (kinds[right] != 1) {
        return invalid();
      }

      if (parsedSignedNumber(source, starts, lengths, left) != 0) {
        return invalid();
      }

      reversed = 1;
    }

    return new Header(left, leftEnd, right, rightEnd, bound, reversed);
  }

  // The block pass records an opener and its exact byte extent. Check
  // both against this scan before following a caller's parent link.
  private long blockOpen(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    long count,
    long block,
    borrow mut words blocks
  ) {
    long start = blocks[3 * BLOCKS + block];
    long open = tokenAtStart(start, count, starts);
    if (open < 0) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_BRACE) == false) {
      return -1;
    }

    if (starts[pairs[open]] + 1 - start != blocks[4 * BLOCKS + block]) {
      return -1;
    }

    return open;
  }

  private boolean indexBlocks(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    long count,
    long blockCount,
    borrow mut words blocks,
    borrow mut words windows,
    borrow mut words ordinals,
    borrow mut words atToken
  ) {
    long block = 0;
    while (block < blockCount) limit BLOCKS {
      long owner = blocks[block];
      if (owner < 0) {
        return false;
      }

      if (CALLABLES - 1 < owner) {
        return false;
      }

      long ordinal = ordinals[owner];
      if (blocks[5 * BLOCKS + block] != ordinal) {
        return false;
      }

      long open = blockOpen(source, kinds, starts, pairs, count, block, blocks);
      if (open < 0) {
        return false;
      }

      if (atToken[open] != 0) {
        return false;
      }

      long parent = blocks[BLOCKS + block];
      long depth = blocks[2 * BLOCKS + block];
      if (ordinal == 0) {
        if (parent != -1) {
          return false;
        }

        if (depth != 0) {
          return false;
        }
      } else {
        if (parent < 0) {
          return false;
        }

        if (block - 1 < parent) {
          return false;
        }

        if (blocks[parent] != owner) {
          return false;
        }

        if (MAX_BLOCK_DEPTH < depth) {
          return false;
        }

        if (depth != blocks[2 * BLOCKS + parent] + 1) {
          return false;
        }
      }

      // A negative entry reserves an opener. Its parent must consume
      // it exactly once. A root has no parent to consume its entry.
      set(atToken, open, -1 - block);
      set(windows, block, open);
      set(ordinals, owner, ordinal + 1);
      block += 1;
    }

    return true;
  }

  private long stageBlock(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    long block,
    borrow mut words blocks,
    borrow mut words windows,
    borrow mut words atToken,
    borrow mut words statements,
    long first
  ) {
    long token = windows[block] + 1;
    long close = pairs[windows[block]];
    long row = first;
    while (token < close) limit MAX_COMPILER_TOKENS {
      if (row == STATEMENTS) {
        return -1;
      }

      if (row - first == PER_BLOCK) {
        return -1;
      }

      long boundary = statementBoundary(source, kinds, starts, pairs, token, close);
      if (boundary < 0) {
        return -1;
      }

      long end = pairs[boundary];
      long child = -1;
      if (boundary < end) {
        child = -1 - atToken[boundary];
        if (child < 0) {
          return -1;
        }

        if (blocks[BLOCKS + child] != block) {
          return -1;
        }

        set(atToken, boundary, 0);
        set(statements, LOOP_STATEMENT_CHILD_COUNT_ROW + row, 1);
      }

      if (atToken[token] != 0) {
        return -1;
      }

      set(statements, row, blocks[block]);
      set(statements, STATEMENTS + row, block);
      set(statements, LOOP_STATEMENT_START_ROW + row, starts[token]);
      set(statements, LOOP_STATEMENT_LENGTH_ROW + row, starts[end] + 1 - starts[token]);
      set(statements, 5 * STATEMENTS + row, child);
      set(atToken, token, row + 1);
      row += 1;
      token = end + 1;
    }

    set(windows, BLOCKS + block, first);
    set(windows, 2 * BLOCKS + block, row - first);
    return row;
  }

  // A block's direct children occupy consecutive rows. The token index
  // restores source order across blocks, including every nested body.
  private boolean numberStatements(
    long count,
    borrow mut words blocks,
    borrow mut words ordinals,
    borrow mut words atToken,
    borrow mut words statements,
    borrow mut words tokens
  ) {
    long owner = 0;
    while (owner < CALLABLES) limit CALLABLES {
      set(ordinals, owner, 0);
      owner += 1;
    }

    long token = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      long index = atToken[token];
      if (index < 0) {
        if (blocks[BLOCKS - 1 - index] != -1) {
          return false;
        }
      }

      if (0 < index) {
        long row = index - 1;
        set(tokens, row, token);
        owner = statements[row];
        set(statements, LOOP_STATEMENT_ORDINAL_ROW + row, ordinals[owner]);
        set(ordinals, owner, ordinals[owner] + 1);
      }

      token += 1;
    }

    return true;
  }

  private void stageLoop(
    Header parsed,
    long row,
    long child,
    long statement,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words blocks,
    borrow mut words windows,
    borrow mut words statements,
    borrow mut words conditions,
    borrow mut words loops
  ) {
    long left = starts[parsed.left];
    long right = starts[parsed.right];
    long leftEnd = starts[parsed.leftEnd] + lengths[parsed.leftEnd];
    long rightEnd = starts[parsed.rightEnd] + lengths[parsed.rightEnd];
    set(conditions, row, statements[statement]);
    set(conditions, LOOPS + row, left);
    set(conditions, 2 * LOOPS + row, leftEnd - left);
    set(conditions, 3 * LOOPS + row, right);
    set(conditions, 4 * LOOPS + row, rightEnd - right);
    set(conditions, 5 * LOOPS + row, parsed.reversed);

    long bound = starts[parsed.bound];
    long last = windows[child] - 1;
    set(loops, row, statements[statement]);
    set(loops, LOOPS + row, statements[STATEMENTS + statement]);
    set(loops, 2 * LOOPS + row, statements[LOOP_STATEMENT_ORDINAL_ROW + statement]);
    set(loops, 3 * LOOPS + row, row);
    set(loops, 4 * LOOPS + row, bound);
    set(loops, 5 * LOOPS + row, starts[last] + lengths[last] - bound);
    set(loops, 6 * LOOPS + row, windows[BLOCKS + child]);
    set(loops, 7 * LOOPS + row, windows[2 * BLOCKS + child]);
    set(loops, 8 * LOOPS + row, blocks[2 * BLOCKS + child]);
  }

  private long stageLoops(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words blocks,
    borrow mut words windows,
    long total,
    borrow mut words tokens,
    borrow mut words statements,
    borrow mut words conditions,
    borrow mut words loops
  ) {
    long row = 0;
    long statement = 0;
    while (statement < total) limit STATEMENTS {
      long token = tokens[statement];
      if (sourceTokenCode(source, starts, lengths, token) == TOKEN_WHILE) {
        long child = statements[5 * STATEMENTS + statement];
        if (child < 0) {
          return -1;
        }

        if (row == LOOPS) {
          return -1;
        }

        Header parsed = header(source, kinds, starts, lengths, token, windows[child]);
        if (parsed.left < 0) {
          return -1;
        }

        stageLoop(
          parsed,
          row,
          child,
          statement,
          starts,
          lengths,
          blocks,
          windows,
          statements,
          conditions,
          loops
        );
        row += 1;
      }

      statement += 1;
    }

    return row;
  }

  private SourceLoopProductPlan collect(
    borrow utf8 source,
    long blockCount,
    borrow mut words blocks,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words pairs,
    borrow mut words windows,
    borrow mut words ordinals,
    borrow mut words atToken,
    borrow mut words statements,
    borrow mut words conditions,
    borrow mut words loops
  ) {
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    if (pairSourceGroups(source, kinds, starts, count, pairs) == false) {
      return rejected();
    }

    if (
      indexBlocks(
        source,
        kinds,
        starts,
        pairs,
        count,
        blockCount,
        blocks,
        windows,
        ordinals,
        atToken
      ) == false
    ) {
      return rejected();
    }

    long block = 0;
    long total = 0;
    while (block < blockCount) limit BLOCKS {
      total = stageBlock(
        source,
        kinds,
        starts,
        pairs,
        block,
        blocks,
        windows,
        atToken,
        statements,
        total
      );
      if (total < 0) {
        return rejected();
      }

      block += 1;
    }

    // Every statement begins at a different token. Once all the blocks
    // close, the delimiter table has room for the inverse index.
    if (
      numberStatements(count, blocks, ordinals, atToken, statements, pairs) == false
    ) {
      return rejected();
    }

    long rows = stageLoops(
      source,
      kinds,
      starts,
      lengths,
      blocks,
      windows,
      total,
      pairs,
      statements,
      conditions,
      loops
    );
    if (rows < 0) {
      return rejected();
    }

    return new SourceLoopProductPlan(total, rows, rows, true);
  }

  /// Publishes statements, comparisons and loop rows together. Each loop
  /// owns one condition and one contiguous window of child statements.
  public SourceLoopProductPlan materializeSourceLoopProducts(
    borrow utf8 source,
    long blockCount,
    borrow mut words blockRows,
    borrow mut words statementRows,
    borrow mut words conditionRows,
    borrow mut words loopRows
  ) {
    assert(-1 < blockCount);
    assert(blockCount < BLOCKS + 1);
    assert(bufferLength(blockRows) == 6 * BLOCKS);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(bufferLength(conditionRows) == CONDITIONS);
    assert(bufferLength(loopRows) == LOOP_ROWS);

    region scratch = new region(SCRATCH_BYTES, /* allocations= */ 10);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words pairs = allocate(scratch, MAX_COMPILER_TOKENS);
    words windows = allocate(scratch, 3 * BLOCKS);
    words ordinals = allocate(scratch, CALLABLES);
    words atToken = allocate(scratch, MAX_COMPILER_TOKENS);
    words statements = allocate(scratch, LOOP_STATEMENT_ROWS);
    words conditions = allocate(scratch, CONDITIONS);
    words loops = allocate(scratch, LOOP_ROWS);

    SourceLoopProductPlan plan = collect(
      source,
      blockCount,
      blockRows,
      kinds,
      starts,
      lengths,
      pairs,
      windows,
      ordinals,
      atToken,
      statements,
      conditions,
      loops
    );
    if (plan.valid) {
      publishStatementRows(statements, statementRows, STATEMENTS, plan.statementCount);
      publishStatementRows(conditions, conditionRows, LOOPS, plan.conditionCount);
      publishStatementRows(loops, loopRows, LOOPS, plan.loopCount);
    }

    drop(loops);
    drop(conditions);
    drop(statements);
    drop(atToken);
    drop(ordinals);
    drop(windows);
    drop(pairs);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(scratch);
    return plan;
  }

  /// Reserve five locals per loop only after all loop rows resolve to
  /// distinct statements. Caller widths can already include call frames.
  public boolean materializeLoopFrameWidths(
    long loopCount,
    borrow mut words loopRows,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words statementPhysicalWidths
  ) {
    assert(-1 < loopCount);
    assert(loopCount < LOOPS + 1);
    assert(bufferLength(loopRows) == LOOP_ROWS);
    assert(-1 < statementCount);
    assert(statementCount < STATEMENTS + 1);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(bufferLength(statementPhysicalWidths) == STATEMENTS);

    region staging = new region(/* bytes= */ 32768, /* allocations= */ 1);
    words selected = allocate(staging, STATEMENTS);
    boolean valid = true;
    long loop = 0;
    while (loop < loopCount) limit LOOPS {
      long row = statementAtLoop(
        loopRows[loop],
        loopRows[2 * LOOPS + loop],
        statementCount,
        statementRows
      );
      if (row < 0) {
        valid = false;
        break;
      }

      if (selected[row] != 0) {
        valid = false;
        break;
      }

      set(selected, row, 1);
      loop += 1;
    }

    if (valid) {
      long statement = 0;
      while (statement < statementCount) limit STATEMENTS {
        if (selected[statement] == 1) {
          set(statementPhysicalWidths, statement, 5);
        }

        statement += 1;
      }
    }

    drop(selected);
    drop(staging);
    return valid;
  }
}
