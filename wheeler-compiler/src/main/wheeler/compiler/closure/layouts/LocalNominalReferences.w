//! Indexes source-local nominal type references outside aggregate declarations.

module wheeler.compiler.closure.local_nominal_references;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.tokens;

classical class LocalNominalReferences {
  private const long MAX_AGGREGATES = 64;
  private const long MAX_REFERENCES = 512;
  private const long REFERENCE_ROWS = 3 * MAX_REFERENCES;

  /// Reports local nominal references in canonical source order.
  public record LocalNominalReferencePlan(long referenceCount, boolean valid) {}

  /// Walks a sorted stream of name ranges against semantic tokens. Both
  /// declaration and projection binding require the entire identifier.
  public long nominalNameToken(
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long start,
    long length
  ) {
    if (token < 0) {
      return -1;
    }

    if (MAX_QUALIFIED_NAME_BYTES < length) {
      return -1;
    }

    while (token < count) limit MAX_COMPILER_TOKENS {
      if (starts[token] == start) {
        if (kinds[token] != 1) {
          return -1;
        }

        if (lengths[token] != length) {
          return -1;
        }

        return token;
      }

      if (start < starts[token]) {
        return -1;
      }

      token += 1;
    }

    return -1;
  }

  // SourceAggregateProducts puts the named declarations first. A structural
  // row describes a use of a sequence type, not another declaration to skip.
  private long declarations(
    long size,
    long count,
    borrow mut words rows,
    long tokens,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long named = 0;
    long end = 0;
    long token = 0;
    long row = 0;
    while (row < count) limit MAX_AGGREGATES {
      long kind = rows[row];
      if (kind < 1) {
        return -1;
      }

      if (4 < kind) {
        return -1;
      }

      row += 1;
      if (kind == 2) {
        continue;
      }

      if (kind == 3) {
        continue;
      }

      if (named + 1 != row) {
        return -1;
      }

      long first = rows[512 + named];
      if (first < end) {
        return -1;
      }

      end = rows[768 + named];
      if (size < end) {
        return -1;
      }

      // Match the whole name token before comparing any UTF-8 bytes.
      // A forged start inside a comment or scalar cannot enter name lookup.
      long name = rows[64 + named];
      long length = rows[128 + named];
      if (name < first) {
        return -1;
      }

      token = nominalNameToken(token, tokens, kinds, starts, lengths, name, length);
      if (token < 0) {
        return -1;
      }

      if (end < name + length) {
        return -1;
      }

      token += 1;
      named += 1;
    }

    return named;
  }

  private boolean typePosition(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (kinds[token] != 1) {
      return false;
    }

    if (token + 1 < count) {
      if (kinds[token + 1] == 1) {
        return true;
      }
    }

    if (token == 0) {
      return false;
    }

    return sourceTokenCode(source, starts, lengths, token - 1) == TOKEN_NEW;
  }

  private long stage(
    borrow utf8 source,
    long count,
    borrow mut words aggregates,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words refs
  ) {
    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    if (tokens < 0) {
      return -1;
    }

    long named = declarations(
      bufferLength(source),
      count,
      aggregates,
      tokens,
      kinds,
      starts,
      lengths
    );
    if (named < 1) {
      return named;
    }

    // Both streams advance in source order. Skip each declaration once,
    // including all its fields and case names, before resolving later uses.
    long declaration = 0;
    long references = 0;
    long token = 0;
    while (token < tokens) limit MAX_COMPILER_TOKENS {
      long start = starts[token];
      while (declaration < named) limit MAX_AGGREGATES {
        if (start < aggregates[768 + declaration]) {
          break;
        }

        declaration += 1;
      }

      if (declaration < named) {
        if ((start < aggregates[512 + declaration]) == false) {
          token += 1;
          continue;
        }
      }

      if (typePosition(source, token, tokens, kinds, starts, lengths)) {
        long width = lengths[token];
        long target = aggregateNameRow(
          source,
          start,
          width,
          aggregates,
          MAX_AGGREGATES,
          MAX_AGGREGATES,
          0,
          named
        );
        if (target == -2) {
          return -1;
        }

        if (-1 < target) {
          if (references == MAX_REFERENCES) {
            return -1;
          }

          set(refs, references, target);
          set(refs, MAX_REFERENCES + references, start);
          set(refs, 2 * MAX_REFERENCES + references, width);
          references += 1;
        }
      }

      token += 1;
    }

    return references;
  }

  /// Publishes exact local nominal ranges only after every declaration range validates.
  public LocalNominalReferencePlan materializeLocalNominalReferences(
    borrow utf8 source,
    long aggregateCount,
    borrow mut words aggregateRows,
    borrow mut words referenceRows
  ) {
    assert(aggregateWindow(0, aggregateCount, MAX_AGGREGATES));
    assert(bufferLength(aggregateRows) == 13 * MAX_AGGREGATES);
    assert(bufferLength(referenceRows) == REFERENCE_ROWS);

    region scratch = new region(/* bytes= */ 110592, /* allocations= */ 4);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words refs = allocate(scratch, REFERENCE_ROWS);
    long count = stage(source, aggregateCount, aggregateRows, kinds, starts, lengths, refs);
    boolean valid = -1 < count;
    if (valid) {
      publishAggregateRows(refs, referenceRows, MAX_REFERENCES, count);
    } else {
      drop(refs);
      count = 0;
    }

    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(scratch);
    return new LocalNominalReferencePlan(count, valid);
  }
}
