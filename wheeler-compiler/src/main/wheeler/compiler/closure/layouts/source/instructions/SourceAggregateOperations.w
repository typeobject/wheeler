//! Indexes constructors and projections in evaluation order.

module wheeler.compiler.closure.source_aggregate_operations;

import wheeler.compiler.closure.source_aggregate_layouts;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceAggregateOperations {
  private const long MAX_OPERATIONS = 256;
  private const long MAX_ARGUMENTS = 1024;
  private const long OPERATION_ROWS = 8 * MAX_OPERATIONS;
  private const long ARGUMENT_ROWS = 4 * MAX_ARGUMENTS;
  private const long PENDING_ROWS = 2 * MAX_OPERATIONS;
  private const long SCRATCH_BYTES = 8 * (
    4 * MAX_COMPILER_TOKENS + OPERATION_ROWS + ARGUMENT_ROWS + PENDING_ROWS
  );

  /// Counts describe the staged prefix. Only a valid plan publishes rows.
  public record SourceAggregateOperationPlan(
    long operationCount,
    long argumentCount,
    boolean valid
  ) {}

  // Owner and selector spans use source bytes. The argument walk needs
  // token indices so it can skip nested groups without rescanning text.
  private record Operation(
    long kind,
    long owner,
    long ownerLength,
    long selector,
    long selectorLength,
    long start,
    long open
  ) {}

  private Operation absent(long kind) {
    return new Operation(kind, 0, 0, -1, 0, 0, -1);
  }

  private long closing(long scalar) {
    if (scalar == PUNCTUATION_OPEN_PAREN) {
      return PUNCTUATION_CLOSE_PAREN;
    }

    if (scalar == PUNCTUATION_OPEN_SQUARE) {
      return PUNCTUATION_CLOSE_SQUARE;
    }

    if (scalar == PUNCTUATION_OPEN_BRACE) {
      return PUNCTUATION_CLOSE_BRACE;
    }

    return 0;
  }

  // An unmatched opener points to its parent. Once it closes, replace
  // that link with the matching token. This one table serves both walks.
  private boolean pairGroups(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long count,
    borrow mut words pairs
  ) {
    long top = -1;
    long token = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      if (kinds[token] == 3) {
        long scalar = utf8Scalar(source, starts[token]);
        if (0 < closing(scalar)) {
          set(pairs, token, top);
          top = token;
        } else {
          boolean end = scalar == PUNCTUATION_CLOSE_PAREN;
          if (scalar == PUNCTUATION_CLOSE_SQUARE) {
            end = true;
          }

          if (scalar == PUNCTUATION_CLOSE_BRACE) {
            end = true;
          }

          if (end) {
            if (top < 0) {
              return false;
            }

            if (closing(utf8Scalar(source, starts[top])) != scalar) {
              return false;
            }

            long open = top;
            top = pairs[open];
            set(pairs, open, token);
            set(pairs, token, open);
          }
        }
      }

      token += 1;
    }

    return top == -1;
  }

  private long stageArguments(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words pairs,
    long open,
    long close,
    long owner,
    long first,
    borrow mut words arguments
  ) {
    long start = open + 1;
    if (start == close) {
      return first;
    }

    long row = first;
    long token = start;
    while (token < close + 1) limit MAX_COMPILER_TOKENS {
      if (token < pairs[token]) {
        token = pairs[token] + 1;
        continue;
      }

      boolean end = token == close;
      if (punctuationAt(source, kinds, starts, token, PUNCTUATION_COMMA)) {
        end = true;
      }

      if (end) {
        if (token == start) {
          return -1;
        }

        if (row == MAX_ARGUMENTS) {
          return -1;
        }

        set(arguments, row, owner);
        set(arguments, 1024 + row, row - first);
        set(arguments, 2048 + row, starts[start]);
        set(arguments, 3072 + row, starts[token] - starts[start]);
        row += 1;
        start = token + 1;
      }

      token += 1;
    }

    return row;
  }

  // A selector belongs to the constructor when followed by its argument
  // list. Square brackets on the type are part of the owner spelling.
  private long constructorOpen(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words pairs,
    long count,
    long token
  ) {
    long word = sourceTokenCode(source, starts, lengths, token);
    long open = token + 1;
    if (word == TOKEN_SLICE) {
      if (open < count) {
        if (punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_PAREN)) {
          return open;
        }
      }

      return 0;
    }

    if (word != TOKEN_NEW) {
      return 0;
    }

    if (count < token + 3) {
      return -1;
    }

    if (kinds[open] != 1) {
      return -1;
    }

    // The storage lowerer owns region allocation.
    if (sourceTokenCode(source, starts, lengths, open) == TOKEN_REGION) {
      return 0;
    }

    open += 1;
    if (punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_SQUARE)) {
      open = pairs[open] + 1;
    } else {
      if (punctuationAt(source, kinds, starts, open, PUNCTUATION_DOT)) {
        if (count < open + 3) {
          return -1;
        }

        if (kinds[open + 1] != 1) {
          return -1;
        }

        open += 2;
      }
    }

    if (open < count) {
      if (punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_PAREN)) {
        return open;
      }
    }

    return -1;
  }

  private Operation constructor(
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long open
  ) {
    long start = starts[first];
    if (first + 1 == open) {
      return new Operation(5, start, lengths[first], -1, 0, start, open);
    }

    long owner = starts[first + 1];
    long last = open - 1;
    if (first + 1 < last) {
      if (kinds[last] == 1) {
        return new Operation(
          2,
          owner,
          lengths[first + 1],
          starts[last],
          lengths[last],
          start,
          open
        );
      }
    }

    long length = starts[last] + lengths[last] - owner;
    return new Operation(1, owner, length, -1, 0, start, open);
  }

  // A completed expression can itself own the next projection. Compare
  // token ends rather than the next opener so trivia does not break a chain.
  private long ownerStart(
    long last,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    borrow mut words rows
  ) {
    if (last < 0) {
      return -1;
    }

    long end = starts[last] + lengths[last];
    long row = count;
    while (0 < row) limit MAX_OPERATIONS {
      row -= 1;
      long start = rows[1280 + row];
      long priorEnd = start + rows[1536 + row];
      if (priorEnd == end) {
        return start;
      }

      if (priorEnd < end) {
        break;
      }
    }

    if (kinds[last] == 1) {
      return starts[last];
    }

    return -1;
  }

  private Operation indexAt(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long open,
    long close,
    long row,
    borrow mut words rows
  ) {
    if (open == 0) {
      return absent(-1);
    }

    // A fixed array declaration or constructor ends its type here.
    if (close + 1 < count) {
      if (kinds[close + 1] == 1) {
        return absent(0);
      }

      if (punctuationAt(source, kinds, starts, close + 1, PUNCTUATION_OPEN_PAREN)) {
        return absent(0);
      }
    }

    long last = open - 1;
    long owner = ownerStart(last, kinds, starts, lengths, row, rows);
    if (owner < 0) {
      return absent(-1);
    }

    if (open + 1 == close) {
      return absent(-1);
    }

    long length = starts[last] + lengths[last] - owner;
    long index = starts[open + 1];
    return new Operation(4, owner, length, index, starts[close] - index, owner, open);
  }

  private Operation fieldAt(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long token,
    long row,
    borrow mut words rows
  ) {
    if (token < 2) {
      return absent(0);
    }

    if (punctuationAt(source, kinds, starts, token - 1, PUNCTUATION_DOT) == false) {
      return absent(0);
    }

    if (token + 1 < count) {
      if (punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_PAREN)) {
        return absent(0);
      }
    }

    long last = token - 2;
    long owner = ownerStart(last, kinds, starts, lengths, row, rows);
    if (owner < 0) {
      return absent(-1);
    }

    long length = starts[last] + lengths[last] - owner;
    return new Operation(3, owner, length, starts[token], lengths[token], owner, -1);
  }

  private long stage(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words pairs,
    long token,
    Operation operation,
    long row,
    long first,
    borrow mut words rows,
    borrow mut words arguments
  ) {
    long end = starts[token] + lengths[token];
    set(rows, row, operation.kind);
    set(rows, 256 + row, operation.owner);
    set(rows, 512 + row, operation.ownerLength);
    set(rows, 768 + row, operation.selector);
    set(rows, 1024 + row, operation.selectorLength);
    set(rows, 1280 + row, operation.start);
    set(rows, 1536 + row, end - operation.start);
    set(rows, 1792 + row, first);

    if (operation.open < 0) {
      return first;
    }

    long next = stageArguments(
      source,
      kinds,
      starts,
      pairs,
      operation.open,
      token,
      row,
      first,
      arguments
    );
    if (operation.kind == 4) {
      if (next != first + 1) {
        return -1;
      }
    }

    return next;
  }

  private SourceAggregateOperationPlan operations(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long token,
    borrow mut words pairs,
    borrow mut words pending,
    borrow mut words rows,
    borrow mut words arguments
  ) {
    long depth = 0;
    long row = 0;
    long argument = 0;
    while (token < count) limit MAX_COMPILER_TOKENS {
      Operation operation = absent(0);
      if (kinds[token] == 1) {
        long open = constructorOpen(source, kinds, starts, lengths, pairs, count, token);
        if (open < 0) {
          return new SourceAggregateOperationPlan(row, argument, false);
        }

        if (0 < open) {
          if (depth == MAX_OPERATIONS) {
            return new SourceAggregateOperationPlan(row, argument, false);
          }

          set(pending, depth, token);
          set(pending, 256 + depth, open);
          depth += 1;
        } else {
          operation = fieldAt(source, kinds, starts, lengths, count, token, row, rows);
        }
      } else {
        if (punctuationAt(source, kinds, starts, token, PUNCTUATION_CLOSE_SQUARE)) {
          operation = indexAt(
            source,
            kinds,
            starts,
            lengths,
            count,
            pairs[token],
            token,
            row,
            rows
          );
        } else {
          if (0 < depth) {
            long top = pending[256 + depth - 1];
            if (token == pairs[top]) {
              depth -= 1;
              operation = constructor(kinds, starts, lengths, pending[depth], top);
            }
          }
        }
      }

      // Closing order is evaluation order. Assign the final row here so
      // nested argument owners never need a second permutation or a sort.
      if (operation.kind < 0) {
        return new SourceAggregateOperationPlan(row, argument, false);
      }

      if (0 < operation.kind) {
        if (row == MAX_OPERATIONS) {
          return new SourceAggregateOperationPlan(row, argument, false);
        }

        long next = stage(
          source,
          kinds,
          starts,
          lengths,
          pairs,
          token,
          operation,
          row,
          argument,
          rows,
          arguments
        );
        row += 1;
        if (next < 0) {
          return new SourceAggregateOperationPlan(row, argument, false);
        }

        argument = next;
      }

      token += 1;
    }

    return new SourceAggregateOperationPlan(row, argument, depth == 0);
  }

  /// Publishes only the active columns after every group and argument closes.
  public SourceAggregateOperationPlan materializeSourceAggregateOperations(
    borrow utf8 source,
    borrow mut words operationRows,
    borrow mut words argumentRows
  ) {
    assert(bufferLength(operationRows) == OPERATION_ROWS);
    assert(bufferLength(argumentRows) == ARGUMENT_ROWS);

    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 7);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words pairs = allocate(scratch, MAX_COMPILER_TOKENS);
    words pending = allocate(scratch, PENDING_ROWS);
    words rows = allocate(scratch, OPERATION_ROWS);
    words arguments = allocate(scratch, ARGUMENT_ROWS);

    // Module paths contain dots, just like field chains. Skip the header
    // before indexing the body. Expression fragments have no header.
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    long first = 0;
    if (0 < count) {
      if (sourceTokenCode(source, starts, lengths, 0) == TOKEN_MODULE) {
        first = moduleBodyStart(source, kinds, starts, lengths, pending, count);
      }
    }

    SourceAggregateOperationPlan plan = new SourceAggregateOperationPlan(0, 0, false);
    if (-1 < count) {
      if (-1 < first) {
        if (pairGroups(source, kinds, starts, count, pairs)) {
          plan = operations(
            source,
            kinds,
            starts,
            lengths,
            count,
            first,
            pairs,
            pending,
            rows,
            arguments
          );
        }
      }
    }

    drop(pending);
    drop(pairs);
    drop(lengths);
    drop(starts);
    drop(kinds);
    if (plan.valid) {
      publishAggregateRows(rows, operationRows, MAX_OPERATIONS, plan.operationCount);
      publishAggregateRows(arguments, argumentRows, MAX_ARGUMENTS, plan.argumentCount);
    } else {
      drop(arguments);
      drop(rows);
    }

    drop(scratch);
    return plan;
  }
}
