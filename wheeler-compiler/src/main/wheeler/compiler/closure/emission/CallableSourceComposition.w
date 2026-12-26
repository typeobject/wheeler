//! Composes source-ordered direct and structured products into callable windows.

module wheeler.compiler.closure.callable_source_composition;

import wheeler.compiler.closure.callable_code;
import wheeler.compiler.closure.loop_body_layouts;

classical class CallableSourceComposition {
  private const long MAX_CALLABLES = 64;
  private const long MAX_FRAME_LOCALS = 256;
  private const long MAX_PRODUCTS = 4096;
  private const long MAX_WINDOWS = 256;
  private const long MAX_CODE_BYTES = 262144;
  private const long CALLABLE_ROWS = 5 * MAX_CALLABLES;
  private const long TYPE_ROWS = 3 * MAX_PRODUCTS;
  private const long TYPE_START = 3 * MAX_CALLABLES;
  private const long TYPE_COUNT = 4 * MAX_CALLABLES;
  private const long TYPE_CODE = 2 * MAX_PRODUCTS;
  private const long STAGING_BYTES = (CALLABLE_ROWS + TYPE_ROWS) * 8 + MAX_CODE_BYTES;

  /// Reports complete function code and local-type windows.
  public record CallableSourceCompositionPlan(
    long instructionCount,
    long length,
    long typeCount,
    boolean valid
  ) {}

  private void requireInputs(
    long entry,
    long owners,
    long count,
    borrow mut words statements,
    long directCount,
    borrow mut words direct,
    borrow byteview directCode,
    long callCount,
    borrow mut words callStatements,
    borrow mut words calls,
    borrow byteview callCode,
    long loopCount,
    borrow mut words loops,
    borrow mut words windows,
    borrow byteview loopCode,
    borrow mut words results,
    borrow mut words returns,
    borrow mut words functions,
    borrow mut words types,
    borrow mut bytes output
  ) {
    assert(-1 < owners);
    assert(owners < MAX_CALLABLES + 1);
    assert(-2 < entry);
    assert(entry < owners);
    assert(bufferLength(results) == MAX_CALLABLES);
    assert(bufferLength(returns) == 3 * MAX_CALLABLES);
    if (-1 < entry) {
      assert(results[entry] == 0);
    }

    assert(-1 < count);
    assert(count < MAX_PRODUCTS + 1);
    assert(bufferLength(statements) == LOOP_STATEMENT_ROWS);
    assert(-1 < directCount);
    assert(directCount < MAX_PRODUCTS + 1);
    assert(bufferLength(direct) == 7 * MAX_PRODUCTS);
    assert(bufferLength(directCode) == MAX_CODE_BYTES);

    assert(-1 < callCount);
    assert(callCount < MAX_WINDOWS + 1);
    assert(bufferLength(callStatements) == MAX_WINDOWS);
    assert(bufferLength(calls) == 3 * MAX_WINDOWS);
    assert(bufferLength(callCode) == MAX_CODE_BYTES);
    assert(-1 < loopCount);
    assert(loopCount < MAX_WINDOWS + 1);
    assert(bufferLength(loops) == 9 * MAX_WINDOWS);
    assert(bufferLength(windows) == 3 * MAX_WINDOWS);
    assert(bufferLength(loopCode) == MAX_CODE_BYTES);

    assert(bufferLength(functions) == CALLABLE_ROWS);
    assert(bufferLength(types) == TYPE_ROWS);
    assert(bufferLength(output) == MAX_CODE_BYTES);
  }

  // The four input tables can interleave within one frame. Count rows
  // for each owner first. That count defines the only legal range of
  // physical locals if the frame has neither a gap nor a duplicate.
  private boolean countTypes(
    long owners,
    long count,
    borrow mut words rows,
    borrow mut words functions
  ) {
    assert(-1 < count);
    assert(count < MAX_PRODUCTS + 1);
    assert(bufferLength(rows) == TYPE_ROWS);

    long row = 0;
    while (row < count) limit MAX_PRODUCTS {
      long owner = rows[row];
      if (owner < 0) {
        return false;
      }

      if (owners - 1 < owner) {
        return false;
      }

      long width = functions[TYPE_COUNT + owner];
      if (width == MAX_FRAME_LOCALS) {
        return false;
      }

      set(functions, TYPE_COUNT + owner, width + 1);
      row += 1;
    }

    return true;
  }

  private boolean placeTypes(
    long count,
    borrow mut words rows,
    borrow mut words functions,
    borrow mut words types
  ) {
    long row = 0;
    while (row < count) limit MAX_PRODUCTS {
      long owner = rows[row];
      long local = rows[MAX_PRODUCTS + row];
      if (local < 0) {
        return false;
      }

      if (functions[TYPE_COUNT + owner] - 1 < local) {
        return false;
      }

      long position = functions[TYPE_START + owner] + local;
      if (types[TYPE_CODE + position] != 0) {
        return false;
      }

      long code = rows[TYPE_CODE + row];
      if (code < 1) {
        return false;
      }

      set(types, position, owner);
      set(types, MAX_PRODUCTS + position, local);
      set(types, TYPE_CODE + position, code);
      row += 1;
    }

    return true;
  }

  private long stageTypes(
    long owners,
    long signatureCount,
    borrow mut words signatures,
    long directCount,
    borrow mut words direct,
    long callCount,
    borrow mut words calls,
    long loopCount,
    borrow mut words loops,
    borrow mut words functions,
    borrow mut words types
  ) {
    if (countTypes(owners, signatureCount, signatures, functions) == false) {
      return -1;
    }

    if (countTypes(owners, directCount, direct, functions) == false) {
      return -1;
    }

    if (countTypes(owners, callCount, calls, functions) == false) {
      return -1;
    }

    if (countTypes(owners, loopCount, loops, functions) == false) {
      return -1;
    }

    long count = 0;
    long owner = 0;
    while (owner < owners) limit MAX_CALLABLES {
      set(functions, TYPE_START + owner, count);
      count += functions[TYPE_COUNT + owner];
      owner += 1;
    }

    if (MAX_PRODUCTS < count) {
      return -1;
    }

    // Code placement used these cells for statement origins. Clear only
    // the live type codes. Each successful insertion fills the other two
    // columns, and every position must receive exactly one positive code.
    long row = 0;
    while (row < count) limit MAX_PRODUCTS {
      set(types, TYPE_CODE + row, 0);
      row += 1;
    }

    if (placeTypes(signatureCount, signatures, functions, types) == false) {
      return -1;
    }

    if (placeTypes(directCount, direct, functions, types) == false) {
      return -1;
    }

    if (placeTypes(callCount, calls, functions, types) == false) {
      return -1;
    }

    if (placeTypes(loopCount, loops, functions, types) == false) {
      return -1;
    }

    return count;
  }

  private void copyColumns(
    long count,
    long stride,
    long columns,
    borrow mut words source,
    borrow mut words target
  ) {
    long column = 0;
    while (column < columns) limit 5 {
      long row = 0;
      while (row < count) limit MAX_PRODUCTS {
        long cell = column * stride + row;
        set(target, cell, source[cell]);
        row += 1;
      }

      column += 1;
    }
  }

  /// Publish callable-local code and types after placing every product.
  public CallableSourceCompositionPlan composeCallableSourceProducts(
    long entryCallable,
    long callableCount,
    long statementCount,
    borrow mut words statementRows,
    long directCount,
    borrow mut words directRows,
    borrow byteview directCode,
    long callCount,
    borrow mut words callStatements,
    borrow mut words callWindowRows,
    borrow byteview callCode,
    long loopCount,
    borrow mut words loopRows,
    borrow mut words loopWindowRows,
    borrow byteview loopCode,
    long signatureTypeCount,
    borrow mut words signatureTypes,
    long directTypeCount,
    borrow mut words directTypes,
    long callTypeCount,
    borrow mut words callTypes,
    long loopTypeCount,
    borrow mut words loopTypes,
    borrow mut words functionResultTypes,
    borrow mut words returnRows,
    borrow mut words callableRows,
    borrow mut words outputTypes,
    borrow mut bytes outputCode
  ) {
    requireInputs(
      entryCallable,
      callableCount,
      statementCount,
      statementRows,
      directCount,
      directRows,
      directCode,
      callCount,
      callStatements,
      callWindowRows,
      callCode,
      loopCount,
      loopRows,
      loopWindowRows,
      loopCode,
      functionResultTypes,
      returnRows,
      callableRows,
      outputTypes,
      outputCode
    );

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 3);
    words functions = allocate(staging, CALLABLE_ROWS);
    words types = allocate(staging, TYPE_ROWS);
    bytes code = allocateBytes(staging, MAX_CODE_BYTES);
    CallableCodePlan plan = stageCallableCode(
      entryCallable,
      callableCount,
      statementCount,
      statementRows,
      directCount,
      directRows,
      directCode,
      callCount,
      callStatements,
      callWindowRows,
      callCode,
      loopCount,
      loopRows,
      loopWindowRows,
      loopCode,
      functionResultTypes,
      returnRows,
      functions,
      types,
      code
    );

    long count = -1;
    if (-1 < plan.next) {
      count = stageTypes(
        callableCount,
        signatureTypeCount,
        signatureTypes,
        directTypeCount,
        directTypes,
        callTypeCount,
        callTypes,
        loopTypeCount,
        loopTypes,
        functions,
        types
      );
    }

    if (-1 < count) {
      copyColumns(callableCount, MAX_CALLABLES, 5, functions, callableRows);
      copyColumns(count, MAX_PRODUCTS, 3, types, outputTypes);

      long index = 0;
      while (index < plan.next) limit MAX_CODE_BYTES {
        setByte(outputCode, index, code[index]);
        index += 1;
      }
    }

    drop(code);
    drop(types);
    drop(functions);
    drop(staging);
    if (count < 0) {
      return new CallableSourceCompositionPlan(0, 0, 0, false);
    }

    return new CallableSourceCompositionPlan(plan.instructions, plan.next, count, true);
  }
}
