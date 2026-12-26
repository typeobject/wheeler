//! Plans canonical implicit void returns after all source-backed callable products.

module wheeler.compiler.closure.callable_return_products;

import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.encoding_widths;

classical class CallableReturnProducts {
  private const long CALLABLE_LIMIT = 64;
  private const long CALL_COUNT_LIMIT = 256;
  private const long DIRECT_INSTRUCTION_COUNT_ROW = 8192;
  private const long DIRECT_LENGTH_ROW = 16384;
  private const long DIRECT_LIMIT = 4096;
  private const long LOOP_COUNT_LIMIT = 256;
  private const long LOOP_DEPTH_ROW = 2048;
  private const long LOOP_INSTRUCTION_COUNT_ROW = 256;
  private const long LOOP_LENGTH_ROW = 512;
  private const long MAX_CODE_BYTES = 262144;
  private const long MAX_INSTRUCTIONS = 32768;
  private const long STATEMENT_COUNT_LIMIT = 4096;

  /// Reports atomic implicit-return coordinate publication.
  public record CallableReturnPlan(long returnCount, boolean valid) {}

  // Each owner accumulates its prefix in the two eventual output columns.
  // Reject a detached owner or excessive contribution before adding either
  // width. A later owner cannot repair a malformed product.
  private boolean addWindow(
    long owner,
    long count,
    long instructions,
    long length,
    borrow mut words staged
  ) {
    if (owner < 0) {
      return false;
    }

    if (count - 1 < owner) {
      return false;
    }

    if (instructions < 1) {
      return false;
    }

    if (length < 1) {
      return false;
    }

    long start = staged[64 + owner];
    long offset = staged[128 + owner];
    if (MAX_INSTRUCTIONS - 1 - start < instructions) {
      return false;
    }

    if (MAX_CODE_BYTES - offset < length) {
      return false;
    }

    set(staged, 64 + owner, start + instructions);
    set(staged, 128 + owner, offset + length);
    return true;
  }

  private boolean addDirects(
    long count,
    long statementCount,
    borrow mut words statements,
    long directCount,
    borrow mut words rows,
    borrow mut words staged
  ) {
    long row = 0;
    while (row < directCount) limit DIRECT_LIMIT {
      long statement = rows[row];
      if (statement < 0) {
        return false;
      }

      if (statementCount - 1 < statement) {
        return false;
      }

      long instructions = rows[DIRECT_INSTRUCTION_COUNT_ROW + row];
      long length = rows[DIRECT_LENGTH_ROW + row];
      if (
        addWindow(statements[statement], count, instructions, length, staged) == false
      ) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  // The outer loop window already counts its nested calls and loops.
  // Only calls in the owner's root block need their own contribution.
  private boolean addCalls(
    long count,
    long statementCount,
    borrow mut words statements,
    long callCount,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words arities,
    borrow mut words staged
  ) {
    long call = 0;
    while (call < callCount) limit CALL_COUNT_LIMIT {
      long statement = callStatements[call];
      if (statement < 0) {
        return false;
      }

      if (statementCount - 1 < statement) {
        return false;
      }

      long owner = statements[statement];
      if (owner < 0) {
        return false;
      }

      if (count - 1 < owner) {
        return false;
      }

      long kind = calls[256 + call];
      long arity = arities[call];
      if (validSourceCallShape(kind, arity) == false) {
        return false;
      }

      long root = loopBodyRootBlockForOwner(owner, statementCount, statements);
      if (statements[4096 + statement] == root) {
        long instructions = sourceCallInstructionCount(kind, arity);
        long length = sourceCallLength(kind, arity);
        if (addWindow(owner, count, instructions, length, staged) == false) {
          return false;
        }
      }

      call += 1;
    }

    return true;
  }

  private boolean addLoops(
    long count,
    long loopCount,
    borrow mut words loops,
    borrow mut words windows,
    borrow mut words staged
  ) {
    long loop = 0;
    while (loop < loopCount) limit LOOP_COUNT_LIMIT {
      if (loops[LOOP_DEPTH_ROW + loop] == 1) {
        long instructions = windows[LOOP_INSTRUCTION_COUNT_ROW + loop];
        long length = windows[LOOP_LENGTH_ROW + loop];
        if (addWindow(loops[loop], count, instructions, length, staged) == false) {
          return false;
        }
      }

      loop += 1;
    }

    return true;
  }

  // A void body needs room for one final header. A value body has its
  // own return instruction and publishes no implicit return coordinates.
  private long finish(
    long count,
    borrow mut words results,
    borrow mut words staged,
    borrow mut words returns
  ) {
    long required = 0;
    long owner = 0;
    while (owner < count) limit CALLABLE_LIMIT {
      if (results[owner] == 0) {
        if (MAX_CODE_BYTES - ENCODING_INSTRUCTION_HEADER_BYTES < staged[128 + owner]) {
          return -1;
        }

        set(staged, owner, 1);
        required += 1;
      } else {
        set(staged, 64 + owner, -1);
        set(staged, 128 + owner, -1);
      }

      owner += 1;
    }

    owner = 0;
    while (owner < count) limit CALLABLE_LIMIT {
      set(returns, owner, staged[owner]);
      set(returns, 64 + owner, staged[64 + owner]);
      set(returns, 128 + owner, staged[128 + owner]);
      owner += 1;
    }

    return required;
  }

  /// Publish required bits and callable-local instruction and code starts.
  public CallableReturnPlan materializeCallableReturnProducts(
    long callableCount,
    borrow mut words functionResultTypes,
    long statementCount,
    borrow mut words statementRows,
    long directCount,
    borrow mut words directRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words callStatements,
    borrow mut words callArgumentCounts,
    long loopCount,
    borrow mut words loopRows,
    borrow mut words loopWindowRows,
    borrow mut words returnRows
  ) {
    assert(-1 < callableCount);
    assert(callableCount < CALLABLE_LIMIT + 1);
    assert(bufferLength(functionResultTypes) == CALLABLE_LIMIT);
    assert(-1 < statementCount);
    assert(statementCount < STATEMENT_COUNT_LIMIT + 1);
    assert(bufferLength(statementRows) == 28672);
    assert(-1 < directCount);
    assert(directCount < DIRECT_LIMIT + 1);
    assert(bufferLength(directRows) == 28672);
    assert(-1 < callCount);
    assert(callCount < CALL_COUNT_LIMIT + 1);
    assert(bufferLength(callRows) == 1024);
    assert(bufferLength(callStatements) == CALL_COUNT_LIMIT);
    assert(bufferLength(callArgumentCounts) == CALL_COUNT_LIMIT);
    assert(-1 < loopCount);
    assert(loopCount < LOOP_COUNT_LIMIT + 1);
    assert(bufferLength(loopRows) == 2304);
    assert(bufferLength(loopWindowRows) == 768);
    assert(bufferLength(returnRows) == 192);

    region staging = new region(/* bytes= */ 1536, /* allocations= */ 1);
    words staged = allocate(staging, /* length= */ 192);
    boolean valid = addDirects(
      callableCount,
      statementCount,
      statementRows,
      directCount,
      directRows,
      staged
    );
    if (valid) {
      valid = addCalls(
        callableCount,
        statementCount,
        statementRows,
        callCount,
        callRows,
        callStatements,
        callArgumentCounts,
        staged
      );
    }

    if (valid) {
      valid = addLoops(callableCount, loopCount, loopRows, loopWindowRows, staged);
    }

    long count = -1;
    if (valid) {
      count = finish(callableCount, functionResultTypes, staged, returnRows);
    }

    drop(staged);
    drop(staging);
    if (count < 0) {
      return new CallableReturnPlan(0, false);
    }

    return new CallableReturnPlan(count, true);
  }
}
