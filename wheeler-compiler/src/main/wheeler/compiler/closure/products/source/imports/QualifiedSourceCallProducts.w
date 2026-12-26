//! Resolves qualified calls from the names and ranks of direct imports.

module wheeler.compiler.closure.qualified_source_call_products;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_products;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class QualifiedSourceCallProducts {
  private const long CALL_ROWS = 1024;
  private const long MAX_CALLABLES = 4096;
  private const long MAX_CALLS = SOURCE_CALL_COUNT_LIMIT;
  private const long MAX_NAME_BYTES = 1048576;
  private const long STAGING_BYTES = (3 * MAX_COMPILER_TOKENS + CALL_ROWS) * 8;

  /// Reports one complete qualified-call table.
  public record QualifiedSourceCallPlan(long callCount, boolean valid) {}

  // Walk whole tokens back from the separator. A byte walk can stop at an
  // uppercase letter and silently resolve the remaining lowercase suffix.
  private long qualifierStart(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long bodyStart
  ) {
    if (token < 3) {
      return -1;
    }

    long end = starts[token] - 2;
    if (punctuationAt(source, kinds, starts, token - 2, PUNCTUATION_COLON) == false) {
      return -1;
    }

    if (starts[token - 2] != end) {
      return -1;
    }

    long segment = token - 3;
    while (-1 < segment) limit MAX_COMPILER_TOKENS {
      if (kinds[segment] != 1) {
        return -1;
      }

      long first = starts[segment];
      if (first < bodyStart) {
        return -1;
      }

      if (MAX_QUALIFIED_NAME_BYTES < end - first) {
        return -1;
      }

      if (first + lengths[segment] != starts[segment + 1]) {
        return -1;
      }

      // The scanner already checked the identifier. Module segments here
      // admit lowercase ASCII, digits after the first byte and underscores.
      long cursor = first;
      while (cursor < starts[segment + 1]) limit MAX_QUALIFIED_NAME_BYTES {
        long scalar = utf8Scalar(source, cursor);
        if (64 < scalar) {
          if (scalar < 91) {
            return -1;
          }
        }

        if (127 < scalar) {
          return -1;
        }

        cursor += 1;
      }

      if (segment == 0) {
        return first;
      }

      long previous = segment - 1;
      if (punctuationAt(source, kinds, starts, previous, PUNCTUATION_DOT) == false) {
        if (punctuationAt(source, kinds, starts, previous, PUNCTUATION_COLON)) {
          return -1;
        }

        if (kinds[previous] == 2) {
          if (starts[previous] + lengths[previous] == first) {
            return -1;
          }
        }

        return first;
      }

      if (starts[previous] + 1 != first) {
        return -1;
      }

      segment -= 2;
    }

    return -1;
  }

  // The qualifier and dependency rank are relative to the import view.
  // Callable names and parameters use absolute rows in the joined table.
  private long selectTarget(
    borrow utf8 source,
    long qualifier,
    long name,
    long length,
    long arity,
    borrow byteview names,
    long first,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words arities,
    borrow byteview modules,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words moduleRanks,
    borrow mut words ranks
  ) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      long target = first + row;
      if (moduleRanks[row] == ranks[row]) {
        if (arities[target] == arity) {
          if (
            sameCallProductName(
              source,
              name,
              length,
              names,
              starts[target],
              lengths[target]
            )
          ) {
            if (
              sameCallProductName(
                source,
                qualifier,
                name - 2 - qualifier,
                modules,
                moduleStarts[row],
                moduleLengths[row]
              )
            ) {
              if (-1 < selected) {
                return -1;
              }

              selected = target;
            }
          }
        }
      }

      row += 1;
    }

    return selected;
  }

  /// Resolve qualified calls against target-aligned module names and direct ranks.
  public QualifiedSourceCallPlan resolveQualifiedSourceCallProducts(
    borrow utf8 source,
    long bodyStart,
    long bodyLength,
    borrow byteview callableNames,
    long firstImportedCallable,
    long importedCallableCount,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableParameterCounts,
    borrow byteview qualifierNames,
    borrow mut words qualifierNameStarts,
    borrow mut words qualifierNameLengths,
    borrow mut words qualifierDependencyRanks,
    borrow mut words importedDependencyRanks,
    borrow mut words callRows
  ) {
    assert(-1 < bodyStart);
    assert(0 < bodyLength);
    assert(bodyLength < bufferLength(source) - bodyStart + 1);
    assert(-1 < firstImportedCallable);
    assert(-1 < importedCallableCount);
    assert(importedCallableCount < MAX_CALLABLES - firstImportedCallable + 1);
    assert(bufferLength(callableNameStarts) == MAX_CALLABLES);
    assert(bufferLength(callableNameLengths) == MAX_CALLABLES);
    assert(bufferLength(callableParameterCounts) == MAX_CALLABLES);
    assert(bufferLength(qualifierNames) == MAX_NAME_BYTES);
    assert(MAX_CALLABLES - 1 < bufferLength(qualifierNameStarts));
    assert(MAX_CALLABLES - 1 < bufferLength(qualifierNameLengths));
    assert(MAX_CALLABLES - 1 < bufferLength(qualifierDependencyRanks));
    assert(MAX_CALLABLES - 1 < bufferLength(importedDependencyRanks));
    assert(bufferLength(callRows) == CALL_ROWS);

    region tokens = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 4);
    words kinds = allocate(tokens, MAX_COMPILER_TOKENS);
    words starts = allocate(tokens, MAX_COMPILER_TOKENS);
    words lengths = allocate(tokens, MAX_COMPILER_TOKENS);
    words staged = allocate(tokens, CALL_ROWS);
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    boolean valid = -1 < count;
    long end = bodyStart + bodyLength;
    long calls = 0;
    long token = 0;
    while (token + 1 < count) limit MAX_COMPILER_TOKENS {
      if (sourceCallKind(source, kinds, starts, token, bodyStart, end) == 2) {
        long first = qualifierStart(source, kinds, starts, lengths, token, bodyStart);
        long arity = sourceCallArity(source, kinds, starts, token + 1, count, end);
        if (first < 0) {
          valid = false;
          break;
        }

        if (arity < 0) {
          valid = false;
          break;
        }

        long target = selectTarget(
          source,
          first,
          starts[token],
          lengths[token],
          arity,
          callableNames,
          firstImportedCallable,
          importedCallableCount,
          callableNameStarts,
          callableNameLengths,
          callableParameterCounts,
          qualifierNames,
          qualifierNameStarts,
          qualifierNameLengths,
          qualifierDependencyRanks,
          importedDependencyRanks
        );
        if (target < 0) {
          valid = false;
          break;
        }

        if (calls == MAX_CALLS) {
          valid = false;
          break;
        }

        stageSourceCall(staged, calls, starts[token], lengths[token], arity, target);
        calls += 1;
      }

      token += 1;
    }

    long published = 0;
    if (valid) {
      while (published < calls) limit MAX_CALLS {
        copySourceCall(staged, published, callRows, published);
        published += 1;
      }
    }

    drop(staged);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(tokens);
    return new QualifiedSourceCallPlan(published, valid);
  }
}
