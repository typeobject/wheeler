//! Replaces aggregate expressions with scalar placeholders at the same byte offsets.

module wheeler.compiler.closure.aggregate_expression_projection;

import wheeler.compiler.closure.source_aggregate_syntax;

classical class AggregateExpressionProjection {
  private const long MAX_OPERATIONS = 256;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long OPERATION_ROWS = 8 * MAX_OPERATIONS;

  // Every pair must be disjoint or strictly nested. A crossing would let
  // one placeholder erase another expression's first or last token.
  private void requireRanges(long length, long count, borrow mut words rows) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long start = rows[1280 + row];
      long width = rows[1536 + row];
      assert(0 < width);
      assert(aggregateWindow(start, width, length));

      long end = start + width;
      long prior = 0;
      while (prior < row) limit MAX_OPERATIONS {
        long left = rows[1280 + prior];
        long right = left + rows[1536 + prior];
        if (left == start) {
          assert(right != end);
        }

        if (left < end) {
          if (start < right) {
            if (left < start) {
              assert(end < right + 1);
            }

            if (start < left) {
              assert(right < end + 1);
            }
          }
        }

        prior += 1;
      }

      row += 1;
    }
  }

  private boolean nested(long row, long count, borrow mut words rows) {
    long start = rows[1280 + row];
    long end = start + rows[1536 + row];
    long other = 0;
    while (other < count) limit MAX_OPERATIONS {
      if (other != row) {
        long left = rows[1280 + other];
        if (left < start + 1) {
          if (end < left + rows[1536 + other] + 1) {
            return true;
          }
        }
      }

      other += 1;
    }

    return false;
  }

  /// Copy only after validating the final expression. Preserve line endings
  /// so diagnostics and later call relocations can use the original source.
  public long writeSourceWithoutAggregateExpressions(
    borrow byteview source,
    long sourceStart,
    long sourceLength,
    long operationCount,
    borrow mut words operationRows,
    borrow mut bytes output
  ) {
    assert(aggregateWindow(sourceStart, sourceLength, bufferLength(source)));
    assert(sourceLength < MAX_SOURCE_BYTES + 1);
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(bufferLength(output) == MAX_SOURCE_BYTES);
    requireRanges(sourceLength, operationCount, operationRows);

    long offset = 0;
    while (offset < sourceLength) limit MAX_SOURCE_BYTES {
      setByte(output, offset, source[sourceStart + offset]);
      offset += 1;
    }

    long row = 0;
    while (row < operationCount) limit MAX_OPERATIONS {
      if (nested(row, operationCount, operationRows) == false) {
        long start = operationRows[1280 + row];
        long end = start + operationRows[1536 + row];
        setByte(output, start, 48);
        long blank = start + 1;
        while (blank < end) limit MAX_SOURCE_BYTES {
          if (output[blank] != 10) {
            if (output[blank] != 13) {
              setByte(output, blank, 32);
            }
          }

          blank += 1;
        }
      }

      row += 1;
    }

    return sourceLength;
  }
}
