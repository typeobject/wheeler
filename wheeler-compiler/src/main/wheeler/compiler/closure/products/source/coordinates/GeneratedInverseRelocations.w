//! Reorders stable call relocations onto generated inverse instruction windows.

module wheeler.compiler.closure.generated_inverse_relocations;

classical class GeneratedInverseRelocations {
  private const long CALLABLE_INSTRUCTION_COUNT_ROW = 64;
  private const long CALLABLE_ROWS = 320;
  private const long IDENTITY_BYTES = 32;
  private const long MAX_CALLABLES = 64;
  private const long MAX_CALLS = 256;
  private const long MAX_INSTRUCTIONS = 32768;
  private const long RELOCATION_IDENTITY_BYTES = MAX_CALLS * IDENTITY_BYTES;
  private const long RELOCATION_ROWS = 3 * MAX_CALLS;
  private const long STAGING_BYTES = RELOCATION_ROWS * 8 + RELOCATION_IDENTITY_BYTES;

  /// Reports one complete inverse relocation product.
  public record GeneratedInverseRelocationPlan(long relocationCount, boolean valid) {}

  // Keep the terminal return last. The instruction before it becomes
  // instruction zero. Check the count before subtracting either offset.
  private long coordinate(
    long callableCount,
    borrow mut words callables,
    long owner,
    borrow mut words rows,
    long row
  ) {
    if (owner < 0) {
      return -1;
    }

    if (callableCount - 1 < owner) {
      return -1;
    }

    if (rows[2 * MAX_CALLS + row] != owner) {
      return -1;
    }

    long count = callables[CALLABLE_INSTRUCTION_COUNT_ROW + owner];
    if (count < 2) {
      return -1;
    }

    if (MAX_INSTRUCTIONS < count) {
      return -1;
    }

    long instruction = rows[row];
    if (instruction < 0) {
      return -1;
    }

    if (count - 2 < instruction) {
      return -1;
    }

    return owner * MAX_INSTRUCTIONS + count - 2 - instruction;
  }

  // Sort just the coordinates and source indices. Equal keys mean two
  // relocations claim the same instruction, even if their targets agree.
  private boolean orderCalls(
    long callableCount,
    borrow mut words callables,
    long count,
    borrow mut words rows,
    borrow mut words owners,
    borrow mut words staged
  ) {
    long row = 0;
    while (row < count) limit MAX_CALLS {
      long key = coordinate(callableCount, callables, owners[row], rows, row);
      if (key < 0) {
        return false;
      }

      long index = row;
      while (0 < index) limit MAX_CALLS {
        long prior = staged[index - 1];
        if (prior == key) {
          return false;
        }

        if (prior < key) {
          break;
        }

        set(staged, index, prior);
        set(staged, MAX_CALLS + index, staged[MAX_CALLS + index - 1]);
        index -= 1;
      }

      set(staged, index, key);
      set(staged, MAX_CALLS + index, row);
      row += 1;
    }

    return true;
  }

  // Once a row has its final rank the source index has served its purpose.
  // Replace it with the target and split the key into the two output columns.
  private void gather(
    long count,
    borrow mut words rows,
    borrow byteview identities,
    borrow mut words staged,
    borrow mut bytes ordered
  ) {
    long row = 0;
    while (row < count) limit MAX_CALLS {
      long source = staged[MAX_CALLS + row];
      long key = staged[row];
      set(staged, row, key % MAX_INSTRUCTIONS);
      set(staged, MAX_CALLS + row, rows[MAX_CALLS + source]);
      set(staged, 2 * MAX_CALLS + row, key / MAX_INSTRUCTIONS);

      long offset = 0;
      while (offset < IDENTITY_BYTES) limit IDENTITY_BYTES {
        setByte(
          ordered,
          row * IDENTITY_BYTES + offset,
          identities[source * IDENTITY_BYTES + offset]
        );
        offset += 1;
      }

      row += 1;
    }
  }

  /// Publish inverse call coordinates with the original targets and identities.
  public GeneratedInverseRelocationPlan materializeGeneratedInverseRelocations(
    long callableCount,
    borrow mut words callableRows,
    long relocationCount,
    borrow mut words relocationRows,
    borrow mut words relocationOwners,
    borrow byteview relocationIdentities,
    borrow mut words inverseRelocationRows,
    borrow mut words inverseRelocationOwners,
    borrow mut bytes inverseRelocationIdentities
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(callableRows) == CALLABLE_ROWS);
    assert(-1 < relocationCount);
    assert(relocationCount < MAX_CALLS + 1);
    assert(bufferLength(relocationRows) == RELOCATION_ROWS);
    assert(bufferLength(relocationOwners) == MAX_CALLS);
    assert(bufferLength(relocationIdentities) == RELOCATION_IDENTITY_BYTES);
    assert(bufferLength(inverseRelocationRows) == RELOCATION_ROWS);
    assert(bufferLength(inverseRelocationOwners) == MAX_CALLS);
    assert(bufferLength(inverseRelocationIdentities) == RELOCATION_IDENTITY_BYTES);

    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 2);
    words staged = allocate(staging, RELOCATION_ROWS);
    boolean valid = orderCalls(
      callableCount,
      callableRows,
      relocationCount,
      relocationRows,
      relocationOwners,
      staged
    );
    long published = 0;
    if (valid) {
      bytes ordered = allocateBytes(staging, RELOCATION_IDENTITY_BYTES);
      gather(relocationCount, relocationRows, relocationIdentities, staged, ordered);

      while (published < relocationCount) limit MAX_CALLS {
        long owner = staged[2 * MAX_CALLS + published];
        set(inverseRelocationRows, published, staged[published]);
        set(inverseRelocationRows, MAX_CALLS + published, staged[MAX_CALLS + published]);
        set(inverseRelocationRows, 2 * MAX_CALLS + published, owner);
        set(inverseRelocationOwners, published, owner);
        published += 1;
      }

      long offset = 0;
      while (offset < published * IDENTITY_BYTES) limit RELOCATION_IDENTITY_BYTES {
        setByte(inverseRelocationIdentities, offset, ordered[offset]);
        offset += 1;
      }

      drop(ordered);
    }

    drop(staged);
    drop(staging);
    return new GeneratedInverseRelocationPlan(published, valid);
  }
}
