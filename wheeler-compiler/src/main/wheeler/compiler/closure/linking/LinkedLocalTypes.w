//! Resolves frame locals to final descriptor IDs before packing the type table.

module wheeler.compiler.closure.linked_local_types;

import wheeler.compiler.closure.frame_local_projections;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class LinkedLocalTypes {
  private const long CLOSURE_AGGREGATE_ROWS = 36864;
  private const long CARRIER_PROJECTION_ROWS = 65536;
  private const long CLOSURE_FUNCTION_ROWS = 49152;
  private const long MAX_ARTIFACTS = 512;
  private const long MAX_MODULES = 512;
  private const long MAX_PROJECTIONS = 16384;
  private const long PROJECTION_ROWS = 49152;

  private long aggregateKind(long code) {
    long tag = code & TYPE_KIND_MASK;
    if (tag == TYPE_RECORD) {
      return 1;
    }

    if (tag == TYPE_ARRAY) {
      return 2;
    }

    if (tag == TYPE_SLICE) {
      return 3;
    }

    if (tag == TYPE_VARIANT) {
      return 4;
    }

    return 0;
  }

  // A bad ID must fail here. Adding it to a tag first could turn it into
  // a valid code of a different kind.
  private long finalType(long tag, long row, borrow mut words ids) {
    long id = ids[row];
    assert(-1 < id);
    assert(id < MAX_AGGREGATES);
    return tag + id;
  }

  /// Find a source type in the declaring module's descriptor namespace.
  public long linkedTypeCode(
    long sourceCode,
    long moduleOwner,
    long aggregateCount,
    borrow mut words closureAggregateRows,
    borrow mut words finalDescriptorRows
  ) {
    long kind = aggregateKind(sourceCode);
    if (kind == 0) {
      assert(0 < sourceCode);
      assert(sourceCode < TYPE_DONE + 1);
      return sourceCode;
    }

    long typeId = sourceCode & TYPE_DESCRIPTOR_MASK;
    long selected = -1;
    long row = 0;
    while (row < aggregateCount) limit MAX_AGGREGATES {
      if (closureAggregateRows[row] == kind) {
        if (closureAggregateRows[4096 + row] == moduleOwner) {
          if (closureAggregateRows[8192 + row] == typeId) {
            assert(selected == -1);
            selected = row;
          }
        }
      }

      row += 1;
    }

    assert(-1 < selected);
    return finalType(sourceCode & TYPE_KIND_MASK, selected, finalDescriptorRows);
  }

  /// Resolve an imported type through its projection before trying local IDs.
  public long linkedProjectedTypeCode(
    long sourceCode,
    long moduleOwner,
    long aggregateCount,
    borrow mut words closureAggregateRows,
    borrow mut words finalDescriptorRows,
    long projectionCount,
    borrow mut words projectionRows
  ) {
    assert(-1 < projectionCount);
    assert(projectionCount < MAX_PROJECTIONS + 1);
    assert(bufferLength(projectionRows) == PROJECTION_ROWS);
    long selected = -1;
    long row = 0;
    while (row < projectionCount) limit MAX_PROJECTIONS {
      if (projectionRows[row] == moduleOwner) {
        if (projectionRows[16384 + row] == sourceCode) {
          assert(selected == -1);
          selected = projectionRows[32768 + row];
          assert(-1 < selected);
          assert(selected < aggregateCount);
        }
      }

      row += 1;
    }

    if (selected < 0) {
      return linkedTypeCode(
        sourceCode,
        moduleOwner,
        aggregateCount,
        closureAggregateRows,
        finalDescriptorRows
      );
    }

    long kind = aggregateKind(sourceCode);
    assert(0 < kind);
    assert(closureAggregateRows[selected] == kind);
    return finalType(sourceCode & TYPE_KIND_MASK, selected, finalDescriptorRows);
  }

  // Check that every carrier names one frame slot. The type walk below
  // checks the reverse relation. Each such slot has one projection and
  // holds a signed value in its source artifact.
  private void requireCarriers(
    long count,
    borrow mut words carriers,
    long functionCount,
    borrow mut words functions
  ) {
    assert(-1 < count);
    assert(count < MAX_PROJECTIONS + 1);
    if (0 < count) {
      assert(bufferLength(carriers) == CARRIER_PROJECTION_ROWS);
    }

    long row = 0;
    while (row < count) limit MAX_PROJECTIONS {
      long owner = carriers[row];
      long function = carriers[16384 + row];
      long local = carriers[32768 + row];
      assert(-1 < owner);
      assert(owner < MAX_MODULES);
      assert(-1 < function);
      assert(function < 64);
      assert(-1 < local);
      assert(local < 256);

      long matches = 0;
      long index = 0;
      while (index < functionCount) limit MAX_CLOSURE_FUNCTIONS {
        if (functions[index] == owner) {
          if (functions[4096 + index] == function) {
            assert(local < functions[36864 + index]);
            matches += 1;
          }
        }

        index += 1;
      }

      assert(matches == 1);
      row += 1;
    }
  }

  private long linkedCarrierTypeCode(
    long sourceCode,
    long owner,
    long function,
    long local,
    long aggregateCount,
    borrow mut words aggregates,
    borrow mut words ids,
    long projectionCount,
    borrow mut words projections,
    long carrierCount,
    borrow mut words carriers
  ) {
    long carrier = scopedFrameLocalProjection(owner, function, local, carrierCount, carriers);
    assert(-2 < carrier);
    if (carrier < 0) {
      return linkedProjectedTypeCode(
        sourceCode,
        owner,
        aggregateCount,
        aggregates,
        ids,
        projectionCount,
        projections
      );
    }

    assert(sourceCode == TYPE_SIGNED);
    long target = carriers[49152 + carrier];
    assert(-1 < target);
    assert(target < aggregateCount);
    if (aggregates[target] == 1) {
      return finalType(TYPE_RECORD, target, ids);
    }

    assert(aggregates[target] == 4);
    return finalType(TYPE_VARIANT, target, ids);
  }

  // Validate the artifact before adding its base to the local byte offset.
  // The result prefix contributes one serialized word and no frame slot.
  private long typeStart(
    long function,
    borrow mut words rows,
    long archiveBytes,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long artifact = rows[12288 + function];
    assert(-1 < artifact);
    assert(artifact < MAX_ARTIFACTS);
    long base = starts[artifact];
    long length = lengths[artifact];
    assert(-1 < base);
    assert(-1 < length);
    assert(length < archiveBytes - base + 1);

    long flags = rows[8192 + function];
    long locals = rows[36864 + function];
    long start = rows[40960 + function];
    long width = rows[45056 + function];
    assert(-1 < flags);
    assert(flags < 16);
    assert(-1 < locals);
    assert(locals < 257);
    assert(width == locals + flags / 4 % 2);
    assert(-1 < start);
    assert(width * 4 < length - start + 1);
    return base + start;
  }

  private long walkTypes(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words starts,
    borrow mut words lengths,
    long functionCount,
    borrow mut words rows,
    long aggregateCount,
    borrow mut words aggregates,
    borrow mut words ids,
    long projectionCount,
    borrow mut words projections,
    long carrierCount,
    borrow mut words carriers,
    borrow mut bytes output,
    boolean publish
  ) {
    long cursor = 0;
    long function = 0;
    while (function < functionCount) limit MAX_CLOSURE_FUNCTIONS {
      long owner = rows[function];
      assert(-1 < owner);
      assert(owner < MAX_MODULES);
      long start = typeStart(function, rows, archiveBytes, starts, lengths);
      long width = rows[45056 + function];
      long prefix = width - rows[36864 + function];
      assert(width < MAX_CLOSURE_LOCAL_TYPES - cursor + 1);

      long index = 0;
      while (index < width) limit 257 {
        long sourceCode = readUnsigned(archive, start + index * 4, 4);
        long code = linkedCarrierTypeCode(
          sourceCode,
          owner,
          rows[4096 + function],
          index - prefix,
          aggregateCount,
          aggregates,
          ids,
          projectionCount,
          projections,
          carrierCount,
          carriers
        );
        storeLinkedType(output, cursor, code, publish);
        cursor += 1;
        index += 1;
      }

      function += 1;
    }

    return cursor;
  }

  /// Check every source and descriptor range before publishing the packed prefix.
  public long emitLinkedLocalTypes(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words artifactStarts,
    borrow mut words artifactLengths,
    long functionCount,
    borrow mut words closureFunctionRows,
    long aggregateCount,
    borrow mut words closureAggregateRows,
    borrow mut words finalDescriptorRows,
    long projectionCount,
    borrow mut words projectionRows,
    long carrierProjectionCount,
    borrow mut words carrierProjectionRows,
    borrow mut bytes outputTypes
  ) {
    assert(-1 < archiveBytes);
    assert(archiveBytes < bufferLength(archive) + 1);
    assert(bufferLength(artifactStarts) == MAX_ARTIFACTS);
    assert(bufferLength(artifactLengths) == MAX_ARTIFACTS);
    assert(-1 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(bufferLength(closureFunctionRows) == CLOSURE_FUNCTION_ROWS);
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(bufferLength(closureAggregateRows) == CLOSURE_AGGREGATE_ROWS);
    assert(bufferLength(finalDescriptorRows) == MAX_AGGREGATES);
    assert(-1 < projectionCount);
    assert(projectionCount < MAX_PROJECTIONS + 1);
    assert(bufferLength(projectionRows) == PROJECTION_ROWS);
    assert(bufferLength(outputTypes) == LINKED_TYPE_BYTES);
    requireCarriers(
      carrierProjectionCount,
      carrierProjectionRows,
      functionCount,
      closureFunctionRows
    );

    long count = 0;
    long pass = 0;
    while (pass < 2) limit 2 {
      count = walkTypes(
        archive,
        archiveBytes,
        artifactStarts,
        artifactLengths,
        functionCount,
        closureFunctionRows,
        aggregateCount,
        closureAggregateRows,
        finalDescriptorRows,
        projectionCount,
        projectionRows,
        carrierProjectionCount,
        carrierProjectionRows,
        outputTypes,
        pass == 1
      );
      pass += 1;
    }

    return count;
  }
}
