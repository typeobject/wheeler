//! Binds each loop header to its callable frame and module constants.

module wheeler.compiler.closure.resolved_loop_products;

import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_scalar_relations;
import wheeler.compiler.closure.source_loop_products;
import wheeler.compiler.closure.source_statement_products;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_identifier_ranges;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class ResolvedLoopProducts {
  private const long LOOPS = 256;
  private const long CONDITIONS = 6 * LOOPS;
  private const long HEADERS = 9 * LOOPS;
  private const long SYMBOLS = 16384;
  private const long STAGING_BYTES = 8 * (3 * MAX_COMPILER_TOKENS + LOOPS + CONDITIONS + HEADERS);

  /// On failure neither table changes. A scan failure has no loop index.
  public record ResolvedLoopProductPlan(
    long conditionCount,
    long loopCount,
    long failureLoop,
    boolean valid
  ) {}

  private record Inputs(long moduleOwner, long loops, long values, long symbols) {}

  private void requireInputs(
    Inputs inputs,
    borrow mut words conditions,
    borrow mut words loops,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words types,
    borrow mut words constants,
    borrow mut words resolved,
    borrow mut words conditionRows,
    borrow mut words loopRows
  ) {
    assert(-1 < inputs.moduleOwner);
    assert(inputs.moduleOwner < 512);
    assert(-1 < inputs.loops);
    assert(inputs.loops < LOOPS + 1);
    assert(bufferLength(conditions) == CONDITIONS);
    assert(bufferLength(loops) == HEADERS);
    assert(-1 < inputs.values);
    assert(inputs.values < LOOP_VALUE_COUNT_LIMIT + 1);
    assert(bufferLength(values) == LOOP_VALUE_ROWS);
    assert(-1 < inputs.symbols);
    assert(inputs.symbols < SYMBOLS + 1);
    assert(bufferLength(owners) == SYMBOLS);
    assert(bufferLength(starts) == SYMBOLS);
    assert(bufferLength(lengths) == SYMBOLS);
    assert(bufferLength(types) == SYMBOLS);
    assert(bufferLength(constants) == SYMBOLS);
    assert(bufferLength(resolved) == SYMBOLS);
    assert(bufferLength(conditionRows) == CONDITIONS);
    assert(bufferLength(loopRows) == HEADERS);
  }

  // The token identifies the limit in the source. Constant names can
  // live in a different archive, so compare the two byte windows here.
  private long limitValue(
    Inputs inputs,
    long row,
    borrow mut words loops,
    borrow utf8 source,
    long tokens,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow byteview names,
    borrow mut words owners,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut words types,
    borrow mut words constants,
    borrow mut words resolved
  ) {
    long start = loops[4 * LOOPS + row];
    long length = loops[5 * LOOPS + row];
    long token = tokenAtStart(start, tokens, starts);
    if (token < 0) {
      return -1;
    }

    if (lengths[token] != length) {
      return -1;
    }

    if (kinds[token] == 2) {
      if (signedNumberValid(source, starts, lengths, token) == false) {
        return -1;
      }

      return parsedSignedNumber(source, starts, lengths, token);
    }

    if (kinds[token] != 1) {
      return -1;
    }

    long selected = -1;
    long symbol = 0;
    while (symbol < inputs.symbols) limit SYMBOLS {
      if (owners[symbol] == inputs.moduleOwner) {
        if (
          matchesSourceIdentifier(
            source,
            start,
            length,
            names,
            offsets[symbol],
            sizes[symbol]
          )
        ) {
          if (-1 < selected) {
            return -1;
          }

          if (types[symbol] != TYPE_SIGNED) {
            return -1;
          }

          if (resolved[symbol] != 1) {
            return -1;
          }

          selected = symbol;
        }
      }

      symbol += 1;
    }

    if (selected < 0) {
      return -1;
    }

    return constants[selected];
  }

  // Use the structural parser's operand boundary. In particular a
  // minus sign by itself or a name with trailing bytes is never a value.
  private LoopScalar operand(
    LoopScope scope,
    long first,
    borrow mut words conditions,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words values
  ) {
    LoopScalar invalid = new LoopScalar(-1, 0, 0);
    long start = conditions[first];
    long size = conditions[first + LOOPS];
    long token = tokenAtStart(start, scope.tokens, starts);
    long end = loopOperandEnd(source, kinds, starts, lengths, token, scope.tokens);
    if (end < 0) {
      return invalid;
    }

    if (starts[end] + lengths[end] - start != size) {
      return invalid;
    }

    if (kinds[token] == 1) {
      return loopScalarAt(scope, token, source, values, starts, lengths);
    }

    long literal = parsedSignedNumber(source, starts, lengths, token);
    return new LoopScalar(TOKEN_LONG, LOOP_LITERAL, literal);
  }

  private boolean bindCondition(
    LoopScope scope,
    long row,
    borrow mut words conditions,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words values,
    borrow mut words output
  ) {
    LoopScalar left = operand(
      scope,
      LOOPS + row,
      conditions,
      source,
      kinds,
      starts,
      lengths,
      values
    );
    if (left.type != TOKEN_LONG) {
      return false;
    }

    LoopScalar right = operand(
      scope,
      3 * LOOPS + row,
      conditions,
      source,
      kinds,
      starts,
      lengths,
      values
    );
    if (right.type != TOKEN_LONG) {
      return false;
    }

    // The reversed header has the single form `0 < local`. Preserve
    // the original ordering even if the local happens to be slot zero.
    long reversed = 0;
    if (left.kind == LOOP_LITERAL) {
      if (left.value != 0) {
        return false;
      }

      if (right.kind != LOOP_LOCAL) {
        return false;
      }

      reversed = 1;
    }

    if (conditions[5 * LOOPS + row] != reversed) {
      return false;
    }

    set(output, row, scope.owner);
    set(output, LOOPS + row, left.kind);
    set(output, 2 * LOOPS + row, left.value);
    set(output, 3 * LOOPS + row, right.kind);
    set(output, 4 * LOOPS + row, right.value);
    set(output, 5 * LOOPS + row, TYPE_SIGNED);
    return true;
  }

  private boolean fits(long value, long capacity) {
    if (value < 0) {
      return false;
    }

    return value < capacity;
  }

  // The source and destination share the layout except for the two
  // cells that held the limit's spelling. The second cell stays zero.
  private long stageHeader(
    long row,
    long count,
    borrow mut words conditions,
    borrow mut words loops,
    borrow mut words used,
    borrow mut words output
  ) {
    long owner = loops[row];
    long parent = loops[LOOPS + row];
    long ordinal = loops[2 * LOOPS + row];
    long condition = loops[3 * LOOPS + row];
    if (fits(owner, 64) == false) {
      return -1;
    }

    if (fits(parent, 1024) == false) {
      return -1;
    }

    if (fits(ordinal, 4096) == false) {
      return -1;
    }

    if (fits(condition, count) == false) {
      return -1;
    }

    if (used[condition] != 0) {
      return -1;
    }

    if (conditions[condition] != owner) {
      return -1;
    }

    long first = loops[6 * LOOPS + row];
    long size = loops[7 * LOOPS + row];
    long depth = loops[8 * LOOPS + row];
    if (fits(first, 4096) == false) {
      return -1;
    }

    if (fits(size, 65) == false) {
      return -1;
    }

    if (4096 - first < size) {
      return -1;
    }

    if (depth < 1) {
      return -1;
    }

    if (4 < depth) {
      return -1;
    }

    set(used, condition, 1);
    set(output, row, owner);
    set(output, LOOPS + row, parent);
    set(output, 2 * LOOPS + row, ordinal);
    set(output, 3 * LOOPS + row, condition);
    set(output, 6 * LOOPS + row, first);
    set(output, 7 * LOOPS + row, size);
    set(output, 8 * LOOPS + row, depth);
    return condition;
  }

  private ResolvedLoopProductPlan collect(
    Inputs inputs,
    borrow utf8 source,
    borrow byteview names,
    borrow mut words conditions,
    borrow mut words loops,
    borrow mut words values,
    borrow mut words owners,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut words types,
    borrow mut words constants,
    borrow mut words resolved,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words used,
    borrow mut words conditionRows,
    borrow mut words loopRows
  ) {
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    if (tokens < 0) {
      return new ResolvedLoopProductPlan(0, 0, -1, false);
    }

    // Each of N loops claims a different condition in the N-row
    // prefix. A successful walk therefore covers every condition once.
    long row = 0;
    while (row < inputs.loops) limit LOOPS {
      long condition = stageHeader(row, inputs.loops, conditions, loops, used, loopRows);
      if (condition < 0) {
        return new ResolvedLoopProductPlan(0, 0, row, false);
      }

      long bound = limitValue(
        inputs,
        row,
        loops,
        source,
        tokens,
        kinds,
        starts,
        lengths,
        names,
        owners,
        offsets,
        sizes,
        types,
        constants,
        resolved
      );
      if (bound < 1) {
        return new ResolvedLoopProductPlan(0, 0, row, false);
      }

      if (MAX_LOOP_LIMIT < bound) {
        return new ResolvedLoopProductPlan(0, 0, row, false);
      }

      set(loopRows, 4 * LOOPS + row, bound);
      LoopScope scope = new LoopScope(
        loops[row],
        loops[2 * LOOPS + row],
        inputs.values,
        tokens
      );
      if (
        bindCondition(
          scope,
          condition,
          conditions,
          source,
          kinds,
          starts,
          lengths,
          values,
          conditionRows
        ) == false
      ) {
        return new ResolvedLoopProductPlan(0, 0, row, false);
      }

      row += 1;
    }

    return new ResolvedLoopProductPlan(row, row, -1, true);
  }

  /// Publish the two source-independent tables together. A bad limit
  /// or operand leaves even the first condition in caller storage intact.
  public ResolvedLoopProductPlan materializeResolvedLoopProducts(
    borrow utf8 source,
    borrow byteview symbolNames,
    long moduleOwner,
    long loopCount,
    borrow mut words sourceConditionRows,
    borrow mut words sourceLoopRows,
    long valueCount,
    borrow mut words valueRows,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words resolvedConditionRows,
    borrow mut words resolvedLoopRows
  ) {
    Inputs inputs = new Inputs(moduleOwner, loopCount, valueCount, symbolCount);
    requireInputs(
      inputs,
      sourceConditionRows,
      sourceLoopRows,
      valueRows,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      resolvedConditionRows,
      resolvedLoopRows
    );

    region scratch = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 6);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words used = allocate(scratch, LOOPS);
    words conditions = allocate(scratch, CONDITIONS);
    words loops = allocate(scratch, HEADERS);
    ResolvedLoopProductPlan plan = collect(
      inputs,
      source,
      symbolNames,
      sourceConditionRows,
      sourceLoopRows,
      valueRows,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      kinds,
      starts,
      lengths,
      used,
      conditions,
      loops
    );
    if (plan.valid) {
      publishStatementRows(conditions, resolvedConditionRows, LOOPS, loopCount);
      publishStatementRows(loops, resolvedLoopRows, LOOPS, loopCount);
    }

    drop(loops);
    drop(conditions);
    drop(used);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(scratch);
    return plan;
  }
}
