//! Encodes signed ordering operands once in left-to-right source order.

module wheeler.compiler.signed_ordering_encoding;

import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.signed_ordering_kinds;

classical class SignedOrderingEncoding {
  private const long ORDERING_CODE_BYTES = 96;

  private long writeOperand(
    borrow mut bytes output,
    long cursor,
    long local,
    long kind,
    long value
  ) {
    long load = OPCODE_LOCAL_CONST;
    if (kind == ASSERTION_LOCAL) {
      load = OPCODE_LOCAL_MOVE;
    }

    if (kind == ASSERTION_GLOBAL) {
      load = OPCODE_LOCAL_LOAD_GLOBAL;
    }

    return writeBinary(output, cursor, load, local, value);
  }

  private boolean operandBeforeTemporaries(long kind, long value, long localBase) {
    if (signedOrderingValueValid(kind, value)) {} else {
      return false;
    }

    if (kind == ASSERTION_LOCAL) {
      return value < localBase;
    }

    return true;
  }

  /// Validates both operands, three frame slots, and the complete output window before writes.
  public long writeSignedOrderingAssertion(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long left,
    long right,
    long localBase
  ) {
    if (cursor < 0) {
      return -1;
    }

    if (bufferLength(output) - cursor < ORDERING_CODE_BYTES) {
      return -1;
    }

    if (signedOrderingValueValid(ASSERTION_LOCAL, localBase)) {} else {
      return -1;
    }

    if (signedOrderingValueValid(ASSERTION_LOCAL, localBase + 2)) {} else {
      return -1;
    }

    long leftKind = signedOrderingLeftKind(opcode);
    long rightKind = signedOrderingRightKind(opcode);
    if (operandBeforeTemporaries(leftKind, left, localBase)) {} else {
      return -1;
    }

    if (operandBeforeTemporaries(rightKind, right, localBase)) {} else {
      return -1;
    }

    cursor = writeOperand(output, cursor, localBase, leftKind, left);
    cursor = writeOperand(output, cursor, localBase + 1, rightKind, right);
    cursor = writeTernary(
      output,
      cursor,
      OPCODE_LOCAL_LT,
      localBase + 2,
      localBase,
      localBase + 1
    );
    return writeUnary(output, cursor, OPCODE_EXPECT_TRUE, localBase + 2);
  }
}
