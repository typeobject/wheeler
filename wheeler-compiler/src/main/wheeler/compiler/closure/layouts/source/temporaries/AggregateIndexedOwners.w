//! Binds array and slice owners to typed values and preceding field results.

module wheeler.compiler.closure.aggregate_indexed_owners;

import wheeler.compiler.closure.aggregate_projection_targets;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;

classical class AggregateIndexedOwners {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CASES = 128;
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_LOCALS = 256;
  private const long MAX_MEMBERS = 256;
  private const long MAX_OPERATIONS = 256;
  private const long MAX_VALUES = 1024;

  /// Reports whether every index or slice acquired a structural descriptor.
  public record AggregateIndexedOwnerPlan(boolean valid) {}

  private boolean structural(long kind) {
    if (kind == 2) {
      return true;
    }

    return kind == 3;
  }

  // Only the complete type before a name can identify its descriptor.
  // The scanner removes comments and whitespace without making a suffix
  // of a longer identifier look like the start of a type.
  private long declaredType(
    borrow utf8 source,
    long tokens,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long name,
    long count,
    borrow mut words aggregates
  ) {
    long token = tokenAtStart(name, tokens, starts);
    if (token < 0) {
      return -2;
    }

    if (token < 3) {
      return -1;
    }

    if (
      punctuation(source, kinds, starts, token - 1, PUNCTUATION_CLOSE_SQUARE) == false
    ) {
      return -1;
    }

    long first = token - 3;
    long kind = 3;
    if (kinds[token - 2] == 2) {
      first -= 1;
      kind = 2;
    }

    if (first < 0) {
      return -2;
    }

    SourceTypeFront type = sourceTypeFront(
      source,
      kinds,
      starts,
      lengths,
      token,
      first,
      false
    );
    if (type.valid == false) {
      return -2;
    }

    if (type.nextToken != token) {
      return -2;
    }

    long start = starts[first];
    long length = starts[token - 1] + lengths[token - 1] - start;
    long selected = aggregateNameRow(
      source,
      start,
      length,
      aggregates,
      MAX_AGGREGATES,
      MAX_AGGREGATES,
      0,
      count
    );
    if (selected < 0) {
      return -2;
    }

    if (aggregates[selected] != kind) {
      return -2;
    }

    return selected;
  }

  private boolean stageValues(
    borrow utf8 source,
    long count,
    borrow mut words values,
    long aggregateCount,
    borrow mut words aggregates,
    borrow mut words structures
  ) {
    // Most modules need no sequence lookup. Keep the token storage out of
    // their working set. Field results use member types in a separate pass.
    long aggregate = 0;
    while (aggregate < aggregateCount) limit MAX_AGGREGATES {
      if (structural(aggregates[aggregate])) {
        break;
      }

      aggregate += 1;
    }

    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (aggregateWindow(values[row], 1, MAX_FUNCTIONS) == false) {
        return false;
      }

      if (aggregateWindow(values[3072 + row], 1, MAX_LOCALS) == false) {
        return false;
      }

      set(structures, row, -1);
      row += 1;
    }

    if (aggregate == aggregateCount) {
      return true;
    }

    if (count == 0) {
      return true;
    }

    region scan = new region(/* bytes= */ 98304, /* allocations= */ 3);
    words kinds = allocate(scan, MAX_COMPILER_TOKENS);
    words starts = allocate(scan, MAX_COMPILER_TOKENS);
    words lengths = allocate(scan, MAX_COMPILER_TOKENS);
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    boolean valid = -1 < tokens;
    row = 0;
    while (row < count) limit MAX_VALUES {
      if (valid == false) {
        break;
      }

      if (0 < values[2048 + row]) {
        long type = declaredType(
          source,
          tokens,
          kinds,
          starts,
          lengths,
          values[1024 + row],
          aggregateCount,
          aggregates
        );
        valid = type != -2;
        set(structures, row, type);
      }

      row += 1;
    }

    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(scan);
    return valid;
  }

  // A local number is meaningful only inside its function. Keep absence
  // distinct from a duplicate so an ambiguous index cannot use a fallback.
  private long localType(
    long function,
    long local,
    long count,
    borrow mut words values,
    borrow mut words structures
  ) {
    if (aggregateWindow(local, 1, MAX_LOCALS) == false) {
      return -2;
    }

    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_VALUES {
      if (values[row] == function) {
        if (values[3072 + row] == local) {
          if (-1 < structures[row]) {
            if (-1 < selected) {
              return -2;
            }

            selected = structures[row];
          }
        }
      }

      row += 1;
    }

    return selected;
  }

  private boolean stageOwners(
    long count,
    borrow mut words operations,
    borrow mut words destinations,
    borrow mut words locals,
    borrow mut words placements,
    long valueCount,
    borrow mut words values,
    borrow mut words structures,
    long aggregateCount,
    borrow mut words aggregates,
    borrow mut words owners,
    borrow mut words slices
  ) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      long kind = operations[row];
      long function = placements[row];
      if (aggregateOperationKind(kind) == false) {
        return false;
      }

      if (aggregateWindow(function, 1, MAX_FUNCTIONS) == false) {
        return false;
      }

      if (kind == 4) {
        long target = localType(function, locals[row], valueCount, values, structures);
        if (target == -2) {
          return false;
        }

        long existing = owners[row];
        if (existing != -1) {
          if (aggregateWindow(existing, 1, aggregateCount) == false) {
            return false;
          }

          if (structural(aggregates[existing]) == false) {
            return false;
          }

          if (-1 < target) {
            if (existing != target) {
              return false;
            }
          }
        } else {
          set(owners, row, target);
        }
      }

      if (kind == 5) {
        long descriptor = localType(
          function,
          destinations[row],
          valueCount,
          values,
          structures
        );
        if (descriptor < 0) {
          return false;
        }

        if (aggregates[descriptor] != 3) {
          return false;
        }

        set(slices, row, descriptor);
      }

      row += 1;
    }

    return true;
  }

  private long producer(
    long index,
    borrow mut words operations,
    borrow mut words destinations,
    borrow mut words locals,
    borrow mut words placements
  ) {
    long selected = -1;
    long row = 0;
    while (row < index) limit MAX_OPERATIONS {
      if (operations[row] == 3) {
        if (placements[row] == placements[index]) {
          if (destinations[row] == locals[index]) {
            if (-1 < selected) {
              return -1;
            }

            selected = row;
          }
        }
      }

      row += 1;
    }

    return selected;
  }

  private boolean stageFields(
    borrow utf8 source,
    long count,
    borrow mut words operations,
    borrow mut words destinations,
    borrow mut words locals,
    borrow mut words placements,
    long aggregateCount,
    borrow mut words aggregates,
    long caseCount,
    borrow mut words cases,
    long memberCount,
    borrow mut words members,
    borrow mut words owners,
    borrow mut words tags
  ) {
    long row = 0;
    while (row < count) limit MAX_OPERATIONS {
      if (operations[row] == 4) {
        if (owners[row] == -1) {
          long field = producer(row, operations, destinations, locals, placements);
          if (field < 0) {
            return false;
          }

          long owner = owners[field];
          if (aggregateWindow(owner, 1, aggregateCount) == false) {
            return false;
          }

          // The index must read the field selected by the preceding GET.
          // Share its owner, relative tag and member checks with emission.
          ProjectionField selected = aggregateProjectionField(
            source,
            field,
            operations,
            owner,
            tags[field],
            aggregates,
            caseCount,
            cases,
            memberCount,
            members
          );
          if (selected.member < 0) {
            return false;
          }

          if (members[1536 + selected.member] != 1) {
            return false;
          }

          long target = members[1792 + selected.member];
          if (aggregateWindow(target, 1, aggregateCount) == false) {
            return false;
          }

          if (aggregates[target] != 2) {
            return false;
          }

          set(owners, row, target);
        }

        set(tags, row, -1);
      }

      row += 1;
    }

    return true;
  }

  /// Publishes indexed structural owners after exact producer and member joins.
  public AggregateIndexedOwnerPlan deriveAggregateIndexedOwners(
    borrow utf8 source,
    long operationCount,
    borrow mut words operationRows,
    borrow mut words destinationLocals,
    borrow mut words ownerLocals,
    borrow mut words placementRows,
    long valueCount,
    borrow mut words valueRows,
    borrow mut words valueStructuralRows,
    long aggregateCount,
    borrow mut words aggregateRows,
    long caseCount,
    borrow mut words caseRows,
    long memberCount,
    borrow mut words memberRows,
    borrow mut words ownerAggregateRows,
    borrow mut words ownerCaseRows,
    borrow mut words sliceDescriptorRows
  ) {
    assert(aggregateWindow(0, operationCount, MAX_OPERATIONS));
    assert(aggregateWindow(0, valueCount, MAX_VALUES));
    assert(aggregateWindow(0, aggregateCount, MAX_AGGREGATES));
    assert(aggregateWindow(0, caseCount, MAX_CASES));
    assert(aggregateWindow(0, memberCount, MAX_MEMBERS));
    assert(bufferLength(operationRows) == 8 * MAX_OPERATIONS);
    assert(bufferLength(destinationLocals) == MAX_OPERATIONS);
    assert(bufferLength(ownerLocals) == MAX_OPERATIONS);
    assert(bufferLength(placementRows) == 3 * MAX_OPERATIONS);
    assert(bufferLength(valueRows) == 7 * MAX_VALUES);
    assert(bufferLength(valueStructuralRows) == MAX_VALUES);
    assert(bufferLength(aggregateRows) == 13 * MAX_AGGREGATES);
    assert(bufferLength(caseRows) == 5 * MAX_CASES);
    assert(bufferLength(memberRows) == 8 * MAX_MEMBERS);
    assert(bufferLength(ownerAggregateRows) == MAX_OPERATIONS);
    assert(bufferLength(ownerCaseRows) == MAX_OPERATIONS);
    assert(bufferLength(sliceDescriptorRows) == MAX_OPERATIONS);

    region staging = new region(/* bytes= */ 14336, /* allocations= */ 4);
    words owners = allocate(staging, MAX_OPERATIONS);
    words tags = allocate(staging, MAX_OPERATIONS);
    words slices = allocate(staging, MAX_OPERATIONS);
    words structures = allocate(staging, MAX_VALUES);
    long row = 0;
    while (row < operationCount) limit MAX_OPERATIONS {
      set(owners, row, ownerAggregateRows[row]);
      set(tags, row, ownerCaseRows[row]);
      set(slices, row, sliceDescriptorRows[row]);
      row += 1;
    }

    boolean valid = stageValues(
      source,
      valueCount,
      valueRows,
      aggregateCount,
      aggregateRows,
      structures
    );
    if (valid) {
      valid = stageOwners(
        operationCount,
        operationRows,
        destinationLocals,
        ownerLocals,
        placementRows,
        valueCount,
        valueRows,
        structures,
        aggregateCount,
        aggregateRows,
        owners,
        slices
      );
    }

    if (valid) {
      valid = stageFields(
        source,
        operationCount,
        operationRows,
        destinationLocals,
        ownerLocals,
        placementRows,
        aggregateCount,
        aggregateRows,
        caseCount,
        caseRows,
        memberCount,
        memberRows,
        owners,
        tags
      );
    }

    if (valid) {
      publishAggregateRows(structures, valueStructuralRows, MAX_VALUES, valueCount);
      publishAggregateRows(slices, sliceDescriptorRows, MAX_OPERATIONS, operationCount);
      publishAggregateRows(tags, ownerCaseRows, MAX_OPERATIONS, operationCount);
      publishAggregateRows(owners, ownerAggregateRows, MAX_OPERATIONS, operationCount);
    } else {
      drop(structures);
      drop(slices);
      drop(tags);
      drop(owners);
    }

    drop(staging);
    return new AggregateIndexedOwnerPlan(valid);
  }
}
