//! Owns root-statement staging bounds and the atomic publication of complete products.

module wheeler.compiler.closure.direct_statement_publication;

import wheeler.compiler.compiler_token_limits;

classical class DirectStatementPublication {
  /// Bounds root statements and their counted output columns.
  public const long MAX_STATEMENTS = 4096;
  /// Bounds the complete staged instruction stream.
  public const long MAX_CODE_BYTES = 262144;
  /// Counts statement, owner, instruction count, byte start/length, and type start/count.
  public const long DIRECT_COLUMNS = 7;
  /// Sizes the complete root-statement product window.
  public const long DIRECT_ROWS = MAX_STATEMENTS * DIRECT_COLUMNS;
  /// Counts owner, local index, and type columns.
  public const long TYPE_COLUMNS = 3;
  /// Sizes the complete direct local-type product window.
  public const long TYPE_ROWS = MAX_STATEMENTS * TYPE_COLUMNS;
  /// Bounds source-local functions.
  public const long DIRECT_FUNCTIONS = 64;
  /// Bounds source-local calls.
  public const long DIRECT_CALLS = 256;
  private const long TOKEN_COLUMNS = 3;
  private const long FUNCTION_COLUMNS = 2;
  private const long CALL_COLUMNS = 2;
  private const long WORD_BYTES = 8;
  private const long STAGING_WORDS = MAX_COMPILER_TOKENS * TOKEN_COLUMNS + DIRECT_ROWS + TYPE_ROWS
    + DIRECT_FUNCTIONS * FUNCTION_COLUMNS + DIRECT_CALLS * CALL_COLUMNS + MAX_STATEMENTS;
  /// Includes every scanner, row, type, coordinate, and code allocation.
  public const long DIRECT_STAGING_BYTES = STAGING_WORDS * WORD_BYTES + MAX_CODE_BYTES;
  /// Counts token columns, direct/type tables, function/call columns, widths, and code.
  public const long DIRECT_STAGING_BUFFERS = TOKEN_COLUMNS + 2 + FUNCTION_COLUMNS + CALL_COLUMNS
    + 2;

  /// Source bounds remain fixed while the writer appends roots to the batch.
  public record DirectWindow(
    long moduleOwner,
    long globalCount,
    long globalStart,
    long symbolCount,
    long functionCount,
    long statementCount,
    long callCount,
    long valueCount,
    long tokenCount
  ) {}

  /// The source ordinal selects visible names. The physical base selects
  /// the next free temporary. They diverge after the first expression.
  public record DirectRoot(
    long statement,
    long owner,
    long ordinal,
    long effect,
    long token,
    long word,
    long call,
    long base,
    long instructionStart
  ) {}

  /// A call contributes to the instruction prefix of its owner. Its code
  /// and types belong to the later call pass, so it consumes no direct rows.
  public record DirectStep(
    long next,
    long instructions,
    long width,
    long resultType,
    long failureCode,
    boolean valid
  ) {}

  /// Reports the complete published prefix or one failing private statement coordinate.
  public record DirectStatementPlan(
    long productCount,
    long instructionCount,
    long length,
    long typeCount,
    long failureStatement,
    long failureCode,
    boolean valid
  ) {}

  // The statement and type tables share a stride. Copy the active rows
  // of each column so a shorter batch leaves the caller's tails alone.
  private void copyColumns(
    long columns,
    long count,
    borrow mut words source,
    borrow mut words target
  ) {
    long column = 0;
    while (column < columns) limit DIRECT_COLUMNS {
      long row = 0;
      while (row < count) limit MAX_STATEMENTS {
        long cell = column * MAX_STATEMENTS + row;
        set(target, cell, source[cell]);
        row += 1;
      }

      column += 1;
    }
  }

  /// Check every output window before copying the first row.
  public DirectStatementPlan publishDirectStatements(
    DirectStatementPlan batch,
    long callCount,
    long functionCount,
    long statementCount,
    borrow mut words stagedRows,
    borrow mut words stagedCallKinds,
    borrow mut words stagedCallResultOperands,
    borrow mut words stagedResultTypes,
    borrow mut words stagedTypes,
    borrow mut words stagedWidths,
    borrow byteview stagedCode,
    borrow mut words directRows,
    borrow mut words callRows,
    borrow mut words callResultOperands,
    borrow mut words functionResultTypes,
    borrow mut words typeRows,
    borrow mut words statementPhysicalWidths,
    borrow mut bytes output
  ) {
    if (batch.valid == false) {
      return new DirectStatementPlan(
        0,
        0,
        0,
        0,
        batch.failureStatement,
        batch.failureCode,
        false
      );
    }

    long productCount = batch.productCount;
    long typeCount = batch.typeCount;
    long length = batch.length;
    assert(-1 < batch.instructionCount);
    assert(-1 < productCount);
    assert(productCount < MAX_STATEMENTS + 1);
    assert(-1 < typeCount);
    assert(typeCount < MAX_STATEMENTS + 1);
    assert(-1 < statementCount);
    assert(statementCount < MAX_STATEMENTS + 1);
    assert(-1 < callCount);
    assert(callCount < DIRECT_CALLS + 1);
    assert(-1 < functionCount);
    assert(functionCount < DIRECT_FUNCTIONS + 1);
    assert(-1 < length);
    assert(length < MAX_CODE_BYTES + 1);
    assert(bufferLength(stagedRows) == DIRECT_ROWS);
    assert(bufferLength(directRows) == DIRECT_ROWS);
    assert(bufferLength(stagedTypes) == TYPE_ROWS);
    assert(bufferLength(typeRows) == TYPE_ROWS);
    assert(bufferLength(stagedWidths) == MAX_STATEMENTS);
    assert(bufferLength(statementPhysicalWidths) == MAX_STATEMENTS);
    assert(bufferLength(stagedResultTypes) == DIRECT_FUNCTIONS);
    assert(bufferLength(functionResultTypes) == DIRECT_FUNCTIONS);
    assert(bufferLength(stagedCode) == MAX_CODE_BYTES);
    assert(bufferLength(output) == MAX_CODE_BYTES);
    if (0 < callCount) {
      assert(bufferLength(stagedCallKinds) == DIRECT_CALLS);
      assert(bufferLength(stagedCallResultOperands) == DIRECT_CALLS);
      assert(bufferLength(callRows) == DIRECT_CALLS * 4);
      assert(bufferLength(callResultOperands) == DIRECT_CALLS);
    }

    DirectStatementPlan result = new DirectStatementPlan(
      productCount,
      batch.instructionCount,
      length,
      typeCount,
      -1,
      0,
      true
    );

    copyColumns(DIRECT_COLUMNS, productCount, stagedRows, directRows);
    copyColumns(TYPE_COLUMNS, typeCount, stagedTypes, typeRows);

    long call = 0;
    while (call < callCount) limit DIRECT_CALLS {
      set(callRows, DIRECT_CALLS + call, stagedCallKinds[call]);
      set(callResultOperands, call, stagedCallResultOperands[call]);
      call += 1;
    }

    long function = 0;
    while (function < functionCount) limit DIRECT_FUNCTIONS {
      set(functionResultTypes, function, stagedResultTypes[function]);
      function += 1;
    }

    long statement = 0;
    while (statement < statementCount) limit MAX_STATEMENTS {
      set(statementPhysicalWidths, statement, stagedWidths[statement]);
      statement += 1;
    }

    long codeByte = 0;
    while (codeByte < length) limit MAX_CODE_BYTES {
      setByte(output, codeByte, stagedCode[codeByte]);
      codeByte += 1;
    }

    return result;
  }
}
