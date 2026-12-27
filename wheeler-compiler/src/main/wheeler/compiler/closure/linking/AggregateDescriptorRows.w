//! Assigns final aggregate descriptor IDs and resolves stable aggregate references.

module wheeler.compiler.closure.aggregate_descriptor_rows;

import wheeler.compiler.type_codes;

classical class AggregateDescriptorRows {
  private const long CLOSURE_AGGREGATE_ROWS = 36864;
  private const long MAX_AGGREGATES = 4096;
  private const long MAX_MODULES = 512;
  private const long MODULE_IDENTITY_BYTES = 16384;
  private const long RELOCATION_IDENTITY_BYTES = 131072;

  private boolean relocationOwnerMatches(
    borrow byteview relocationIdentities,
    long relocation,
    borrow byteview moduleIdentities,
    long module
  ) {
    long identityByte = 0;
    while (identityByte < 32) limit 32 {
      if (
        relocationIdentities[relocation * 32 + identityByte] != moduleIdentities[module * 32
          + identityByte]
      ) {
        return false;
      }

      identityByte += 1;
    }

    return true;
  }

  // Structural sequences share a descriptor across modules. A local
  // record ID only identifies an element within its declaring module.
  private long element(long row, borrow mut words aggregates, borrow mut words members) {
    long field = aggregates[24576 + row];
    assert(-1 < field);
    assert(field < 16384);
    assert(aggregates[28672 + row] == 1);
    assert(members[field] == row);
    assert(members[16384 + field] == -1);
    return members[49152 + field];
  }

  /// Selects the first descriptor with the same element and extent. Each
  /// owner keeps its local row so references can still use the local ID.
  public long firstSequenceRow(long row, borrow mut words aggregates, borrow mut words members) {
    long kind = aggregates[row];
    assert(1 < kind);
    assert(kind < 4);
    long type = element(row, aggregates, members);
    long cursor = 0;
    while (cursor < row) limit MAX_AGGREGATES {
      long previous = cursor;
      cursor += 1;
      if (aggregates[previous] != kind) {
        continue;
      }

      if (aggregates[32768 + previous] != aggregates[32768 + row]) {
        continue;
      }

      if (element(previous, aggregates, members) != type) {
        continue;
      }

      if (type < TYPE_DONE + 1) {
        return previous;
      }

      // A closure reference already identifies its declaring module.
      // Raw local IDs still need the owner comparison below.
      if (TYPE_SOURCE_METADATA_SCALE - 1 < type) {
        return previous;
      }

      if (aggregates[4096 + previous] == aggregates[4096 + row]) {
        return previous;
      }
    }

    return row;
  }

  /// Publishes per-kind final descriptor IDs in closure aggregate order.
  public void assignFinalAggregateDescriptorRows(
    long aggregateCount,
    borrow mut words closureAggregateRows,
    borrow mut words modulePublished,
    borrow mut words closureMemberRows,
    borrow mut words finalDescriptorRows,
    borrow mut words publishedRows
  ) {
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(bufferLength(closureAggregateRows) == CLOSURE_AGGREGATE_ROWS);
    assert(bufferLength(modulePublished) == MAX_MODULES);
    assert(bufferLength(closureMemberRows) == 65536);
    assert(bufferLength(finalDescriptorRows) == MAX_AGGREGATES);
    assert(bufferLength(publishedRows) == MAX_AGGREGATES);

    region staging = new region(/* bytes= */ 32768, /* allocations= */ 1);
    words stagedRows = allocate(staging, MAX_AGGREGATES);
    long records = 0;
    long arrays = 0;
    long slices = 0;
    long variants = 0;
    long aggregate = 0;
    while (aggregate < aggregateCount) limit MAX_AGGREGATES {
      long kind = closureAggregateRows[aggregate];
      long owner = closureAggregateRows[4096 + aggregate];
      long sourceTypeId = closureAggregateRows[8192 + aggregate];
      assert(0 < kind);
      assert(kind < 5);
      assert(-1 < owner);
      assert(owner < MAX_MODULES);
      assert(modulePublished[owner] == 1);
      assert(-1 < sourceTypeId);
      long previous = 0;
      while (previous < aggregate) limit MAX_AGGREGATES {
        if (closureAggregateRows[4096 + previous] == owner) {
          if (closureAggregateRows[previous] == kind) {
            assert(closureAggregateRows[8192 + previous] != sourceTypeId);
          }
        }

        previous += 1;
      }

      if (kind == 1) {
        set(stagedRows, aggregate, records);
        records += 1;
      }

      if (kind == 2) {
        long array = firstSequenceRow(aggregate, closureAggregateRows, closureMemberRows);
        if (array == aggregate) {
          set(stagedRows, aggregate, arrays);
          arrays += 1;
        } else {
          set(stagedRows, aggregate, stagedRows[array]);
        }
      }

      if (kind == 3) {
        long slice = firstSequenceRow(aggregate, closureAggregateRows, closureMemberRows);
        if (slice == aggregate) {
          set(stagedRows, aggregate, slices);
          slices += 1;
        } else {
          set(stagedRows, aggregate, stagedRows[slice]);
        }
      }

      if (kind == 4) {
        set(stagedRows, aggregate, variants);
        variants += 1;
      }

      aggregate += 1;
    }

    aggregate = 0;
    while (aggregate < aggregateCount) limit MAX_AGGREGATES {
      set(finalDescriptorRows, aggregate, stagedRows[aggregate]);
      set(publishedRows, aggregate, 1);
      aggregate += 1;
    }

    drop(stagedRows);
    drop(staging);
  }

  /// Resolves stable module identity, kind, and source type ID triples to final IDs.
  public void resolveAggregateIdentityDescriptorTargets(
    long relocationCount,
    borrow byteview relocationIdentities,
    borrow mut words relocationKinds,
    borrow mut words relocationTypeIds,
    long aggregateCount,
    borrow mut words closureAggregateRows,
    borrow byteview moduleIdentities,
    borrow mut words finalDescriptorRows,
    borrow mut words targetRows
  ) {
    assert(-1 < relocationCount);
    assert(relocationCount < MAX_AGGREGATES + 1);
    assert(bufferLength(relocationIdentities) == RELOCATION_IDENTITY_BYTES);
    assert(bufferLength(relocationKinds) == MAX_AGGREGATES);
    assert(bufferLength(relocationTypeIds) == MAX_AGGREGATES);
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(bufferLength(closureAggregateRows) == CLOSURE_AGGREGATE_ROWS);
    assert(bufferLength(moduleIdentities) == MODULE_IDENTITY_BYTES);
    assert(bufferLength(finalDescriptorRows) == MAX_AGGREGATES);
    assert(bufferLength(targetRows) == MAX_AGGREGATES);

    region staging = new region(/* bytes= */ 32768, /* allocations= */ 1);
    words stagedTargets = allocate(staging, MAX_AGGREGATES);
    long relocation = 0;
    while (relocation < relocationCount) limit MAX_AGGREGATES {
      long kind = relocationKinds[relocation];
      long typeId = relocationTypeIds[relocation];
      assert(0 < kind);
      assert(kind < 5);
      assert(-1 < typeId);
      long selected = -1;
      long aggregate = 0;
      while (aggregate < aggregateCount) limit MAX_AGGREGATES {
        if (closureAggregateRows[aggregate] == kind) {
          if (closureAggregateRows[8192 + aggregate] == typeId) {
            long owner = closureAggregateRows[4096 + aggregate];
            if (
              relocationOwnerMatches(relocationIdentities, relocation, moduleIdentities, owner)
            ) {
              assert(selected == -1);
              selected = aggregate;
            }
          }
        }

        aggregate += 1;
      }

      assert(-1 < selected);
      set(stagedTargets, relocation, finalDescriptorRows[selected]);
      relocation += 1;
    }

    relocation = 0;
    while (relocation < relocationCount) limit MAX_AGGREGATES {
      set(targetRows, relocation, stagedTargets[relocation]);
      relocation += 1;
    }

    drop(stagedTargets);
    drop(staging);
  }
}
