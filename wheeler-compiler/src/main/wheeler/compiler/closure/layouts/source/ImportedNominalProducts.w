//! Resolves imported nominal names from counted aggregate and string products.

module wheeler.compiler.closure.imported_nominal_products;

import wheeler.compiler.closure.source_nominal_names;

classical class ImportedNominalProducts {
  private const long MAX_AGGREGATES = 4096;
  private const long MAX_MODULES = 512;
  private const long MAX_IMPORTS = 64;
  private const long MAX_STRINGS = 16384;
  private const long MAX_NAME_BYTES = 4096;
  private const long CLOSURE_AGGREGATE_ROWS = 9 * MAX_AGGREGATES;

  /// One dependency rank and aggregate row per public declaration.
  public const long CANDIDATE_ROWS = 2 * MAX_AGGREGATES;
  /// No qualifier selects every direct import that exports this name.
  public const long BARE_NOMINAL = -1;
  /// A self qualifier searches the local declarations, including private ones.
  public const long LOCAL_NOMINAL = -2;

  /// Reports one unique aggregate row or a fail-closed candidate count.
  public record ImportedNominalResolution(long aggregateRow, long candidateCount, boolean valid) {}

  /// Gather only the public named prefix of each direct dependency. The
  /// imports of that dependency never become candidates in this scope.
  public long directNominalCandidates(
    long first,
    long count,
    borrow mut words targets,
    borrow mut words bases,
    borrow mut words named,
    borrow mut words exported,
    borrow mut words candidates
  ) {
    long total = 0;
    long rank = 0;
    while (rank < count) limit MAX_IMPORTS {
      long owner = targets[first + rank];
      long row = bases[owner];
      long end = row + named[owner];
      while (row < end) limit 64 {
        if (exported[row] == 1) {
          assert(total < MAX_AGGREGATES);
          set(candidates, total, rank);
          set(candidates, MAX_AGGREGATES + total, row);
          total += 1;
        }

        row += 1;
      }

      rank += 1;
    }

    return total;
  }

  /// The member front checked punctuation. Compare only the module tokens
  /// before :: so comments around dots cannot change the selected owner.
  public long nominalReferenceRank(
    borrow byteview archive,
    long sourceStart,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long end,
    long owner,
    long firstImport,
    long count,
    borrow mut words targets,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths
  ) {
    if (first + 1 == end) {
      return BARE_NOMINAL;
    }

    long rank = LOCAL_NOMINAL;
    long module = owner;
    long next = 0;
    while (next < count + 1) limit 65 {
      if (
        sameQualifiedModule(
          archive,
          moduleStarts[module],
          moduleLengths[module],
          sourceStart,
          starts,
          lengths,
          first,
          end - 3
        )
      ) {
        return rank;
      }

      if (next == count) {
        break;
      }

      rank = next;
      module = targets[firstImport + next];

      next += 1;
    }

    // An unknown qualifier must never fall back to a bare lookup.
    return -3;
  }

  private long candidateString(
    long row,
    long archiveBytes,
    borrow mut words aggregates,
    borrow mut words bases,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (row < 0) {
      return -1;
    }

    if (MAX_AGGREGATES - 1 < row) {
      return -1;
    }

    long owner = aggregates[MAX_AGGREGATES + row];
    if (owner < 0) {
      return -1;
    }

    if (MAX_MODULES - 1 < owner) {
      return -1;
    }

    long base = bases[owner];
    long local = aggregates[3 * MAX_AGGREGATES + row];
    if (base < 0) {
      return -1;
    }

    if (local < 0) {
      return -1;
    }

    if (MAX_STRINGS - base - 1 < local) {
      return -1;
    }

    long index = base + local;
    long start = starts[index];
    long size = lengths[index];
    if (start < 0) {
      return -1;
    }

    if (size < 1) {
      return -1;
    }

    if (MAX_NAME_BYTES < size) {
      return -1;
    }

    if (archiveBytes - start < size) {
      return -1;
    }

    return index;
  }

  private boolean exactName(
    borrow byteview source,
    long sourceStart,
    long sourceLength,
    borrow byteview artifactArchive,
    long artifactStart,
    long artifactLength
  ) {
    if (sourceLength != artifactLength) {
      return false;
    }

    long offset = 0;
    while (offset < sourceLength) limit MAX_NAME_BYTES {
      if (source[sourceStart + offset] != artifactArchive[artifactStart + offset]) {
        return false;
      }

      offset += 1;
    }

    return true;
  }

  /// Kind zero searches the shared record and variant namespace. A caller
  /// that already knows the constructor kind can select a single kind.
  public ImportedNominalResolution resolveImportedNominalProduct(
    borrow byteview source,
    long sourceStart,
    long sourceLength,
    borrow byteview artifactArchive,
    long dependencyRank,
    long candidateCount,
    borrow mut words candidateRows,
    borrow mut words aggregateRows,
    borrow mut words moduleFirstStrings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    long expectedKind
  ) {
    assert(-1 < sourceStart);
    assert(0 < sourceLength);
    assert(sourceLength < bufferLength(source) - sourceStart + 1);
    assert(LOCAL_NOMINAL < dependencyRank);
    assert(dependencyRank < MAX_IMPORTS);
    assert(-1 < candidateCount);
    assert(candidateCount < MAX_AGGREGATES + 1);
    assert(bufferLength(candidateRows) == CANDIDATE_ROWS);
    assert(bufferLength(aggregateRows) == CLOSURE_AGGREGATE_ROWS);
    assert(bufferLength(moduleFirstStrings) == MAX_MODULES);
    assert(bufferLength(stringStarts) == MAX_STRINGS);
    assert(bufferLength(stringLengths) == MAX_STRINGS);
    assert(-1 < expectedKind);
    assert(expectedKind < 5);

    long selected = -1;
    long matches = 0;
    long candidate = 0;
    while (candidate < candidateCount) limit MAX_AGGREGATES {
      // Check even the rows that the qualifier will skip. A malformed
      // final row invalidates the whole candidate table.
      long rank = candidateRows[candidate];
      long row = candidateRows[MAX_AGGREGATES + candidate];
      candidate += 1;
      if (rank < 0) {
        return new ImportedNominalResolution(-1, 0, false);
      }

      if (MAX_IMPORTS - 1 < rank) {
        return new ImportedNominalResolution(-1, 0, false);
      }

      long name = candidateString(
        row,
        bufferLength(artifactArchive),
        aggregateRows,
        moduleFirstStrings,
        stringStarts,
        stringLengths
      );
      if (name < 0) {
        return new ImportedNominalResolution(-1, 0, false);
      }

      if (dependencyRank != BARE_NOMINAL) {
        if (rank != dependencyRank) {
          continue;
        }
      }

      long kind = aggregateRows[row];
      if (expectedKind == 0) {
        if (kind != 1) {
          if (kind != 4) {
            continue;
          }
        }
      } else {
        if (kind != expectedKind) {
          continue;
        }
      }

      if (
        exactName(
          source,
          sourceStart,
          sourceLength,
          artifactArchive,
          stringStarts[name],
          stringLengths[name]
        )
      ) {
        selected = row;
        matches += 1;
      }
    }

    if (matches != 1) {
      return new ImportedNominalResolution(-1, matches, false);
    }

    return new ImportedNominalResolution(selected, matches, true);
  }
}
