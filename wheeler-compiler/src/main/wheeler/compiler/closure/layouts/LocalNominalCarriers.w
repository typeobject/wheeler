//! Rewrites validated source-local nominal references to temporary signed carriers.

module wheeler.compiler.closure.local_nominal_carriers;

import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.source_identifier_ranges;

classical class LocalNominalCarriers {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_REFERENCES = 512;
  private const long MAX_SOURCE_BYTES = 32768;

  /// Reports compact carrier source and exact old-to-new reference coordinates.
  public record LocalNominalCarrierPlan(long length, long referenceCount, boolean valid) {}

  // Each projection must still name the same reference. An earlier pass
  // may have blanked a constructor, so only check identifier bytes where
  // this pass will actually replace a name.
  private long measure(
    borrow byteview source,
    long length,
    long count,
    borrow mut words refs,
    borrow mut words projections
  ) {
    long result = length;
    long end = 0;
    long row = 0;
    while (row < count) limit MAX_REFERENCES {
      long target = refs[row];
      long start = refs[512 + row];
      long width = refs[1024 + row];
      if (aggregateWindow(target, 1, MAX_AGGREGATES) == false) {
        return -1;
      }

      if (start < end) {
        return -1;
      }

      if (aggregateWindow(start, width, length) == false) {
        return -1;
      }

      if (width < 1) {
        return -1;
      }

      if (MAX_QUALIFIED_NAME_BYTES < width) {
        return -1;
      }

      if (projections[row] != target) {
        return -1;
      }

      if (projections[2048 + row] != start) {
        return -1;
      }

      if (projections[2560 + row] != width) {
        return -1;
      }

      long role = projections[512 + row];
      if (role != 2) {
        if (role != 1) {
          if (role != 3) {
            return -1;
          }
        }

        if (copiedSourceIdentifierValid(source, start, width) == false) {
          return -1;
        }

        result += 4 - width;
      }

      end = start + width;
      row += 1;
    }

    if (MAX_SOURCE_BYTES < result) {
      return -1;
    }

    return result;
  }

  // Leave constructor bytes in the next unchanged run. Only replacements
  // advance the input without copying. The last run includes the source tail.
  private long rewrite(
    borrow byteview source,
    long length,
    long count,
    borrow mut words refs,
    borrow mut words projections,
    borrow mut words offsets,
    borrow mut bytes output
  ) {
    long input = 0;
    long cursor = 0;
    long row = 0;
    while (row < count + 1) limit 513 {
      long end = length;
      if (row < count) {
        end = refs[512 + row];
      }

      while (input < end) limit MAX_SOURCE_BYTES {
        setByte(output, cursor, source[input]);
        input += 1;
        cursor += 1;
      }

      if (row == count) {
        break;
      }

      set(offsets, row, cursor);
      if (projections[512 + row] != 2) {
        writeAscii(output, cursor, "long");
        cursor += 4;
        input += refs[1024 + row];
      }

      row += 1;
    }

    return cursor;
  }

  /// Publishes carrier source only after every sorted identifier range and extent validates.
  public LocalNominalCarrierPlan writeLocalNominalCarriers(
    borrow byteview source,
    long sourceLength,
    long referenceCount,
    borrow mut words referenceRows,
    borrow mut words projectionRows,
    borrow mut words carrierRows,
    borrow mut bytes output
  ) {
    assert(aggregateWindow(0, sourceLength, MAX_SOURCE_BYTES));
    assert(sourceLength < bufferLength(source) + 1);
    assert(aggregateWindow(0, referenceCount, MAX_REFERENCES));
    assert(bufferLength(referenceRows) == 3 * MAX_REFERENCES);
    assert(bufferLength(projectionRows) == 8 * MAX_REFERENCES);
    assert(bufferLength(carrierRows) == 4 * MAX_REFERENCES);
    assert(bufferLength(output) == MAX_SOURCE_BYTES);

    long size = measure(source, sourceLength, referenceCount, referenceRows, projectionRows);
    if (size < 0) {
      return new LocalNominalCarrierPlan(0, referenceCount, false);
    }

    // Only the new offsets need private rows. Copy the three source
    // columns straight from the validated input once both cursors agree.
    region staging = new region(/* bytes= */ 36864, /* allocations= */ 2);
    bytes staged = allocateBytes(staging, MAX_SOURCE_BYTES);
    words offsets = allocate(staging, MAX_REFERENCES);
    long end = rewrite(
      source,
      sourceLength,
      referenceCount,
      referenceRows,
      projectionRows,
      offsets,
      staged
    );
    boolean valid = end == size;
    if (valid) {
      long offset = 0;
      while (offset < size) limit MAX_SOURCE_BYTES {
        setByte(output, offset, staged[offset]);
        offset += 1;
      }

      long row = 0;
      while (row < referenceCount) limit MAX_REFERENCES {
        set(carrierRows, row, referenceRows[row]);
        set(carrierRows, 512 + row, referenceRows[512 + row]);
        set(carrierRows, 1024 + row, referenceRows[1024 + row]);
        set(carrierRows, 1536 + row, offsets[row]);
        set(projectionRows, 3072 + row, offsets[row]);
        row += 1;
      }
    }

    drop(offsets);
    drop(staged);
    drop(staging);
    return new LocalNominalCarrierPlan(size, referenceCount, valid);
  }
}
