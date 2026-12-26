//! Defines the bounded source IR exchanged by parser and code generator.

module wheeler.compiler.ir;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_signatures;
import wheeler.compiler.type_codes;

classical class CompilerIr {

  /// Defines immutable `SourceRange` values for this module.
  public record SourceRange(long start, long length) {}

  /// Defines one bounded helper body and its resolved scalar signature.
  public record HelperBody(
    SourceRange name,
    long[64] opcodes,
    long[64] operands,
    long[64] secondaryOperands,
    long kind,
    long parameterCount,
    long[16] parameterTypes,
    long statementCount,
    long resultStatement,
    long[64] callTargetStarts,
    long[64] callTargetLengths,
    long[64] callStatements,
    long[64] callFunctions,
    long callCount
  ) {}

  /// Each declaration extends the immutable list at its head. The parser
  /// can add a body without copying the earlier bodies or filling empty slots.
  public variant HelperList {
    case Empty();
    case More(HelperBody body, HelperList previous);
  }

  /// Defines immutable `MinimalProgram` values for this module.
  public record MinimalProgram(
    SourceRange name,
    SourceRange global,
    long globalCount,
    long initialValue,
    long statementCount,
    long[64] statementOpcodes,
    long[64] statementOperands,
    long[64] statementSecondaryOperands,
    long[64] entryCallStatements,
    long[64] entryCallFunctions,
    long entryCallCount,
    long helperCount,
    HelperList helpers,
    SourceRange proofName,
    long proofCount,
    long helperCallCount,
    long preReverseStatementCount,
    boolean library
  ) {}

  /// Function IDs follow declaration order. Start at the last declaration
  /// and count back to the requested ID in either the parsed or resolved list.
  public HelperBody declaredHelper(HelperList helpers, long count, long index) {
    assert(-1 < index);
    assert(index < count);
    long remaining = count;
    HelperList cursor = helpers;

    while (index < remaining) limit MAX_SCALAR_HELPERS {
      remaining -= 1;
      match (cursor) {
        case HelperList.More(HelperBody body, HelperList previous) {
          if (index == remaining) {
            return body;
          }

          cursor = previous;
        }
        case HelperList.Empty() {
          assert(false);
        }
      }
    }

    assert(false);
    return emptyHelperBody();
  }

  /// The entry-only layout still asks for the absent first helper's widths.
  public HelperBody helperAt(MinimalProgram program, long index) {
    if (program.helperCount == 0) {
      assert(index == 0);
      return emptyHelperBody();
    }

    return declaredHelper(program.helpers, program.helperCount, index);
  }

  /// Builds the canonical bounded parameter-type column for one scalar helper.
  public long[16] scalarHelperParameterTypes(long kind, long parameterCount) {
    long parameterType = TYPE_SIGNED;
    if (booleanParameterHelper(kind)) {
      parameterType = TYPE_BOOLEAN;
    }

    return new long[16](
      scalarHelperParameterType(parameterType, parameterCount, 0),
      scalarHelperParameterType(parameterType, parameterCount, 1),
      scalarHelperParameterType(parameterType, parameterCount, 2),
      scalarHelperParameterType(parameterType, parameterCount, 3),
      scalarHelperParameterType(parameterType, parameterCount, 4),
      scalarHelperParameterType(parameterType, parameterCount, 5),
      scalarHelperParameterType(parameterType, parameterCount, 6),
      scalarHelperParameterType(parameterType, parameterCount, 7),
      scalarHelperParameterType(parameterType, parameterCount, 8),
      scalarHelperParameterType(parameterType, parameterCount, 9),
      scalarHelperParameterType(parameterType, parameterCount, 10),
      scalarHelperParameterType(parameterType, parameterCount, 11),
      scalarHelperParameterType(parameterType, parameterCount, 12),
      scalarHelperParameterType(parameterType, parameterCount, 13),
      scalarHelperParameterType(parameterType, parameterCount, 14),
      scalarHelperParameterType(parameterType, parameterCount, 15)
    );
  }

  private long scalarHelperParameterType(long type, long count, long index) {
    if (index < count) {
      return type;
    }

    return 0;
  }

  /// Returns one absent helper used to fill a bounded helper table.
  public HelperBody emptyHelperBody() {
    return new HelperBody(
      new SourceRange(0, 0),
      emptyStatementOpcodes(),
      emptyStatementOperands(),
      emptyStatementOperands(),
      HELPER_VOID,
      0,
      scalarHelperParameterTypes(HELPER_VOID, 0),
      0,
      0,
      emptyHelperCallOffsets(),
      emptyHelperCallOffsets(),
      emptyHelperCallIdentities(),
      emptyHelperCallIdentities(),
      0
    );
  }

  /// Returns the entry statement sequence through the shared helper-body shape.
  public HelperBody entryBody(MinimalProgram program) {
    return new HelperBody(
      program.name,
      program.statementOpcodes,
      program.statementOperands,
      program.statementSecondaryOperands,
      HELPER_VOID,
      0,
      scalarHelperParameterTypes(HELPER_VOID, 0),
      program.statementCount,
      0,
      emptyHelperCallOffsets(),
      emptyHelperCallOffsets(),
      program.entryCallStatements,
      program.entryCallFunctions,
      program.entryCallCount
    );
  }

  /// Takes the completed column so each indexed read can use the same owner.
  /// Borrowing it would add a loan temporary for every element in the array.
  public long[64] freezeStatementColumn(words values) {
    long[64] column = new long[64](
      values[0],
      values[1],
      values[2],
      values[3],
      values[4],
      values[5],
      values[6],
      values[7],
      values[8],
      values[9],
      values[10],
      values[11],
      values[12],
      values[13],
      values[14],
      values[15],
      values[16],
      values[17],
      values[18],
      values[19],
      values[20],
      values[21],
      values[22],
      values[23],
      values[24],
      values[25],
      values[26],
      values[27],
      values[28],
      values[29],
      values[30],
      values[31],
      values[32],
      values[33],
      values[34],
      values[35],
      values[36],
      values[37],
      values[38],
      values[39],
      values[40],
      values[41],
      values[42],
      values[43],
      values[44],
      values[45],
      values[46],
      values[47],
      values[48],
      values[49],
      values[50],
      values[51],
      values[52],
      values[53],
      values[54],
      values[55],
      values[56],
      values[57],
      values[58],
      values[59],
      values[60],
      values[61],
      values[62],
      values[63]
    );
    drop(values);
    return column;
  }

  /// Returns one empty helper-call offset column.
  public long[64] emptyHelperCallOffsets() {
    return emptyStatementOperands();
  }

  /// Returns one empty helper-call statement or function column.
  public long[64] emptyHelperCallIdentities() {
    return emptyStatementOpcodes();
  }

  /// Returns the sole empty opcode column used before a parse succeeds.
  public long[64] emptyStatementOpcodes() {
    return new long[64](
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1,
      -1
    );
  }

  /// Returns the sole empty operand column used before a parse succeeds.
  public long[64] emptyStatementOperands() {
    return new long[64](
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0
    );
  }

  /// Defines the closed `MinimalProgramResult` cases exported by this module.
  public variant MinimalProgramResult {
    case Value(MinimalProgram program);
    case Error(long offset);
  }
}
