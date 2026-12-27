//! Maps source ownership effects through planned statement and value coordinates.

module wheeler.compiler.closure.source_ownership_products;

classical class SourceOwnershipProducts {
  private const long EFFECTS = 8192;
  private const long STATEMENTS = 4096;
  private const long VALUES = 1024;
  private const long LOCALS = 256;
  private const long COORDINATE_ROWS = 4 * EFFECTS;
  private const long STAGING_BYTES = COORDINATE_ROWS * 8;

  /// Reports one complete source ownership coordinate product.
  public record SourceOwnershipPlan(long effectCount, boolean valid) {}

  // A drop has no destination and a creation has no source. Both require
  // the exact absent sentinel. Moves, loans and releases have two locals.
  private boolean slots(long kind, long destination, long source) {
    if (kind < 1) {
      return false;
    }

    if (5 < kind) {
      return false;
    }

    if (kind == 4) {
      if (destination != -1) {
        return false;
      }
    } else {
      if (destination < 0) {
        return false;
      }

      if (LOCALS - 1 < destination) {
        return false;
      }
    }

    if (kind == 5) {
      return source == -1;
    }

    if (source < 0) {
      return false;
    }

    return source < LOCALS;
  }

  /// The decoder and identity writer consume the same event columns. A loan
  /// release can name the boundary just past the final instruction.
  public boolean validOwnershipEvent(
    long kind,
    long instruction,
    long limitRow,
    long function,
    long destination,
    long source
  ) {
    if (function < 0) {
      return false;
    }

    if (63 < function) {
      return false;
    }

    if (instruction < 0) {
      return false;
    }

    if (limitRow < instruction) {
      return false;
    }

    if (instruction == limitRow) {
      if (kind != 3) {
        return false;
      }
    }

    return slots(kind, destination, source);
  }

  /// Publish only the four active column prefixes after every join succeeds.
  public void publishOwnershipCoordinates(
    long count,
    borrow mut words staged,
    borrow mut words output
  ) {
    assert(-1 < count);
    assert(count < EFFECTS + 1);
    assert(bufferLength(staged) == COORDINATE_ROWS);
    assert(bufferLength(output) == COORDINATE_ROWS);

    long column = 0;
    while (column < COORDINATE_ROWS) limit 4 {
      long row = 0;
      while (row < count) limit EFFECTS {
        set(output, column + row, staged[column + row]);
        row += 1;
      }

      column += EFFECTS;
    }
  }

  // Keep failed joins distinct from an absent operand. A negative base
  // cannot become a real local by adding a positive offset to it.
  private long physicalSource(long value, long offset, borrow mut words starts) {
    if (value == -1) {
      return -1;
    }

    if (value < 0) {
      return -2;
    }

    if (VALUES - 1 < value) {
      return -2;
    }

    long base = starts[value];
    if (base < 0) {
      return -2;
    }

    if (offset < 0) {
      return -2;
    }

    if (LOCALS - 1 - base < offset) {
      return -2;
    }

    return base + offset;
  }

  private long physicalDestination(long base, long width, long offset) {
    if (base < 0) {
      return -2;
    }

    if (width < 0) {
      return -2;
    }

    if (LOCALS - base < width) {
      return -2;
    }

    if (offset < 0) {
      return offset;
    }

    if (width - 1 < offset) {
      return -2;
    }

    return base + offset;
  }

  private boolean stage(
    long count,
    borrow mut words effects,
    borrow mut words offsets,
    borrow mut words starts,
    borrow mut words widths,
    borrow mut words instructions,
    borrow mut words values,
    borrow mut words staged
  ) {
    long row = 0;
    while (row < count) limit EFFECTS {
      long statement = effects[EFFECTS + row];
      if (statement < 0) {
        return false;
      }

      if (STATEMENTS - 1 < statement) {
        return false;
      }

      long base = instructions[statement];
      long offset = effects[2 * EFFECTS + row];
      if (base < 0) {
        return false;
      }

      if (offset < 0) {
        return false;
      }

      if (32767 - base < offset) {
        return false;
      }

      long destination = physicalDestination(
        starts[statement],
        widths[statement],
        effects[3 * EFFECTS + row]
      );
      long source = physicalSource(effects[4 * EFFECTS + row], offsets[row], values);
      if (!slots(effects[row], destination, source)) {
        return false;
      }

      set(staged, row, statement);
      set(staged, EFFECTS + row, base + offset);
      set(staged, 2 * EFFECTS + row, destination);
      set(staged, 3 * EFFECTS + row, source);
      row += 1;
    }

    return true;
  }

  /// Publishes planned statement, instruction, destination, and source rows atomically.
  public SourceOwnershipPlan materializeSourceOwnershipProducts(
    long effectCount,
    borrow mut words effectRows,
    borrow mut words sourceValueOffsets,
    borrow mut words statementPhysicalStarts,
    borrow mut words statementPhysicalWidths,
    borrow mut words statementInstructionStarts,
    borrow mut words valuePhysicalStarts,
    borrow mut words coordinateRows
  ) {
    assert(-1 < effectCount);
    assert(effectCount < EFFECTS + 1);
    assert(bufferLength(effectRows) == 5 * EFFECTS);
    assert(bufferLength(sourceValueOffsets) == EFFECTS);
    assert(bufferLength(statementPhysicalStarts) == STATEMENTS);
    assert(bufferLength(statementPhysicalWidths) == STATEMENTS);
    assert(bufferLength(statementInstructionStarts) == STATEMENTS);
    assert(bufferLength(valuePhysicalStarts) == VALUES);
    assert(bufferLength(coordinateRows) == COORDINATE_ROWS);

    region staging = new region(STAGING_BYTES, 1);
    words staged = allocate(staging, COORDINATE_ROWS);
    if (
      !stage(
        effectCount,
        effectRows,
        sourceValueOffsets,
        statementPhysicalStarts,
        statementPhysicalWidths,
        statementInstructionStarts,
        valuePhysicalStarts,
        staged
      )
    ) {
      drop(staged);
      drop(staging);
      return new SourceOwnershipPlan(0, false);
    }

    SourceOwnershipPlan result = new SourceOwnershipPlan(effectCount, true);
    publishOwnershipCoordinates(effectCount, staged, coordinateRows);
    drop(staged);
    drop(staging);
    return result;
  }
}
