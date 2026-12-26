//! Joins local and imported signatures before source call discovery.

module wheeler.compiler.closure.source_call_target_table;

import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.type_codes;

classical class SourceCallTargetTable {
  private const long TARGETS = 4096;
  private const long NAMES = 1048576;
  private const long PARAMETERS = 16384;
  private const long IDENTITY = 32;

  /// Counts the active prefixes of the combined target table.
  public record SourceCallTargetTablePlan(
    long targetCount,
    long parameterCount,
    long nameBytes,
    boolean valid
  ) {}

  private record Target(
    long start,
    long length,
    long first,
    long count,
    long result,
    long effect
  ) {}

  /// Check the length before subtraction. A negative length from a
  /// damaged column must never enter the range calculation.
  public boolean targetNameValid(long start, long length, long bytes) {
    if (start < 0) {
      return false;
    }

    if (length < 1) {
      return false;
    }

    if (256 < length) {
      return false;
    }

    if (bytes < length) {
      return false;
    }

    return start < bytes - length + 1;
  }

  /// A source window and its destination must both fit the parameter pool.
  public boolean targetParametersValid(long first, long count, long cursor) {
    if (first < 0) {
      return false;
    }

    if (count < 0) {
      return false;
    }

    if (SOURCE_CALL_ARITY_LIMIT < count) {
      return false;
    }

    if (PARAMETERS - count < first) {
      return false;
    }

    if (cursor < 0) {
      return false;
    }

    return cursor < PARAMETERS - count + 1;
  }

  /// Local and imported signatures both contain frame types after loan conversion.
  public boolean targetSignatureValid(
    long result,
    long effect,
    long first,
    long count,
    long cursor,
    borrow mut words types
  ) {
    if (targetParametersValid(first, count, cursor) == false) {
      return false;
    }

    if (result < 0) {
      return false;
    }

    if (TYPE_BOOLEAN < result) {
      return false;
    }

    if (effect != 0) {
      if (effect != 2) {
        return false;
      }
    }

    if (bufferLength(types) - count < first) {
      return false;
    }

    long index = 0;
    while (index < count) limit SOURCE_CALL_ARITY_LIMIT {
      long type = types[first + index];
      if (type < TYPE_SIGNED) {
        return false;
      }

      if (TYPE_DONE < type) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  /// Copy a checked name or identity without disturbing the destination tail.
  public void copyTargetBytes(
    borrow byteview source,
    long first,
    long count,
    borrow mut bytes output,
    long cursor
  ) {
    long index = 0;
    while (index < count) limit 256 {
      setByte(output, cursor + index, source[first + index]);
      index += 1;
    }
  }

  /// Compact one checked signature in declaration order.
  public void copyTargetTypes(
    borrow mut words source,
    long first,
    long count,
    borrow mut words output,
    long cursor
  ) {
    long index = 0;
    while (index < count) limit SOURCE_CALL_ARITY_LIMIT {
      set(output, cursor + index, source[first + index]);
      index += 1;
    }
  }

  // Local targets use separate columns. Imported rows also carry the
  // original callable and dependency rank ahead of those six columns.
  private Target readTarget(
    long row,
    long locals,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words results,
    borrow mut words effects,
    borrow mut words imported
  ) {
    if (row < locals) {
      return new Target(
        starts[row],
        lengths[row],
        first[row],
        counts[row],
        results[row],
        effects[row]
      );
    }

    long index = row - locals;
    return new Target(
      imported[8192 + index],
      imported[12288 + index],
      imported[16384 + index],
      imported[20480 + index],
      imported[24576 + index],
      imported[28672 + index]
    );
  }

  private boolean validTarget(
    Target target,
    long nameBytes,
    long parameterCursor,
    borrow mut words types
  ) {
    if (targetNameValid(target.start, target.length, nameBytes) == false) {
      return false;
    }

    return targetSignatureValid(
      target.result,
      target.effect,
      target.first,
      target.count,
      parameterCursor,
      types
    );
  }

  private void copyTarget(
    Target target,
    long index,
    borrow byteview names,
    borrow mut words types,
    borrow byteview identities,
    long row,
    long nameCursor,
    long parameterCursor,
    borrow mut bytes outputNames,
    borrow mut words outputTypes,
    borrow mut bytes outputIdentities
  ) {
    copyTargetBytes(names, target.start, target.length, outputNames, nameCursor);
    copyTargetTypes(types, target.first, target.count, outputTypes, parameterCursor);
    copyTargetBytes(identities, index * IDENTITY, IDENTITY, outputIdentities, row * IDENTITY);
  }

  // The first pass checks every read and both variable-length output
  // windows. The second pass sees the same inputs through exclusive loans.
  private SourceCallTargetTablePlan join(
    boolean publish,
    long locals,
    borrow byteview names,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words types,
    borrow mut words results,
    borrow mut words effects,
    borrow byteview identities,
    long imports,
    borrow mut words imported,
    borrow mut words importedTypes,
    borrow byteview importedNames,
    borrow byteview importedIdentities,
    borrow mut bytes outputNames,
    borrow mut words outputStarts,
    borrow mut words outputLengths,
    borrow mut words outputFirst,
    borrow mut words outputCounts,
    borrow mut words outputTypes,
    borrow mut words outputResults,
    borrow mut words outputEffects,
    borrow mut bytes outputIdentities,
    borrow mut words dependencies
  ) {
    SourceCallTargetTablePlan invalid = new SourceCallTargetTablePlan(0, 0, 0, false);
    long name = 0;
    long parameter = 0;
    long row = 0;
    while (row < locals + imports) limit TARGETS {
      Target target = readTarget(
        row,
        locals,
        starts,
        lengths,
        first,
        counts,
        results,
        effects,
        imported
      );
      long index = row - locals;
      if (publish) {
        set(outputStarts, row, name);
        set(outputLengths, row, target.length);
        set(outputFirst, row, parameter);
        set(outputCounts, row, target.count);
        set(outputResults, row, target.result);
        set(outputEffects, row, target.effect);

        if (row < locals) {
          copyTarget(
            target,
            row,
            names,
            types,
            identities,
            row,
            name,
            parameter,
            outputNames,
            outputTypes,
            outputIdentities
          );
        } else {
          set(dependencies, index, imported[TARGETS + index]);
          set(dependencies, TARGETS + index, row);
          copyTarget(
            target,
            index,
            importedNames,
            importedTypes,
            importedIdentities,
            row,
            name,
            parameter,
            outputNames,
            outputTypes,
            outputIdentities
          );
        }
      } else {
        if (row < locals) {
          if (validTarget(target, bufferLength(names), parameter, types) == false) {
            return invalid;
          }
        } else {
          long rank = imported[TARGETS + index];
          if (rank < 0) {
            return invalid;
          }

          if (63 < rank) {
            return invalid;
          }

          if (
            validTarget(target, bufferLength(importedNames), parameter, importedTypes) == false
          ) {
            return invalid;
          }
        }
      }

      // At most 4096 names of 256 bytes each fit the 1 MiB name table.
      name += target.length;
      parameter += target.count;
      row += 1;
    }

    return new SourceCallTargetTablePlan(row, parameter, name, true);
  }

  /// Local targets precede imports. No output changes until the last
  /// imported signature fits. An empty import view has no readable cells.
  public SourceCallTargetTablePlan materializeSourceCallTargetTable(
    long localCount,
    borrow byteview localNames,
    borrow mut words localNameStarts,
    borrow mut words localNameLengths,
    borrow mut words localParameterStarts,
    borrow mut words localParameterCounts,
    borrow mut words localParameterTypes,
    borrow mut words localResultTypes,
    borrow mut words localEffects,
    borrow byteview localIdentities,
    long importedCount,
    borrow mut words importedRows,
    borrow mut words importedParameterRows,
    borrow byteview importedNames,
    borrow byteview importedIdentities,
    borrow mut bytes targetNames,
    borrow mut words targetNameStarts,
    borrow mut words targetNameLengths,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words targetResultTypes,
    borrow mut words targetEffects,
    borrow mut bytes targetIdentities,
    borrow mut words dependencyRows
  ) {
    assert(-1 < localCount);
    assert(localCount < 65);
    assert(-1 < importedCount);
    assert(importedCount < TARGETS - localCount + 1);
    assert(bufferLength(localNameStarts) == TARGETS);
    assert(bufferLength(localNameLengths) == TARGETS);
    assert(bufferLength(localParameterStarts) == TARGETS);
    assert(bufferLength(localParameterCounts) == TARGETS);
    assert(bufferLength(localParameterTypes) == PARAMETERS);
    assert(bufferLength(localResultTypes) == TARGETS);
    assert(bufferLength(localEffects) == TARGETS);
    assert(bufferLength(localIdentities) == TARGETS * IDENTITY);
    assert(bufferLength(targetNames) == NAMES);
    assert(bufferLength(targetNameStarts) == TARGETS);
    assert(bufferLength(targetNameLengths) == TARGETS);
    assert(bufferLength(targetParameterStarts) == TARGETS);
    assert(bufferLength(targetParameterCounts) == TARGETS);
    assert(bufferLength(targetParameterTypes) == PARAMETERS);
    assert(bufferLength(targetResultTypes) == TARGETS);
    assert(bufferLength(targetEffects) == TARGETS);
    assert(bufferLength(targetIdentities) == TARGETS * IDENTITY);
    assert(bufferLength(dependencyRows) == 2 * TARGETS);
    if (0 < importedCount) {
      assert(7 * TARGETS + importedCount < bufferLength(importedRows) + 1);
      assert(importedCount * IDENTITY < bufferLength(importedIdentities) + 1);
    }

    long pass = 0;
    SourceCallTargetTablePlan plan = new SourceCallTargetTablePlan(0, 0, 0, false);
    while (pass < 2) limit 2 {
      plan = join(
        pass == 1,
        localCount,
        localNames,
        localNameStarts,
        localNameLengths,
        localParameterStarts,
        localParameterCounts,
        localParameterTypes,
        localResultTypes,
        localEffects,
        localIdentities,
        importedCount,
        importedRows,
        importedParameterRows,
        importedNames,
        importedIdentities,
        targetNames,
        targetNameStarts,
        targetNameLengths,
        targetParameterStarts,
        targetParameterCounts,
        targetParameterTypes,
        targetResultTypes,
        targetEffects,
        targetIdentities,
        dependencyRows
      );
      if (plan.valid == false) {
        return plan;
      }

      pass += 1;
    }

    return plan;
  }
}
