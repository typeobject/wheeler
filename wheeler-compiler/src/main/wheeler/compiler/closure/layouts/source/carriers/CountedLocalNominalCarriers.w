//! Appends source-local nominal carrier projections to closure coordinates.

module wheeler.compiler.closure.counted_local_nominal_carriers;

import wheeler.compiler.closure.source_aggregate_syntax;

classical class CountedLocalNominalCarriers {
  private const long MAX_AGGREGATES = 4096;
  private const long MAX_CARRIER_PROJECTIONS = 16384;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_LOCALS = 256;
  private const long MAX_LOCAL_AGGREGATES = 64;
  private const long MAX_LOCAL_PROJECTIONS = 512;
  private const long MAX_MODULES = 512;
  private const long SLOTS = MAX_FUNCTIONS * MAX_LOCALS;

  /// Reports the appended projection window and total closure extent.
  public record CountedLocalNominalCarrierPlan(
    long firstProjection,
    long appendedCount,
    long projectionCount,
    boolean valid
  ) {}

  // Only slots in this module can conflict. One byte per frame coordinate
  // lets the old and new rows share a single duplicate check.
  private boolean claim(borrow mut bytes seen, long function, long local) {
    if (aggregateWindow(function, 1, MAX_FUNCTIONS) == false) {
      return false;
    }

    if (aggregateWindow(local, 1, MAX_LOCALS) == false) {
      return false;
    }

    long slot = function * MAX_LOCALS + local;
    if (seen[slot] != 0) {
      return false;
    }

    setByte(seen, slot, 1);
    return true;
  }

  private long measure(
    long owner,
    long count,
    borrow mut words rows,
    long base,
    long width,
    borrow mut words aggregates,
    long prefix,
    borrow mut words carriers,
    borrow mut bytes seen
  ) {
    long previous = 0;
    while (previous < prefix) limit MAX_CARRIER_PROJECTIONS {
      if (carriers[previous] == owner) {
        if (
          claim(seen, carriers[16384 + previous], carriers[32768 + previous]) == false
        ) {
          return -1;
        }
      }

      previous += 1;
    }

    long appended = 0;
    long row = 0;
    while (row < count) limit MAX_LOCAL_PROJECTIONS {
      long role = rows[512 + row];
      if (role < 1) {
        return -1;
      }

      if (3 < role) {
        return -1;
      }

      // Constructors and signatures carry no frame slot. Check the local
      // row of a value before adding the module's closure base.
      if (role == 1) {
        long local = rows[row];
        if (aggregateWindow(local, 1, width) == false) {
          return -1;
        }

        long target = base + local;
        if (aggregates[MAX_AGGREGATES + target] != owner) {
          return -1;
        }

        long kind = aggregates[target];
        if (kind != 1) {
          if (kind != 4) {
            return -1;
          }
        }

        if (claim(seen, rows[1024 + row], rows[1536 + row]) == false) {
          return -1;
        }

        appended += 1;
      }

      row += 1;
    }

    return appended;
  }

  /// Appends exact value-carrier rows only after all local and closure coordinates validate.
  public CountedLocalNominalCarrierPlan appendLocalNominalCarrierProjections(
    long moduleOwner,
    long localProjectionCount,
    borrow mut words localProjectionRows,
    long firstClosureAggregate,
    long moduleAggregateCount,
    long aggregateCount,
    borrow mut words closureAggregateRows,
    long carrierProjectionCount,
    borrow mut words carrierProjectionRows
  ) {
    assert(aggregateWindow(moduleOwner, 1, MAX_MODULES));
    assert(aggregateWindow(0, localProjectionCount, MAX_LOCAL_PROJECTIONS));
    assert(aggregateWindow(0, moduleAggregateCount, MAX_LOCAL_AGGREGATES));
    assert(aggregateWindow(0, aggregateCount, MAX_AGGREGATES));
    assert(aggregateWindow(0, carrierProjectionCount, MAX_CARRIER_PROJECTIONS));
    assert(bufferLength(localProjectionRows) == 8 * MAX_LOCAL_PROJECTIONS);
    assert(bufferLength(closureAggregateRows) == 9 * MAX_AGGREGATES);
    assert(bufferLength(carrierProjectionRows) == 4 * MAX_CARRIER_PROJECTIONS);

    long prefix = carrierProjectionCount;
    long appended = -1;
    if (aggregateWindow(firstClosureAggregate, moduleAggregateCount, aggregateCount)) {
      if (localProjectionCount == 0) {
        return new CountedLocalNominalCarrierPlan(prefix, 0, prefix, true);
      }

      region scratch = new region(/* bytes= */ SLOTS, /* allocations= */ 1);
      bytes seen = allocateBytes(scratch, SLOTS);
      appended = measure(
        moduleOwner,
        localProjectionCount,
        localProjectionRows,
        firstClosureAggregate,
        moduleAggregateCount,
        closureAggregateRows,
        prefix,
        carrierProjectionRows,
        seen
      );
      drop(seen);
      drop(scratch);
    }

    if (aggregateWindow(prefix, appended, MAX_CARRIER_PROJECTIONS) == false) {
      return new CountedLocalNominalCarrierPlan(prefix, 0, prefix, false);
    }

    long output = prefix;
    long row = 0;
    while (row < localProjectionCount) limit MAX_LOCAL_PROJECTIONS {
      if (localProjectionRows[512 + row] == 1) {
        set(carrierProjectionRows, output, moduleOwner);
        set(carrierProjectionRows, 16384 + output, localProjectionRows[1024 + row]);
        set(carrierProjectionRows, 32768 + output, localProjectionRows[1536 + row]);
        set(
          carrierProjectionRows,
          49152 + output,
          firstClosureAggregate + localProjectionRows[row]
        );
        output += 1;
      }

      row += 1;
    }

    return new CountedLocalNominalCarrierPlan(prefix, appended, output, true);
  }
}
