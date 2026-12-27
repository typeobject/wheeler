//! Bind intrinsic owners and their index and value slots.

module wheeler.compiler.borrowed_intrinsic_resolution;

import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.borrowed_intrinsic_syntax;
import wheeler.compiler.local_resolution;
import wheeler.compiler.owned_storage_operands;

classical class BorrowedIntrinsicResolution {
  /// An invalid intrinsic still belongs to this resolver.
  public record ResolvedBorrowedIntrinsic(long opcode, boolean applies) {}

  /// A byte write can use a loan or advance an owned value. Keep the
  /// selected opcode with the slot so both decisions use the same lookup.
  public record BorrowedIntrinsicOperand(long value, long opcode, boolean applies) {}

  /// Bind the storage name in the history before the current statement.
  public BorrowedIntrinsicOperand resolveBorrowedIntrinsicOperand(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words previousStarts,
    long previousCount,
    long statementStart,
    long sourceOpcode
  ) {
    IntrinsicForm form = intrinsicForm(sourceOpcode);
    if (form.count == 0) {
      return new BorrowedIntrinsicOperand(-1, -1, false);
    }

    long token = statementStart + form.first;
    if (form.opcode == STATEMENT_SET_BYTE) {
      OwnedBytesOperand owner = resolvePriorOwnedBytes(
        source,
        tokenStarts,
        tokenLengths,
        previousStarts,
        previousCount,
        token
      );
      if (-1 < owner.value) {
        if (owner.value < INTRINSIC_LOCAL_SOURCE_COUNT) {
          return new BorrowedIntrinsicOperand(owner.value, STATEMENT_SET_OWNED_BYTE, true);
        }

        return new BorrowedIntrinsicOperand(-1, -1, true);
      }
    }

    long local = resolvePriorDeclaration(
      source,
      tokenStarts,
      tokenLengths,
      previousStarts,
      previousCount,
      token,
      true
    );
    return new BorrowedIntrinsicOperand(local, form.opcode, true);
  }

  /// Length has no second operand. A read needs one index. A write packs
  /// the index above its value, each in one checked base-256 digit.
  public long intrinsicSecondaryOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words prior,
    long count,
    long head,
    long kind
  ) {
    IntrinsicForm form = intrinsicForm(kind);
    if (form.count == 0) {
      return -1;
    }

    if (form.count == 1) {
      return 0;
    }

    long token = head + form.first + 2;
    long index = resolvePriorDeclaration(source, starts, lengths, prior, count, token, true);
    if (index < 0) {
      return -1;
    }

    if (form.count == 2) {
      return index;
    }

    long value = resolvePriorDeclaration(
      source,
      starts,
      lengths,
      prior,
      count,
      token + 2,
      true
    );
    if (value < 0) {
      return -1;
    }

    return index * INTRINSIC_LOCAL_SOURCE_COUNT + value;
  }

  /// Select the operation only after every source has a frame slot.
  public ResolvedBorrowedIntrinsic resolveBorrowedIntrinsic(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words prior,
    long count,
    long head,
    long kind
  ) {
    BorrowedIntrinsicOperand owner = resolveBorrowedIntrinsicOperand(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (owner.value < 0) {
      return new ResolvedBorrowedIntrinsic(-1, owner.applies);
    }

    long second = intrinsicSecondaryOperand(
      source,
      starts,
      lengths,
      prior,
      count,
      head,
      kind
    );
    if (second < 0) {
      return new ResolvedBorrowedIntrinsic(-1, true);
    }

    return new ResolvedBorrowedIntrinsic(owner.opcode, true);
  }
}
