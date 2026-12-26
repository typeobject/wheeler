//! Resolves statement sequences into compact compiler IR.

module wheeler.compiler.sequences;

import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.helper_abi;
import wheeler.compiler.ir;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.local_statements;
import wheeler.compiler.operand_validity;
import wheeler.compiler.operands;
import wheeler.compiler.secondary_operands;
import wheeler.compiler.statement_kinds;
import wheeler.compiler.statement_opcodes;

classical class StatementSequences {
  private long resolutionPrefix(borrow mut words statementStarts) {
    long prefix = 0;
    while (prefix < MAX_SCALAR_HELPER_PARAMETERS) limit MAX_SCALAR_HELPER_PARAMETERS {
      if (statementStarts[prefix] < 0) {
        prefix += 1;
      } else {
        return prefix;
      }
    }

    return prefix;
  }

  /// Keeps each opcode and its two operands at the same statement index.
  public record StatementSequence(
    long count,
    long[64] opcodes,
    long[64] operands,
    long[64] secondaryOperands,
    boolean valid
  ) {}

  private boolean localNameValid(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long statementStart
  ) {
    long sourceOpcode = statementOpcode(source, tokenStarts, tokenLengths, statementStart);
    if (statementResultLocal(sourceOpcode, 0) < 0) {
      return true;
    }

    return classValueNameExists(source, tokenStarts, tokenLengths, statementStart + 1) == false;
  }

  private boolean operandValid(long opcode, long operand) {
    FocusedOperandValidity focused = focusedOperandValidity(opcode, operand);
    if (focused.applies) {
      return focused.valid;
    }

    return sequenceOperandValid(opcode, operand);
  }

  private StatementSequence invalidSequence() {
    long[64] absent = emptyStatementOperands();
    return new StatementSequence(0, emptyStatementOpcodes(), absent, absent, false);
  }

  /// Resolves one ordered source sequence without publishing partial results.
  public StatementSequence parseStatementSequence(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words statementStarts,
    long count
  ) {
    if (count < 0) {
      return invalidSequence();
    }

    if (MAX_MINIMAL_STATEMENTS < count) {
      return invalidSequence();
    }

    // Helpers put parameter markers before the first statement. Only lookup
    // sees that prefix. Code generation numbers the first statement zero.
    long prefix = 0;
    if (0 < count) {
      prefix = resolutionPrefix(statementStarts);
    }

    region arena = new region(/* bytes= */ 1536, /* allocations= */ 3);
    words opcodes = allocate(arena, MAX_MINIMAL_STATEMENTS);
    words operands = allocate(arena, MAX_MINIMAL_STATEMENTS);
    words secondary = allocate(arena, MAX_MINIMAL_STATEMENTS);

    long statement = 0;
    while (statement < count) limit MAX_MINIMAL_STATEMENTS {
      long index = prefix + statement;
      long start = statementStarts[index];
      long opcode = sequenceStatementOpcode(
        source,
        tokenStarts,
        tokenLengths,
        start,
        statementStarts,
        index
      );
      long operand = sequenceStatementOperand(
        source,
        tokenStarts,
        tokenLengths,
        start,
        statementStarts,
        index
      );

      boolean valid = operandValid(opcode, operand);
      if (valid) {
        valid = localNameValid(source, tokenStarts, tokenLengths, start);
      }

      if (valid == false) {
        drop(secondary);
        drop(operands);
        drop(opcodes);
        drop(arena);
        return invalidSequence();
      }

      long other = sequenceStatementSecondaryOperand(
        source,
        tokenStarts,
        tokenLengths,
        start,
        statementStarts,
        index
      );
      set(opcodes, statement, opcode);
      set(operands, statement, operand);
      set(secondary, statement, other);
      statement += 1;
    }

    // Fresh operands already hold zero. Unused opcodes need the distinct
    // sentinel that lets later passes distinguish them from real operations.
    while (statement < MAX_MINIMAL_STATEMENTS) limit MAX_MINIMAL_STATEMENTS {
      set(opcodes, statement, -1);
      statement += 1;
    }

    StatementSequence result = new StatementSequence(
      count,
      freezeStatementColumn(opcodes),
      freezeStatementColumn(operands),
      freezeStatementColumn(secondary),
      true
    );
    drop(arena);
    return result;
  }

  /// Checks that every resolved statement has a reversible global-update inverse.
  public boolean reversibleSequenceValid(StatementSequence sequence) {
    if (sequence.valid == false) {
      return false;
    }

    long statement = 0;
    while (statement < sequence.count) limit MAX_MINIMAL_STATEMENTS {
      long opcode = sequence.opcodes[statement];
      boolean reversible = opcode == STATEMENT_UPDATE_ADD;
      if (opcode == STATEMENT_UPDATE_SUB) {
        reversible = true;
      }

      if (opcode == STATEMENT_UPDATE_XOR) {
        reversible = true;
      }

      if (reversible == false) {
        return false;
      }

      statement += 1;
    }

    return true;
  }
}
