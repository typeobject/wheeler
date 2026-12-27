//! Rewrites resolved imported nominal ranges and inserts declarations before first use.

module wheeler.compiler.closure.imported_nominal_references;

import wheeler.compiler.closure.imported_callable_stubs;
import wheeler.compiler.closure.imported_nominal_stubs;
import wheeler.compiler.closure.source_aggregate_syntax;

classical class ImportedNominalReferences {
  private const long MAX_AGGREGATES = 4096;
  private const long MAX_CALLS = 256;
  private const long MAX_REFERENCES = 64;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long PROJECTION_ROWS = 49152;
  private const long STAGING_BYTES = 492032;

  /// Reports exact rewritten source, generated declaration, and projection extents.
  public record ImportedNominalReferencePlan(long length, long stubCount, long projectionCount) {}

  /// Reports the exact primitive-carrier source extent.
  public record ImportedNominalCarrierPlan(long length, long referenceCount) {}

  // Merge the two source-ordered runs. A call shifts only the references
  // after its end. The final iteration consumes calls after the last name
  // so a detached or overlapping suffix cannot escape validation.
  private void adjust(
    long length,
    long count,
    borrow mut words refs,
    long callCount,
    borrow mut words calls,
    borrow mut words aggregates,
    borrow mut words starts
  ) {
    long call = 0;
    long shift = 0;
    long end = 0;
    long row = 0;
    while (row < count + 1) limit 65 {
      long start = length;
      if (row < count) {
        start = refs[row];
      }

      while (call < callCount) limit MAX_CALLS {
        long first = calls[call];
        if ((first < start) == false) {
          break;
        }

        long width = calls[MAX_CALLS + call];
        end = importedCallEnd(end, first, width, length);
        shift += importedCallWidth(calls[3 * MAX_CALLS + call]) - width;
        call += 1;
      }

      if (row == count) {
        break;
      }

      long size = refs[MAX_REFERENCES + row];
      assert((start < end) == false);
      assert(0 < size);
      assert(aggregateWindow(start, size, length));
      end = start + size;

      long target = refs[2 * MAX_REFERENCES + row];
      long kind = refs[3 * MAX_REFERENCES + row];
      assert(aggregateWindow(target, 1, MAX_AGGREGATES));
      assert(aggregates[target] == kind);
      if (kind != 1) {
        assert(kind == 4);
      }

      set(starts, row, start + shift);
      row += 1;
    }

    assert(call == callCount);
  }

  // A coordinate computed from call widths is only a candidate. Match the
  // original bytes before using it to splice the rewritten source.
  private void validate(
    borrow byteview authored,
    long base,
    long length,
    borrow byteview rewritten,
    long offset,
    long size,
    long count,
    borrow mut words refs,
    long callCount,
    borrow mut words calls,
    borrow mut words aggregates,
    borrow mut words starts
  ) {
    assert(0 < size);
    assert(size < MAX_SOURCE_BYTES + 1);
    assert(aggregateWindow(offset, size, bufferLength(rewritten)));
    assert(aggregateWindow(0, count, MAX_REFERENCES));
    assert(aggregateWindow(0, callCount, MAX_CALLS));
    assert(bufferLength(refs) == 4 * MAX_REFERENCES);
    assert(bufferLength(calls) == 4 * MAX_CALLS);
    assert(bufferLength(aggregates) == 9 * MAX_AGGREGATES);
    requireImportedNominalNamespace(authored, base, length);
    adjust(length, count, refs, callCount, calls, aggregates, starts);

    long row = 0;
    while (row < count) limit MAX_REFERENCES {
      long width = refs[MAX_REFERENCES + row];
      assert(aggregateWindow(starts[row], width, size));
      long original = base + refs[row];
      long projected = offset + starts[row];
      long index = 0;
      while (index < width) limit MAX_SOURCE_BYTES {
        assert(authored[original + index] == rewritten[projected + index]);
        index += 1;
      }

      row += 1;
    }
  }

  // Both writers preserve exactly the same intervening bytes. The caller
  // chooses the spelling for each replacement and owns the output lifetime.
  private long rewrite(
    borrow byteview source,
    long base,
    long length,
    long count,
    borrow mut words refs,
    borrow mut words starts,
    boolean carriers,
    borrow mut bytes staged
  ) {
    long cursor = 0;
    long end = 0;
    long row = 0;
    while (row < count) limit MAX_REFERENCES {
      long start = starts[row];
      cursor = copyImportedSource(source, base + end, start - end, staged, cursor);
      if (carriers) {
        assert(cursor < MAX_SOURCE_BYTES - 3);
        writeAscii(staged, cursor, "long");
        cursor += 4;
      } else {
        cursor = writeImportedNominalName(refs[2 * MAX_REFERENCES + row], staged, cursor);
      }

      end = start + refs[MAX_REFERENCES + row];
      row += 1;
    }

    return copyImportedSource(source, base + end, length - end, staged, cursor);
  }

  /// Rewrites resolved ranges to temporary signed carriers for the primitive compiler.
  public ImportedNominalCarrierPlan writeImportedNominalCarriers(
    borrow byteview authoredSource,
    long sourceStart,
    long sourceLength,
    borrow byteview callableSource,
    long callableSourceStart,
    long callableSourceLength,
    long referenceCount,
    borrow mut words referenceRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words aggregateRows,
    borrow mut bytes output
  ) {
    assert(bufferLength(output) == MAX_SOURCE_BYTES);
    region staging = new region(/* bytes= */ 33280, /* allocations= */ 2);
    words starts = allocate(staging, MAX_REFERENCES);
    validate(
      authoredSource,
      sourceStart,
      sourceLength,
      callableSource,
      callableSourceStart,
      callableSourceLength,
      referenceCount,
      referenceRows,
      callCount,
      callRows,
      aggregateRows,
      starts
    );

    bytes staged = allocateBytes(staging, MAX_SOURCE_BYTES);
    long cursor = rewrite(
      callableSource,
      callableSourceStart,
      callableSourceLength,
      referenceCount,
      referenceRows,
      starts,
      /* carriers= */ true,
      staged
    );
    cursor = copyImportedSource(staged, 0, cursor, output, 0);
    drop(staged);
    drop(starts);
    drop(staging);
    return new ImportedNominalCarrierPlan(cursor, referenceCount);
  }

  // The declaration fragment must precede the first use. Check the whole
  // insertion before copying even the prefix into the caller's buffer.
  private long insert(
    borrow byteview staged,
    long length,
    borrow byteview declarations,
    long size,
    borrow mut bytes output
  ) {
    assert(size < MAX_SOURCE_BYTES - length + 1);
    long opening = 0;
    while (opening < length) limit MAX_SOURCE_BYTES {
      if (staged[opening] == 123) {
        break;
      }

      opening += 1;
    }

    assert(opening < length);
    long first = opening + 1;
    long cursor = copyImportedSource(staged, 0, first, output, 0);
    cursor = copyImportedSource(declarations, 0, size, output, cursor);
    return copyImportedSource(staged, first, length - first, output, cursor);
  }

  /// Rewrites sorted resolved ranges after callable rewriting and inserts sorted stubs.
  public ImportedNominalReferencePlan writeImportedNominalReferences(
    borrow byteview authoredSource,
    long sourceStart,
    long sourceLength,
    borrow byteview callableSource,
    long callableSourceStart,
    long callableSourceLength,
    long moduleOwner,
    long firstRecordTypeId,
    long firstVariantTypeId,
    long referenceCount,
    borrow mut words referenceRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words aggregateRows,
    borrow mut words projectionRows,
    borrow mut bytes output
  ) {
    assert(bufferLength(projectionRows) == PROJECTION_ROWS);
    assert(bufferLength(output) == MAX_SOURCE_BYTES);
    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 5);
    words starts = allocate(staging, MAX_REFERENCES);
    validate(
      authoredSource,
      sourceStart,
      sourceLength,
      callableSource,
      callableSourceStart,
      callableSourceLength,
      referenceCount,
      referenceRows,
      callCount,
      callRows,
      aggregateRows,
      starts
    );

    bytes staged = allocateBytes(staging, MAX_SOURCE_BYTES);
    long cursor = rewrite(
      callableSource,
      callableSourceStart,
      callableSourceLength,
      referenceCount,
      referenceRows,
      starts,
      /* carriers= */ false,
      staged
    );
    words selected = allocate(staging, MAX_AGGREGATES);
    long row = 0;
    while (row < referenceCount) limit MAX_REFERENCES {
      set(selected, referenceRows[2 * MAX_REFERENCES + row], 1);
      row += 1;
    }

    words projections = allocate(staging, PROJECTION_ROWS);
    bytes declarations = allocateBytes(staging, MAX_SOURCE_BYTES);
    ImportedNominalDeclarationFragment fragment = writeImportedNominalDeclarations(
      moduleOwner,
      firstRecordTypeId,
      firstVariantTypeId,
      selected,
      aggregateRows,
      projections,
      declarations,
      0
    );
    long length = insert(staged, cursor, declarations, fragment.length, output);
    long count = fragment.projectionCount;
    publishImportedProjections(count, projections, projectionRows);

    drop(declarations);
    drop(projections);
    drop(selected);
    drop(staged);
    drop(starts);
    drop(staging);
    return new ImportedNominalReferencePlan(length, count, count);
  }
}
