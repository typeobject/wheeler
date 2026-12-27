//! Orders direct callable dependencies before copying their checked signatures.

module wheeler.compiler.closure.imported_source_call_targets;

import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_target_table;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.source_parameter_modes;
import wheeler.compiler.type_codes;

classical class ImportedSourceCallTargets {
  private const long TARGETS = 4096;
  private const long RANKS = 64;
  private const long IDENTITY = 32;
  private const long PARAMETERS = 16384;
  private const long ORDER_BYTES = 8 * (2 * TARGETS + RANKS);

  /// Counts the complete imported target and parameter view.
  public record ImportedSourceCallTargetPlan(
    long targetCount,
    long parameterCount,
    long nameBytes,
    boolean valid
  ) {}

  /// Source signatures store the loan mode separately. Calls and local
  /// frames need the same type word for each borrowed parameter.
  public long sourceParameterLocalType(long type, long mode) {
    if (sourceParameterModeValid(type, /* compound= */ false, mode) == false) {
      return -1;
    }

    // Source rows name the base type. A frame loan code here would
    // bypass the mode check and turn a value into borrowed storage.
    if (mode == 0) {
      if (type == TYPE_DONE) {
        return type;
      }

      // A closed signature can carry any of the four descriptor kinds.
      // The body index checks the ID against the actual layout rows.
      if (TYPE_RECORD - 1 < type) {
        if (type < TYPE_SLICE + MAX_AGGREGATES) {
          if ((type & TYPE_DESCRIPTOR_MASK) < MAX_AGGREGATES) {
            return type;
          }
        }

        return -1;
      }

      if (type < TYPE_SIGNED) {
        return -1;
      }

      if (TYPE_UTF8 < type) {
        return -1;
      }

      return type;
    }

    // Shared bytes and byteview have the same read-only ABI. Only a
    // mutable bytes loan can become an output destination.
    if (mode == 1) {
      if (type == TYPE_UTF8) {
        return TYPE_UTF8_BORROW;
      }

      return TYPE_BYTE_VIEW;
    }

    if (type == TYPE_REGION) {
      return TYPE_REGION_BORROW;
    }

    if (type == TYPE_WORDS) {
      return TYPE_WORDS_BORROW;
    }

    if (type == TYPE_BYTES) {
      return TYPE_BYTES_BORROW;
    }

    return TYPE_LONG_MAP_BORROW;
  }

  // Reject invalid indices before the first comparison. A bad callable
  // must never become the byte offset of an identity in the sort.
  private ImportedSourceCallTargetPlan measure(
    long count,
    borrow mut words dependencies,
    long nameBytes,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words types,
    borrow mut words modes,
    borrow mut words order,
    borrow mut words ranks
  ) {
    ImportedSourceCallTargetPlan invalid = new ImportedSourceCallTargetPlan(0, 0, 0, false);
    long parameters = 0;
    long names = 0;
    long row = 0;
    while (row < count) limit TARGETS {
      long rank = dependencies[row];
      if (rank < 0) {
        return invalid;
      }

      if (RANKS - 1 < rank) {
        return invalid;
      }

      long callable = dependencies[TARGETS + row];
      if (callable < 0) {
        return invalid;
      }

      if (TARGETS - 1 < callable) {
        return invalid;
      }

      long length = lengths[callable];
      if (targetNameValid(starts[callable], length, nameBytes) == false) {
        return invalid;
      }

      long start = first[callable];
      long arity = arities[callable];
      if (targetParametersValid(start, arity, parameters) == false) {
        return invalid;
      }

      long offset = 0;
      while (offset < arity) limit SOURCE_CALL_ARITY_LIMIT {
        long parameter = start + offset;
        if (sourceParameterLocalType(types[parameter], modes[parameter]) < 0) {
          return invalid;
        }

        offset += 1;
      }

      set(order, row, row);
      set(ranks, rank, ranks[rank] + 1);
      names += length;
      parameters += arity;
      row += 1;
    }

    return new ImportedSourceCallTargetPlan(count, parameters, names, true);
  }

  private long compare(
    long left,
    long right,
    borrow mut words dependencies,
    borrow byteview identities
  ) {
    long a = dependencies[TARGETS + left] * IDENTITY;
    long b = dependencies[TARGETS + right] * IDENTITY;
    long index = 0;
    while (index < IDENTITY) limit IDENTITY {
      long difference = identities[a + index] - identities[b + index];
      if (difference != 0) {
        return difference;
      }

      index += 1;
    }

    return 0;
  }

  // Merge by identity alone. Two equal keys must meet at a merge even
  // when the corresponding products came from different imports.
  private boolean merge(
    long start,
    long middle,
    long end,
    borrow mut words dependencies,
    borrow byteview identities,
    borrow mut words order,
    borrow mut words work
  ) {
    long left = start;
    long right = middle;
    long row = start;
    while (row < end) limit TARGETS {
      boolean takeLeft = end == right;
      if (left < middle) {
        if (right < end) {
          long difference = compare(order[left], order[right], dependencies, identities);
          if (difference == 0) {
            return false;
          }

          takeLeft = difference < 0;
        }
      }

      if (takeLeft) {
        set(work, row, order[left]);
        left += 1;
      } else {
        set(work, row, order[right]);
        right += 1;
      }

      row += 1;
    }

    row = start;
    while (row < end) limit TARGETS {
      set(order, row, work[row]);
      row += 1;
    }

    return true;
  }

  private boolean rankTargets(
    long count,
    borrow mut words dependencies,
    borrow byteview identities,
    borrow mut words order,
    borrow mut words work,
    borrow mut words ranks
  ) {
    long width = 1;
    while (width < count) limit 12 {
      long start = 0;
      while (start + width < count) limit TARGETS {
        long end = start + width * 2;
        if (count < end) {
          end = count;
        }

        if (
          merge(start, start + width, end, dependencies, identities, order, work) == false
        ) {
          return false;
        }

        start = end;
      }

      width += width;
    }

    // Reserve a contiguous run for each header rank. Inserting into each
    // run in identity order preserves the secondary key without a second sort.
    long rank = 0;
    long cursor = 0;
    while (rank < RANKS) limit RANKS {
      long size = ranks[rank];
      set(ranks, rank, cursor);
      cursor += size;
      rank += 1;
    }

    long row = 0;
    while (row < count) limit TARGETS {
      long product = order[row];
      long owner = dependencies[product];
      set(work, ranks[owner], product);
      set(ranks, owner, ranks[owner] + 1);
      row += 1;
    }

    return true;
  }

  private void publish(
    long count,
    borrow mut words order,
    borrow mut words dependencies,
    borrow byteview names,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words results,
    borrow mut words effects,
    borrow mut words types,
    borrow mut words modes,
    borrow byteview identities,
    borrow mut words targets,
    borrow mut words parameters,
    borrow mut bytes outputNames,
    borrow mut bytes outputIdentities
  ) {
    long name = 0;
    long parameter = 0;
    long row = 0;
    while (row < count) limit TARGETS {
      long product = order[row];
      long callable = dependencies[TARGETS + product];
      long length = lengths[callable];
      long arity = arities[callable];
      set(targets, row, callable);
      set(targets, TARGETS + row, dependencies[product]);
      set(targets, 8192 + row, name);
      set(targets, 12288 + row, length);
      set(targets, 16384 + row, parameter);
      set(targets, 20480 + row, arity);
      set(targets, 24576 + row, results[callable]);
      set(targets, 28672 + row, effects[callable]);

      copyTargetBytes(names, starts[callable], length, outputNames, name);
      copyTargetBytes(
        identities,
        callable * IDENTITY,
        IDENTITY,
        outputIdentities,
        row * IDENTITY
      );
      name += length;

      long offset = 0;
      while (offset < arity) limit SOURCE_CALL_ARITY_LIMIT {
        long source = first[callable] + offset;
        long mode = modes[source];
        set(parameters, parameter, sourceParameterLocalType(types[source], mode));
        set(parameters, PARAMETERS + parameter, mode);
        parameter += 1;
        offset += 1;
      }

      row += 1;
    }
  }

  /// Validate all dependency rows and signature windows before writing
  /// the first name. Only row numbers and rank cursors need scratch space.
  public ImportedSourceCallTargetPlan materializeImportedSourceCallTargets(
    long dependencyCount,
    borrow mut words dependencyRows,
    borrow byteview callableNames,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableFirstParameters,
    borrow mut words callableParameterCounts,
    borrow mut words callableResultTypes,
    borrow mut words callableEffects,
    borrow mut words parameterTypes,
    borrow mut words parameterModes,
    borrow byteview callableIdentities,
    borrow mut words targetRows,
    borrow mut words targetParameterRows,
    borrow mut bytes targetNames,
    borrow mut bytes targetIdentities
  ) {
    assert(-1 < dependencyCount);
    assert(dependencyCount < TARGETS + 1);
    assert(bufferLength(dependencyRows) == 2 * TARGETS);
    assert(bufferLength(callableNameStarts) == TARGETS);
    assert(bufferLength(callableNameLengths) == TARGETS);
    assert(bufferLength(callableFirstParameters) == TARGETS);
    assert(bufferLength(callableParameterCounts) == TARGETS);
    assert(bufferLength(callableResultTypes) == TARGETS);
    assert(bufferLength(callableEffects) == TARGETS);
    assert(bufferLength(parameterTypes) == PARAMETERS);
    assert(bufferLength(parameterModes) == PARAMETERS);
    assert(bufferLength(callableIdentities) == IDENTITY * TARGETS);
    assert(bufferLength(targetRows) == 8 * TARGETS);
    assert(bufferLength(targetParameterRows) == 2 * PARAMETERS);
    assert(bufferLength(targetNames) == 256 * TARGETS);
    assert(bufferLength(targetIdentities) == IDENTITY * TARGETS);

    region arena = new region(/* bytes= */ ORDER_BYTES, /* allocations= */ 3);
    words order = allocate(arena, TARGETS);
    words work = allocate(arena, TARGETS);
    words ranks = allocate(arena, RANKS);
    ImportedSourceCallTargetPlan plan = measure(
      dependencyCount,
      dependencyRows,
      bufferLength(callableNames),
      callableNameStarts,
      callableNameLengths,
      callableFirstParameters,
      callableParameterCounts,
      parameterTypes,
      parameterModes,
      order,
      ranks
    );
    if (plan.valid) {
      if (
        rankTargets(dependencyCount, dependencyRows, callableIdentities, order, work, ranks)
      ) {
        publish(
          dependencyCount,
          work,
          dependencyRows,
          callableNames,
          callableNameStarts,
          callableNameLengths,
          callableFirstParameters,
          callableParameterCounts,
          callableResultTypes,
          callableEffects,
          parameterTypes,
          parameterModes,
          callableIdentities,
          targetRows,
          targetParameterRows,
          targetNames,
          targetIdentities
        );
      } else {
        plan = new ImportedSourceCallTargetPlan(0, 0, 0, false);
      }
    }

    drop(ranks);
    drop(work);
    drop(order);
    drop(arena);
    return plan;
  }
}
