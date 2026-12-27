//! Joins callable-local root blocks to exact source statement windows.

module wheeler.compiler.closure.callable_block_plans;

import wheeler.compiler.closure.source_statement_products;

classical class CallableBlockPlans {
  private const long BLOCKS = 1024;
  private const long CALLABLES = 64;
  private const long STATEMENTS = 4096;
  private const long PLAN_ROWS = 4 * CALLABLES;
  private const long STAGING_BYTES = PLAN_ROWS * 8;

  /// Reports one complete callable-to-root-block plan table.
  public record CallableBlockPlan(long callableCount, boolean valid) {}

  // Blocks arrive in opening-brace order. Follow already checked parent
  // links back to the nearest open ancestor at the requested depth.
  private long blocksFor(long owner, long first, long count, borrow mut words rows) {
    if (first == count) {
      return -1;
    }

    if (rows[first] != owner) {
      return -1;
    }

    if (rows[BLOCKS + first] != -1) {
      return -1;
    }

    if (rows[2 * BLOCKS + first] != 0) {
      return -1;
    }

    if (rows[5 * BLOCKS + first] != 0) {
      return -1;
    }

    long row = first + 1;
    while (row < count) limit BLOCKS {
      if (rows[row] != owner) {
        break;
      }

      if (rows[5 * BLOCKS + row] != row - first) {
        return -1;
      }

      long depth = rows[2 * BLOCKS + row];
      if (depth < 1) {
        return -1;
      }

      if (MAX_BLOCK_DEPTH < depth) {
        return -1;
      }

      long parent = row - 1;
      while (depth < rows[2 * BLOCKS + parent] + 1) limit MAX_BLOCK_DEPTH {
        parent = rows[BLOCKS + parent];
      }

      if (rows[2 * BLOCKS + parent] + 1 != depth) {
        return -1;
      }

      if (rows[BLOCKS + row] != parent) {
        return -1;
      }

      row += 1;
    }

    return row;
  }

  // Flat statements use one-based ordinals. Empty bodies consume no rows
  // and leave the cursor at the first statement of the next callable.
  private long statementsFor(long owner, long first, long count, borrow mut words rows) {
    long row = first;
    while (row < count) limit STATEMENTS {
      if (rows[row] != owner) {
        break;
      }

      if (rows[STATEMENTS + row] != 0) {
        return -1;
      }

      if (rows[2 * STATEMENTS + row] != row - first + 1) {
        return -1;
      }

      if (rows[3 * STATEMENTS + row] != 0) {
        return -1;
      }

      row += 1;
    }

    return row;
  }

  private boolean stage(
    long owners,
    long blockCount,
    borrow mut words blocks,
    long statementCount,
    borrow mut words statements,
    borrow mut words plans
  ) {
    long block = 0;
    long statement = 0;
    long owner = 0;
    while (owner < owners) limit CALLABLES {
      long nextBlock = blocksFor(owner, block, blockCount, blocks);
      if (nextBlock < 0) {
        return false;
      }

      long nextStatement = statementsFor(owner, statement, statementCount, statements);
      if (nextStatement < 0) {
        return false;
      }

      set(plans, owner, block);
      set(plans, CALLABLES + owner, nextBlock - block);
      set(plans, 2 * CALLABLES + owner, statement);
      set(plans, 3 * CALLABLES + owner, nextStatement - statement);
      block = nextBlock;
      statement = nextStatement;
      owner += 1;
    }

    if (block != blockCount) {
      return false;
    }

    return statement == statementCount;
  }

  /// Publishes exact root block and direct statement windows for each local callable.
  public CallableBlockPlan materializeCallableBlockPlans(
    long callableCount,
    long blockCount,
    borrow mut words blockRows,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words planRows
  ) {
    assert(-1 < callableCount);
    assert(callableCount < CALLABLES + 1);
    assert(-1 < blockCount);
    assert(blockCount < BLOCKS + 1);
    assert(bufferLength(blockRows) == 6 * BLOCKS);
    assert(-1 < statementCount);
    assert(statementCount < STATEMENTS + 1);
    assert(bufferLength(statementRows) == 6 * STATEMENTS);
    assert(bufferLength(planRows) == PLAN_ROWS);

    region staging = new region(STAGING_BYTES, 1);
    words staged = allocate(staging, PLAN_ROWS);
    if (
      !stage(callableCount, blockCount, blockRows, statementCount, statementRows, staged)
    ) {
      drop(staged);
      drop(staging);
      return new CallableBlockPlan(0, false);
    }

    CallableBlockPlan report = new CallableBlockPlan(callableCount, true);
    long column = 0;
    while (column < PLAN_ROWS) limit 4 {
      long row = 0;
      while (row < callableCount) limit CALLABLES {
        set(planRows, column + row, staged[column + row]);
        row += 1;
      }

      column += CALLABLES;
    }

    drop(staged);
    drop(staging);
    return report;
  }
}
