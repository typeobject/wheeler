//! Parses canonical YAML package manifests in section order.

module wheeler.compiler.packages.manifest;

import wheeler.compiler.packages.manifest_capability;
import wheeler.compiler.packages.manifest_capability_coordinates;
import wheeler.compiler.packages.manifest_dependency;
import wheeler.compiler.packages.manifest_dependency_coordinates;
import wheeler.compiler.packages.manifest_empty_section;
import wheeler.compiler.packages.manifest_header;
import wheeler.compiler.packages.manifest_kinds;
import wheeler.compiler.packages.manifest_ranges;
import wheeler.compiler.packages.manifest_rows;
import wheeler.compiler.packages.manifest_sections;
import wheeler.compiler.packages.manifest_target_admission;
import wheeler.compiler.packages.manifest_target_coordinates;
import wheeler.compiler.packages.manifest_target_head;
import wheeler.compiler.packages.manifest_target_name;
import wheeler.compiler.packages.manifest_target_tail;
import wheeler.compiler.packages.manifest_tokens;
import wheeler.compiler.packages.semver;

classical class Manifest {
  /// Number of words in one target row.
  public const long TARGET_ROW_WIDTH = 10;
  /// Target-kind column.
  public const long TARGET_KIND = 0;
  /// Target-name start column.
  public const long TARGET_NAME_START = 1;
  /// Target-name length column.
  public const long TARGET_NAME_LENGTH = 2;
  /// Target-root start column.
  public const long TARGET_ROOT_START = 3;
  /// Target-root length column.
  public const long TARGET_ROOT_LENGTH = 4;
  /// Target-module start column, or zero for a nonmodular target.
  public const long TARGET_MODULE_START = 5;
  /// Target-module length column, or zero for a nonmodular target.
  public const long TARGET_MODULE_LENGTH = 6;
  /// First source-selector row column.
  public const long TARGET_SOURCE_OFFSET = 7;
  /// Source-selector count column.
  public const long TARGET_SOURCE_COUNT = 8;
  /// Test-selection Boolean column.
  public const long TARGET_TEST = 9;

  /// Number of words in one source-selector row.
  public const long SOURCE_ROW_WIDTH = 2;
  /// Number of words in one dependency row.
  public const long DEPENDENCY_ROW_WIDTH = 5;
  /// Number of words in one capability row.
  public const long CAPABILITY_ROW_WIDTH = 4;

  /// Defines one quoted source range without copying its bytes.
  public record QuotedRange(long start, long length) {}

  /// Carries scalar ranges and collection counts for one validated manifest.
  public record ManifestModel(
    QuotedRange name,
    QuotedRange version,
    QuotedRange profile,
    long targetCount,
    long sourceCount,
    long dependencyCount,
    long capabilityCount
  ) {}

  /// A malformed section prevents the caller from receiving a model.
  public variant ManifestResult {
    case Value(ManifestModel manifest);
    case Error(long offset);
  }

  private QuotedRange range(borrow mut words starts, borrow mut words lengths, long token) {
    long start = manifestQuotedStart(starts, token);
    long length = manifestQuotedLength(lengths, token);
    return new QuotedRange(start, length);
  }

  // An error offset can be zero. Keep it separate from the next token,
  // which is negative only if this section failed.
  private record CollectionEnd(long next, long rows, long sources, long error) {}

  private long errorOffset(borrow mut words starts, long count, long token) {
    if (token < count) {
      return starts[token];
    }

    return 0;
  }

  private CollectionEnd failure(borrow mut words starts, long count, long token) {
    return new CollectionEnd(-1, 0, 0, errorOffset(starts, count, token));
  }

  // The header occupies sixteen tokens. Each target owns the next run of
  // source selectors, so advance the two row counts together after its tail.
  private CollectionEnd targets(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    borrow mut words targetRows,
    borrow mut words sourceRows
  ) {
    long cursor = 16;
    long targetCount = 0;
    long sourceCount = 0;
    long previous = -1;
    while (targetCount < 512) limit 512 {
      if (cursor == count) {
        break;
      }

      if (dashAt(source, kinds, starts, cursor) == false) {
        break;
      }

      if (manifestTargetRowCapacity(targetRows, targetCount) == false) {
        return failure(starts, count, cursor);
      }

      long tail = manifestTargetAdmissionProduct(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor,
        sourceRows,
        sourceCount
      );
      if (tail < 0) {
        return failure(starts, count, cursor);
      }

      long name = manifestTargetNameToken(cursor);
      if (-1 < previous) {
        if (
          manifestTargetNamesOrdered(source, starts, lengths, previous, name) == false
        ) {
          return failure(starts, count, name);
        }
      }

      long kind = manifestTargetKind(
        source,
        kinds,
        starts,
        lengths,
        manifestTargetKindToken(cursor)
      );
      long root = manifestTargetRootToken(cursor);
      long row = manifestTargetHeadRowProduct(
        starts,
        lengths,
        targetRows,
        targetCount,
        kind,
        name,
        root
      );
      long test = manifestBooleanToken(source, starts, lengths, manifestTargetTestToken(tail));
      long width = manifestTargetSourceCount(cursor, tail);
      if (width == 0) {
        targetCount = manifestNonmodularTargetTailRowProduct(
          targetRows,
          row,
          sourceCount,
          width,
          test
        );
      } else {
        targetCount = manifestModularTargetTailRowProduct(
          starts,
          lengths,
          targetRows,
          row,
          manifestTargetModuleToken(cursor),
          sourceCount,
          width,
          test
        );
      }

      sourceCount += width;
      previous = name;
      cursor = manifestTargetNextToken(tail);
    }

    if (targetCount == 0) {
      return failure(starts, count, count);
    }

    return new CollectionEnd(cursor, targetCount, sourceCount, 0);
  }

  // Dependencies and capabilities both allow an empty bracket pair. In
  // a nonempty list the row parser distinguishes bad syntax from a name
  // that repeats or precedes its predecessor.
  private CollectionEnd entries(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long first,
    borrow mut words rows,
    boolean dependencies
  ) {
    long cursor = first;
    if (count < cursor + 1) {
      return failure(starts, count, count);
    }

    long empty = manifestEmptySectionKind(source, kinds, starts, count, cursor);
    if (empty < 0) {
      return failure(starts, count, cursor);
    }

    if (empty == 1) {
      return new CollectionEnd(cursor + 2, 0, 0, 0);
    }

    long row = 0;
    while (row < 512) limit 512 {
      if (cursor == count) {
        break;
      }

      long next = 0;
      if (dependencies) {
        if (dashAt(source, kinds, starts, cursor) == false) {
          break;
        }

        next = manifestDependencyEntryProduct(
          source,
          kinds,
          starts,
          lengths,
          count,
          cursor,
          rows,
          row
        );
        if (next == 0) {
          return failure(starts, count, manifestDependencyNameToken(cursor));
        }
      } else {
        next = manifestCapabilityEntryProduct(
          source,
          kinds,
          starts,
          lengths,
          count,
          cursor,
          rows,
          row
        );
        if (next == 0) {
          return failure(starts, count, manifestCapabilityNameToken(cursor));
        }
      }

      if (next < 0) {
        return failure(starts, count, cursor);
      }

      row = next;
      if (dependencies) {
        cursor = manifestDependencyNextToken(cursor);
      } else {
        cursor = manifestCapabilityNextToken(cursor);
      }
    }

    if (row == 0) {
      return failure(starts, count, count);
    }

    return new CollectionEnd(cursor, row, 0, 0);
  }

  /// Check each section key at the preceding section's first unread token.
  /// Missing keys at EOF have no token whose source offset we can read.
  public ManifestResult parseManifest(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    borrow mut words targetRows,
    borrow mut words sourceRows,
    borrow mut words dependencyRows,
    borrow mut words capabilityRows
  ) {
    if (manifestHeaderValid(source, kinds, starts, lengths, count) == false) {
      return new ManifestResult.Error(0);
    }

    CollectionEnd selected = targets(
      source,
      kinds,
      starts,
      lengths,
      count,
      targetRows,
      sourceRows
    );
    if (selected.next < 0) {
      return new ManifestResult.Error(selected.error);
    }

    long cursor = selected.next;
    if (
      manifestDependenciesPresent(source, kinds, starts, lengths, count, cursor) == false
    ) {
      return new ManifestResult.Error(errorOffset(starts, count, cursor));
    }

    CollectionEnd required = entries(
      source,
      kinds,
      starts,
      lengths,
      count,
      cursor + 2,
      dependencyRows,
      /* dependencies= */ true
    );
    if (required.next < 0) {
      return new ManifestResult.Error(required.error);
    }

    cursor = required.next;
    if (
      manifestCapabilitiesPresent(source, kinds, starts, lengths, count, cursor) == false
    ) {
      return new ManifestResult.Error(errorOffset(starts, count, cursor));
    }

    CollectionEnd allowed = entries(
      source,
      kinds,
      starts,
      lengths,
      count,
      cursor + 2,
      capabilityRows,
      /* dependencies= */ false
    );
    if (allowed.next < 0) {
      return new ManifestResult.Error(allowed.error);
    }

    if (allowed.next != count) {
      return new ManifestResult.Error(errorOffset(starts, count, allowed.next));
    }

    ManifestModel manifest = new ManifestModel(
      range(starts, lengths, 7),
      range(starts, lengths, 10),
      range(starts, lengths, 13),
      selected.rows,
      selected.sources,
      required.rows,
      allowed.rows
    );
    return new ManifestResult.Value(manifest);
  }
}
