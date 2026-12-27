//! Verifies circuit claims over the checked operation windows.

module wheeler.compiler.circuit_proofs;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.proof_rules;
import wheeler.compiler.quantum_forms;
import wheeler.compiler.quantum_verifier;
import wheeler.core.encoding.binary;

classical class CircuitProofs {
  private const long STACK_BYTES = 2 * MAX_CLOSURE_INSTRUCTIONS * 8;

  // A checked dynamic circuit starts with preparation. All other
  // admitted operations belong to the closed set of gates and lifts.
  // Negating a finite angle or toggling a direction twice restores the
  // original bits. Reversing the operation order twice restores the list.
  private boolean unitaryBody(borrow byteview artifact, long header) {
    if (readUnsigned(artifact, header + 12, 4) == 0) {
      return true;
    }

    return readUnsigned(artifact, header + 16, 4) != Q_PREPARE;
  }

  private boolean matches(borrow byteview artifact, long left, long right, boolean inverse) {
    // The header includes the field count. Equal headers let us walk
    // both operand windows using the same byte offset.
    if (readSigned(artifact, left) != readSigned(artifact, right)) {
      return false;
    }

    long last = 8 * readUnsigned(artifact, left + 4, 4);
    long offset = 8;
    while (offset < last) limit 4 {
      if (readSigned(artifact, left + offset) != readSigned(artifact, right + offset)) {
        return false;
      }

      offset += 8;
    }

    long value = readSigned(artifact, left + last);
    if (inverse) {
      if (readUnsigned(artifact, left, 4) == Q_LIFT) {
        value = value ^ 1;
      } else {
        if (gateAngle(readSigned(artifact, left + 8))) {
          value = value ^ -9223372036854775808;
        }
      }
    }

    return value == readSigned(artifact, right + last);
  }

  // Keep offsets instead of copying variable-width instructions. A pop
  // can expose another inverse pair, so a single lookback is not enough.
  private long reduce(borrow byteview artifact, long header, borrow mut words stack, long base) {
    long count = readUnsigned(artifact, header + 12, 4);
    long cursor = header + 16;
    long size = 0;
    long row = 0;
    while (row < count) limit MAX_CLOSURE_INSTRUCTIONS {
      boolean cancel = false;
      if (0 < size) {
        cancel = matches(artifact, stack[base + size - 1], cursor, /* inverse= */ true);
      }

      if (cancel) {
        size -= 1;
      } else {
        set(stack, base + size, cursor);
        size += 1;
      }

      cursor += 8 + 8 * readUnsigned(artifact, cursor + 4, 4);
      row += 1;
    }

    return size;
  }

  private boolean sameBody(
    borrow byteview artifact,
    long left,
    long right,
    borrow mut words stack
  ) {
    long size = reduce(artifact, left, stack, /* base= */ 0);
    if (size != reduce(artifact, right, stack, size)) {
      return false;
    }

    long index = 0;
    while (index < size) limit MAX_CLOSURE_INSTRUCTIONS {
      if (
        matches(artifact, stack[index], stack[size + index], /* inverse= */ false) == false
      ) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  /// Circuit IDs count from zero independently of the classical methods.
  public boolean validCircuitClaim(
    borrow byteview artifact,
    borrow mut words scratch,
    long circuits,
    long rule,
    long subject,
    long argument
  ) {
    if (circuits < subject + 1) {
      return false;
    }

    long left = scratch[CIRCUIT_ROWS + subject];
    if (unitaryBody(artifact, left) == false) {
      return false;
    }

    if (rule == PROOF_GENERATED_ADJOINT) {
      return argument == -1;
    }

    if (rule != PROOF_CIRCUIT_EQUIVALENCE) {
      return false;
    }

    if (argument < 0) {
      return false;
    }

    if (argument < circuits) {
      long right = scratch[CIRCUIT_ROWS + argument];
      if (unitaryBody(artifact, right) == false) {
        return false;
      }

      if (
        readUnsigned(artifact, left + 8, 4) != readUnsigned(artifact, right + 8, 4)
      ) {
        return false;
      }

      long capacity = readUnsigned(artifact, left + 12, 4) + readUnsigned(
        artifact,
        right + 12,
        4
      );
      region arena = new region(/* bytes= */ STACK_BYTES, /* allocations= */ 1);
      words stack = allocate(arena, capacity);
      boolean valid = sameBody(artifact, left, right, stack);
      drop(stack);
      drop(arena);
      return valid;
    }

    return false;
  }
}
