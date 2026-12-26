//! Plans root source-call instruction and code windows.

module wheeler.compiler.closure.source_call_instruction_products;

import wheeler.compiler.closure.callable_instruction_prefixes;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_layout_products;

classical class SourceCallInstructionProducts {
  private const long CALL_COUNT_LIMIT = SOURCE_CALL_COUNT_LIMIT;
  private const long DIRECT_COUNT_LIMIT = 4096;
  private const long LOOP_COUNT_LIMIT = 256;
  private const long MAX_CODE_BYTES = 262144;
  private const long MAX_INSTRUCTIONS = 32768;
  private const long STATEMENT_COUNT_LIMIT = 4096;

  /// Reports complete callable-local root-call coordinates.
  public record SourceCallInstructionPlan(
    long callCount,
    long instructionCount,
    long length,
    boolean valid
  ) {}

  // Selection reads every call's statement, including rows that appear
  // later in source order. Check all indices before the first selection.
  private boolean validCalls(
    long count,
    borrow mut words calls,
    borrow mut words statements,
    borrow mut words arities,
    long statementCount
  ) {
    long call = 0;
    while (call < count) limit CALL_COUNT_LIMIT {
      if (statements[call] < 0) {
        return false;
      }

      if (statementCount - 1 < statements[call]) {
        return false;
      }

      if (validSourceCallShape(calls[256 + call], arities[call]) == false) {
        return false;
      }

      call += 1;
    }

    return true;
  }

  private long nextCall(
    long priorStart,
    long callCount,
    borrow mut words callStatements,
    borrow mut words statementRows
  ) {
    long selected = callCount;
    long selectedStart = 32768;
    long call = 0;
    while (call < callCount) limit CALL_COUNT_LIMIT {
      long statement = callStatements[call];
      long start = statementRows[LOOP_STATEMENT_START_ROW + statement];
      if (priorStart < start) {
        if (start < selectedStart) {
          selected = call;
          selectedStart = start;
        }
      }

      call += 1;
    }

    return selected;
  }

  // Count only earlier root instructions. A complete outer loop already
  // includes its child operations. Check each addition against the space
  // left in this callable before accepting another product.
  private long prefix(
    long owner,
    long root,
    long start,
    long statementCount,
    borrow mut words statements,
    long directCount,
    borrow mut words directs,
    long loopCount,
    borrow mut words loops,
    borrow mut words loopWindows
  ) {
    long instructions = 0;
    long direct = 0;
    while (direct < directCount) limit DIRECT_COUNT_LIMIT {
      long statement = directs[direct];
      if (statement < 0) {
        return -1;
      }

      if (statementCount - 1 < statement) {
        return -1;
      }

      if (statements[statement] == owner) {
        if (statements[4096 + statement] == root) {
          if (statements[LOOP_STATEMENT_START_ROW + statement] < start) {
            long width = directs[8192 + direct];
            if (width < 1) {
              return -1;
            }

            if (MAX_INSTRUCTIONS - instructions < width) {
              return -1;
            }

            instructions += width;
          }
        }
      }

      direct += 1;
    }

    long loop = 0;
    while (loop < loopCount) limit LOOP_COUNT_LIMIT {
      if (loops[loop] == owner) {
        if (loops[2048 + loop] == 1) {
          long header = statementForLoop(loop, loopCount, loops, statementCount, statements);
          if (header < 0) {
            return -1;
          }

          if (statements[LOOP_STATEMENT_START_ROW + header] < start) {
            long loopWidth = loopWindows[256 + loop];
            if (loopWidth < 1) {
              return -1;
            }

            if (MAX_INSTRUCTIONS - instructions < loopWidth) {
              return -1;
            }

            instructions += loopWidth;
          }
        }
      }

      loop += 1;
    }

    return instructions;
  }

  // A nonzero width marks an earlier call. The private windows start at
  // zero, so the current call and all later calls contribute nothing.
  private long priorCalls(
    long owner,
    long root,
    long count,
    borrow mut words callStatements,
    borrow mut words statements,
    borrow mut words windows
  ) {
    long instructions = 0;
    long call = 0;
    while (call < count) limit CALL_COUNT_LIMIT {
      long statement = callStatements[call];
      if (statements[statement] == owner) {
        if (statements[4096 + statement] == root) {
          instructions += windows[256 + call];
        }
      }

      call += 1;
    }

    return instructions;
  }

  private SourceCallInstructionPlan stage(
    long count,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words arities,
    long statementCount,
    borrow mut words statements,
    long directCount,
    borrow mut words directs,
    long loopCount,
    borrow mut words loops,
    borrow mut words loopWindows,
    borrow mut words starts,
    borrow mut words windows
  ) {
    long cursor = 0;
    long instructions = 0;
    long prior = -1;
    long processed = 0;
    while (processed < count) limit CALL_COUNT_LIMIT {
      long call = nextCall(prior, count, callStatements, statements);
      if (call == count) {
        return new SourceCallInstructionPlan(0, 0, 0, false);
      }

      long kind = calls[256 + call];
      long arity = arities[call];
      long width = sourceCallInstructionCount(kind, arity);
      long length = sourceCallLength(kind, arity);
      if (MAX_CODE_BYTES - cursor < length) {
        return new SourceCallInstructionPlan(0, 0, 0, false);
      }

      long statement = callStatements[call];
      long owner = statements[statement];
      long root = loopBodyRootBlockForOwner(owner, statementCount, statements);
      prior = statements[LOOP_STATEMENT_START_ROW + statement];
      long start = -1;
      if (statements[4096 + statement] == root) {
        start = prefix(
          owner,
          root,
          prior,
          statementCount,
          statements,
          directCount,
          directs,
          loopCount,
          loops,
          loopWindows
        );
        if (start < 0) {
          return new SourceCallInstructionPlan(0, 0, 0, false);
        }

        start += priorCalls(owner, root, count, callStatements, statements, windows);
        if (MAX_INSTRUCTIONS - start < width) {
          return new SourceCallInstructionPlan(0, 0, 0, false);
        }
      }

      set(starts, call, start);
      set(windows, call, cursor);
      set(windows, 256 + call, width);
      set(windows, 512 + call, length);
      instructions += width;
      cursor += length;
      processed += 1;
    }

    return new SourceCallInstructionPlan(count, instructions, cursor, true);
  }

  /// Publish exact instruction starts and source-ordered code windows atomically.
  public SourceCallInstructionPlan materializeSourceCallInstructionProducts(
    long callCount,
    borrow mut words callRows,
    borrow mut words callStatements,
    borrow mut words callArgumentCounts,
    long statementCount,
    borrow mut words statementRows,
    long directCount,
    borrow mut words directRows,
    long loopCount,
    borrow mut words loopRows,
    borrow mut words loopWindowRows,
    borrow mut words callInstructionStarts,
    borrow mut words callWindowRows
  ) {
    assert(-1 < callCount);
    assert(callCount < CALL_COUNT_LIMIT + 1);
    assert(bufferLength(callRows) == 1024);
    assert(bufferLength(callStatements) == CALL_COUNT_LIMIT);
    assert(bufferLength(callArgumentCounts) == CALL_COUNT_LIMIT);
    assert(-1 < statementCount);
    assert(statementCount < STATEMENT_COUNT_LIMIT + 1);
    assert(bufferLength(statementRows) == 28672);
    assert(-1 < directCount);
    assert(directCount < DIRECT_COUNT_LIMIT + 1);
    assert(bufferLength(directRows) == 28672);
    assert(-1 < loopCount);
    assert(loopCount < LOOP_COUNT_LIMIT + 1);
    assert(bufferLength(loopRows) == 2304);
    assert(bufferLength(loopWindowRows) == 768);
    assert(bufferLength(callInstructionStarts) == CALL_COUNT_LIMIT);
    assert(bufferLength(callWindowRows) == 768);
    if (
      validCalls(callCount, callRows, callStatements, callArgumentCounts, statementCount) == false
    ) {
      return new SourceCallInstructionPlan(0, 0, 0, false);
    }

    region staging = new region(/* bytes= */ 8192, /* allocations= */ 2);
    words starts = allocate(staging, CALL_COUNT_LIMIT);
    words windows = allocate(staging, /* length= */ 768);
    SourceCallInstructionPlan plan = stage(
      callCount,
      callRows,
      callStatements,
      callArgumentCounts,
      statementCount,
      statementRows,
      directCount,
      directRows,
      loopCount,
      loopRows,
      loopWindowRows,
      starts,
      windows
    );

    // Loop planning owns nested starts. Preserve those cells and all tails.
    if (plan.valid) {
      long row = 0;
      while (row < callCount) limit CALL_COUNT_LIMIT {
        if (-1 < starts[row]) {
          set(callInstructionStarts, row, starts[row]);
        }

        set(callWindowRows, row, windows[row]);
        set(callWindowRows, 256 + row, windows[256 + row]);
        set(callWindowRows, 512 + row, windows[512 + row]);
        row += 1;
      }
    }

    drop(windows);
    drop(starts);
    drop(staging);
    return plan;
  }
}
