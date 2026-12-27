//! Binds local nominal carrier ranges to primitive frontend coordinates.

module wheeler.compiler.closure.local_nominal_carrier_projections;

import wheeler.compiler.closure.local_nominal_references;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;

classical class LocalNominalCarrierProjections {
  private const long MAX_OPERATIONS = 256;
  private const long MAX_REFERENCES = 512;
  private const long MAX_VALUES = 1024;
  private const long PROJECTION_ROWS = 8 * MAX_REFERENCES;
  private const long STAGING_BYTES = 8 * (PROJECTION_ROWS + 3 * MAX_COMPILER_TOKENS);

  /// Reports value, constructor, and signature carrier extents.
  public record LocalNominalCarrierProjectionPlan(
    long projectionCount,
    long valueCount,
    long constructorCount,
    long signatureCount,
    boolean valid
  ) {}

  private LocalNominalCarrierProjectionPlan rejected() {
    return new LocalNominalCarrierProjectionPlan(0, 0, 0, 0, false);
  }

  // Constructors can nest. Their order of evaluation differs from the
  // reference order, so match both coordinates of the original type name.
  private long constructor(long first, long width, long count, borrow mut words rows) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long kind = rows[row];
      if (kind != 1) {
        if (kind != 2) {
          row += 1;
          continue;
        }
      }

      if (rows[256 + row] == first) {
        if (rows[512 + row] == width) {
          if (-1 < selected) {
            return -2;
          }

          selected = row;
        }
      }

      row += 1;
    }

    return selected;
  }

  private long valueAt(long start, long count, borrow mut words rows) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (rows[1024 + row] == start) {
        if (-1 < selected) {
          return -2;
        }

        if (aggregateWindow(rows[row], 1, 64) == false) {
          return -2;
        }

        if (aggregateWindow(rows[3072 + row], 1, 256) == false) {
          return -2;
        }

        selected = row;
      }

      row += 1;
    }

    return selected;
  }

  private LocalNominalCarrierProjectionPlan bind(
    long tokens,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    borrow mut words refs,
    long valueCount,
    borrow mut words values,
    long operationCount,
    borrow mut words operations,
    borrow mut words rows
  ) {
    long bound = 0;
    long constructors = 0;
    long token = 0;
    long row = 0;
    while (row < count) limit MAX_REFERENCES {
      long target = refs[row];
      if (aggregateWindow(target, 1, 64) == false) {
        return rejected();
      }

      // The scanner skips all legal trivia, including UTF-8 comments.
      // Advancing past each match also rejects repeated and reversed spans.
      long start = refs[512 + row];
      long length = refs[1024 + row];
      token = nominalNameToken(token, tokens, kinds, starts, lengths, start, length);
      if (token < 0) {
        return rejected();
      }

      token += 1;
      long owner = constructor(start, length, operationCount, operations);
      if (owner == -2) {
        return rejected();
      }

      long value = -1;
      if (token < tokens) {
        if (kinds[token] == 1) {
          value = valueAt(starts[token], valueCount, values);
          if (value == -2) {
            return rejected();
          }
        }
      }

      // A result type has no frame slot. A constructor belongs to its
      // operation. Only a declaration name can bind a function and local.
      long role = 3;
      long function = -1;
      long local = -1;
      if (-1 < owner) {
        if (-1 < value) {
          return rejected();
        }

        role = 2;
        constructors += 1;
      } else {
        if (-1 < value) {
          role = 1;
          function = values[value];
          local = values[3072 + value];
          bound += 1;
        }
      }

      set(rows, row, target);
      set(rows, 512 + row, role);
      set(rows, 1024 + row, function);
      set(rows, 1536 + row, local);
      set(rows, 2048 + row, start);
      set(rows, 2560 + row, length);
      set(rows, 3072 + row, -1);
      set(rows, 3584 + row, owner);
      row += 1;
    }

    return new LocalNominalCarrierProjectionPlan(
      count,
      bound,
      constructors,
      count - bound - constructors,
      true
    );
  }

  /// Publishes projections only after every carrier has one unambiguous role.
  public LocalNominalCarrierProjectionPlan publishLocalNominalCarrierProjections(
    borrow utf8 source,
    long referenceCount,
    borrow mut words referenceRows,
    long valueCount,
    borrow mut words valueRows,
    long operationCount,
    borrow mut words operationRows,
    borrow mut words projectionRows
  ) {
    assert(aggregateWindow(0, referenceCount, MAX_REFERENCES));
    assert(aggregateWindow(0, valueCount, MAX_VALUES));
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(bufferLength(referenceRows) == 3 * MAX_REFERENCES);
    assert(bufferLength(valueRows) == 7 * MAX_VALUES);
    assert(bufferLength(operationRows) == 8 * MAX_OPERATIONS);
    assert(bufferLength(projectionRows) == PROJECTION_ROWS);
    if (referenceCount == 0) {
      return new LocalNominalCarrierProjectionPlan(0, 0, 0, 0, true);
    }

    region scratch = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 4);
    words rows = allocate(scratch, PROJECTION_ROWS);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    LocalNominalCarrierProjectionPlan plan = bind(
      tokens,
      kinds,
      starts,
      lengths,
      referenceCount,
      referenceRows,
      valueCount,
      valueRows,
      operationCount,
      operationRows,
      rows
    );
    drop(lengths);
    drop(starts);
    drop(kinds);

    if (plan.valid) {
      publishAggregateRows(rows, projectionRows, MAX_REFERENCES, referenceCount);
    } else {
      drop(rows);
    }

    drop(scratch);
    return plan;
  }
}
