//! Shares source leases and dependency windows between the two declaration passes.

module wheeler.compiler.closure.declaration_inputs;

import wheeler.compiler.closure.active_source_slots;
import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.plan;

classical class DeclarationInputs {
  private const long MAX_DIRECT_IMPORTS = 64;
  private const long MAX_DECLARATIONS = 256;
  private const long MAX_ROWS = 16384;

  /// Copies exactly one lease into the scanner's private source buffer.
  /// The caller must keep the lease until all source coordinates are final.
  public ActiveSourceHandle stageDeclarationSource(
    borrow byteview archive,
    long module,
    long start,
    borrow mut bytes storage,
    borrow mut words owners,
    borrow mut words generations,
    borrow mut words lengths,
    borrow mut words live,
    borrow mut bytes source
  ) {
    ActiveSourceAcquireResult result = acquireActiveSourceSlot(
      module,
      storage,
      owners,
      generations,
      lengths,
      live
    );
    match (result) {
      case ActiveSourceAcquireResult.Value(ActiveSourceHandle handle) {
        requireMetadata(
          publishActiveSource(
            handle,
            archive,
            start,
            bufferLength(source),
            storage,
            owners,
            generations,
            lengths,
            live
          )
        );
        requireMetadata(
          copyActiveSource(handle, storage, owners, generations, lengths, live, source)
        );
        return handle;
      }
      case ActiveSourceAcquireResult.Full(long owner) {
        requireMetadata(owner < 0);
        return new ActiveSourceHandle(-1, 0, owner);
      }
    }
  }

  /// Both passes index declarations in dependency order. Count only the
  /// public rows of completed local dependencies. External edges have no
  /// local product window and still occupy their original import rank.
  public long countVisibleDeclarations(
    CountedClosurePlan plan,
    long module,
    borrow mut words processed,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words targets,
    borrow mut words firstRows,
    borrow mut words counts,
    borrow mut words visibility,
    borrow mut words edgeCounts
  ) {
    requireMetadata(-1 < module);
    requireMetadata(module < plan.moduleCount);
    requireMetadata(processed[module] == 0);

    long first = firstImports[module];
    long count = directCounts[module];
    requireMetadata(-1 < first);
    requireMetadata(-1 < count);
    requireMetadata(count < MAX_DIRECT_IMPORTS + 1);
    requireMetadata(first < plan.importCount - count + 1);

    long total = 0;
    long rank = 0;
    while (rank < count) limit MAX_DIRECT_IMPORTS {
      long edge = first + rank;
      long dependency = targets[edge];
      long visible = 0;
      if (-1 < dependency) {
        requireMetadata(dependency < plan.moduleCount);
        requireMetadata(processed[dependency] == 1);

        long row = firstRows[dependency];
        long end = row + counts[dependency];
        while (row < end) limit MAX_DECLARATIONS {
          if (visibility[row] == 1) {
            visible += 1;
          }

          row += 1;
        }
      } else {
        requireMetadata(0 - plan.externalCount - 1 < dependency);
      }

      set(edgeCounts, edge, visible);
      total += visible;
      rank += 1;
    }

    return total;
  }

  /// Copy only populated rows after the caller has checked all destination
  /// extents. Taking the scratch column consumes it at its last use.
  public void publishDeclarationColumn(words source, borrow mut words target, long count) {
    long row = 0;
    while (row < count) limit MAX_ROWS {
      set(target, row, source[row]);
      row += 1;
    }

    drop(source);
  }
}
