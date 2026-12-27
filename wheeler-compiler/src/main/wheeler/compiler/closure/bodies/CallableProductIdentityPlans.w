//! Carries stable callable product identities through instruction composition.

module wheeler.compiler.closure.callable_product_identity_plans;

import wheeler.compiler.closure.callable_instruction_plans;

classical class CallableProductIdentityPlans {
  private const long CAPACITY = 4096;
  private const long DIGEST_BYTES = 32;
  private const long KIND_CALL = 0;
  private const long KIND_AGGREGATE = 1;
  private const long KIND_PROOF = 3;
  private const long STAGING_BYTES = CAPACITY * 8;

  /// Reports one complete source-independent identity carriage pass.
  public record CallableProductIdentityPlan(long identityCount, boolean valid) {}

  // Ownership and proof identities name the callable itself. They sort
  // before instruction zero. Reserve -2 for a failed join so neither a
  // missing instruction nor the first real instruction looks like failure.
  private long instruction(
    long count,
    borrow mut words compositions,
    long owner,
    long product,
    long offset,
    long kind
  ) {
    if (kind < KIND_CALL) {
      return -2;
    }

    if (KIND_PROOF < kind) {
      return -2;
    }

    if (KIND_AGGREGATE < kind) {
      if (product == -1) {
        if (offset == -1) {
          return -1;
        }
      }

      return -2;
    }

    if (product < 0) {
      return -2;
    }

    if (count - 1 < product) {
      return -2;
    }

    if (compositions[product] != owner) {
      return -2;
    }

    long base = compositions[4 * CAPACITY + product];
    long width = compositions[5 * CAPACITY + product];
    if (!callableInstructionRun(base, width)) {
      return -2;
    }

    if (offset < 0) {
      return -2;
    }

    if (width - 1 < offset) {
      return -2;
    }

    return base + offset;
  }

  // Several products can refer to one instruction. Compare the whole key
  // directly so even the largest source product needs no successor value.
  private boolean ordered(long row, borrow mut words rows, borrow mut words positions) {
    long previous = row - 1;
    if (rows[previous] != rows[row]) {
      return rows[previous] < rows[row];
    }

    if (positions[previous] != positions[row]) {
      return positions[previous] < positions[row];
    }

    long kind = 3 * CAPACITY + row;
    if (rows[kind - 1] != rows[kind]) {
      return rows[kind - 1] < rows[kind];
    }

    long source = 4 * CAPACITY + row;
    return rows[source - 1] < rows[source];
  }

  private boolean stage(
    long compositionCount,
    borrow mut words compositions,
    long count,
    borrow mut words rows,
    borrow mut words positions
  ) {
    long row = 0;
    while (row < count) limit CAPACITY {
      long owner = rows[row];
      if (owner < 0) {
        return false;
      }

      if (63 < owner) {
        return false;
      }

      if (rows[4 * CAPACITY + row] < 0) {
        return false;
      }

      long position = instruction(
        compositionCount,
        compositions,
        owner,
        rows[CAPACITY + row],
        rows[2 * CAPACITY + row],
        rows[3 * CAPACITY + row]
      );
      if (position < -1) {
        return false;
      }

      set(positions, row, position);
      if (0 < row) {
        if (!ordered(row, rows, positions)) {
          return false;
        }
      }

      row += 1;
    }

    return true;
  }

  /// Rebases instruction-bound identities and preserves all 32 identity bytes.
  public CallableProductIdentityPlan materializeCallableProductIdentityPlans(
    long compositionCount,
    borrow mut words compositionRows,
    long identityCount,
    borrow mut words identityRows,
    borrow byteview identities,
    borrow mut words outputRows,
    borrow mut bytes outputIdentities
  ) {
    assert(-1 < compositionCount);
    assert(compositionCount < CAPACITY + 1);
    assert(bufferLength(compositionRows) == 33024);
    assert(-1 < identityCount);
    assert(identityCount < CAPACITY + 1);
    assert(bufferLength(identityRows) == 5 * CAPACITY);
    assert(bufferLength(identities) == DIGEST_BYTES * CAPACITY);
    assert(bufferLength(outputRows) == 5 * CAPACITY);
    assert(bufferLength(outputIdentities) == DIGEST_BYTES * CAPACITY);

    // Only the instruction changes. Read the other columns and the digest
    // straight from the original rows after all joins and order checks pass.
    region staging = new region(STAGING_BYTES, 1);
    words positions = allocate(staging, CAPACITY);
    if (
      !stage(compositionCount, compositionRows, identityCount, identityRows, positions)
    ) {
      drop(positions);
      drop(staging);
      return new CallableProductIdentityPlan(0, false);
    }

    CallableProductIdentityPlan result = new CallableProductIdentityPlan(identityCount, true);
    long row = 0;
    while (row < identityCount) limit CAPACITY {
      set(outputRows, row, identityRows[row]);
      set(outputRows, CAPACITY + row, positions[row]);
      set(outputRows, 2 * CAPACITY + row, identityRows[3 * CAPACITY + row]);
      set(outputRows, 3 * CAPACITY + row, identityRows[4 * CAPACITY + row]);
      set(outputRows, 4 * CAPACITY + row, identityRows[CAPACITY + row]);
      row += 1;
    }

    long length = identityCount * DIGEST_BYTES;
    long index = 0;
    while (index < length) limit 131072 {
      setByte(outputIdentities, index, identities[index]);
      index += 1;
    }

    drop(positions);
    drop(staging);
    return result;
  }
}
