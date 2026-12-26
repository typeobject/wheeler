//! Binds source-call arguments to frame values, state reads or typed immediates.

module wheeler.compiler.closure.source_call_argument_products;

import wheeler.compiler.closure.direct_statement_coordinates;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_scalars;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.product_constant_lookup;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceCallArgumentProducts {
  private const long CALLS = SOURCE_CALL_COUNT_LIMIT;
  private const long MAX_STATEMENTS = 4096;
  private const long STAGING_BYTES = (
    MAX_COMPILER_TOKENS * 3 + CALLS + SOURCE_CALL_ARGUMENT_ROWS + SOURCE_CALL_ARGUMENT_LIMIT
  ) * 8;

  /// Reports the complete call and argument prefixes after publication.
  public record SourceCallArgumentPlan(long callCount, long argumentCount, boolean valid) {}

  private boolean validRange(long first, long length, long end) {
    if (first < 0) {
      return false;
    }

    if (end < first) {
      return false;
    }

    if (length < 1) {
      return false;
    }

    return length < end - first + 1;
  }

  private boolean sameRange(borrow utf8 source, long left, long size, long right, long length) {
    if (size != length) {
      return false;
    }

    if (256 < size) {
      return false;
    }

    if (validRange(right, length, bufferLength(source)) == false) {
      return false;
    }

    long offset = 0;
    while (offset < size) limit 256 {
      if (utf8Scalar(source, left + offset) != utf8Scalar(source, right + offset)) {
        return false;
      }

      offset += utf8Width(source, left + offset);
    }

    return offset == size;
  }

  // An initializer cannot use its own destination. The declaration must
  // have ended before the argument, even if its name appears earlier.
  private long visibleValue(
    borrow utf8 source,
    long owner,
    long start,
    long length,
    long count,
    borrow mut words values
  ) {
    long selected = -1;
    long latest = -1;
    long row = 0;
    while (row < count) limit LOOP_VALUE_COUNT_LIMIT {
      if (values[row] == owner) {
        long declaration = values[5120 + row];
        long extent = values[6144 + row];
        if (declaration < 0) {
          return -1;
        }

        if (extent < 0) {
          return -1;
        }

        if (declaration < start) {
          if (extent < start - declaration + 1) {
            if (
              sameRange(source, start, length, values[1024 + row], values[2048 + row])
            ) {
              if (latest == declaration) {
                selected = -1;
              }

              if (latest < declaration) {
                selected = row;
                latest = declaration;
              }
            }
          }
        }
      }

      row += 1;
    }

    return selected;
  }

  private boolean scannerWindow(
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long first
  ) {
    if (count < 1) {
      return false;
    }

    if (MAX_COMPILER_TOKENS < count) {
      return false;
    }

    if (first < 0) {
      return false;
    }

    if (count - 1 < first) {
      return false;
    }

    if (bufferLength(kinds) != MAX_COMPILER_TOKENS) {
      return false;
    }

    if (bufferLength(starts) != MAX_COMPILER_TOKENS) {
      return false;
    }

    return bufferLength(lengths) == MAX_COMPILER_TOKENS;
  }

  /// Selects the number of tokens preceding the callee or its module.
  public long sourceCallHeadTokens(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long first
  ) {
    if (scannerWindow(kinds, starts, lengths, count, first) == false) {
      return -1;
    }

    long checked = first;
    while (checked < first + 2) limit 2 {
      if (checked < count) {
        if (
          validRange(starts[checked], lengths[checked], bufferLength(source)) == false
        ) {
          return -1;
        }
      }

      checked += 1;
    }

    long word = sourceTokenCode(source, starts, lengths, first);
    if (word == TOKEN_RETURN) {
      return 1;
    }

    if (word == TOKEN_LONG) {
      return 3;
    }

    if (word == TOKEN_BOOLEAN) {
      return 3;
    }

    if (first + 1 < count) {
      if (punctuationAt(source, kinds, starts, first + 1, PUNCTUATION_ASSIGN)) {
        return 2;
      }
    }

    return 0;
  }

  // The statement ends at the last semicolon byte. Validate the entire
  // token window before reading punctuation or interpreting a signed value.
  private long lastToken(
    long first,
    long count,
    long end,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long prior = starts[first];
    long token = first;
    while (token < count) limit MAX_COMPILER_TOKENS {
      long start = starts[token];
      long length = lengths[token];
      if (start < prior) {
        return -1;
      }

      if (validRange(start, length, end) == false) {
        return -1;
      }

      if (kinds[token] == 3) {
        if (length != 1) {
          return -1;
        }
      }

      prior = start + length;
      if (prior == end) {
        if (token + 1 < count) {
          if (starts[token + 1] < end) {
            return -1;
          }
        }

        return token;
      }

      token += 1;
    }

    return -1;
  }

  private boolean qualifier(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long first,
    long name
  ) {
    if (first == name) {
      return true;
    }

    if (name - first < 3) {
      return false;
    }

    long cursor = first;
    while (cursor < name - 2) limit MAX_COMPILER_TOKENS {
      if (kinds[cursor] != 1) {
        return false;
      }

      cursor += 1;
      if (cursor < name - 2) {
        if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_DOT) == false) {
          return false;
        }

        cursor += 1;
        if (name - 2 < cursor + 1) {
          return false;
        }
      }
    }

    if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COLON) == false) {
      return false;
    }

    return punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_COLON);
  }

  private boolean validHead(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long name,
    long head
  ) {
    if (kinds[first] != 1) {
      return false;
    }

    if (head < 0) {
      return false;
    }

    if (3 < head) {
      return false;
    }

    if (name < first + head) {
      return false;
    }

    if (head == 1) {
      if (sourceTokenCode(source, starts, lengths, first) != TOKEN_RETURN) {
        return false;
      }
    }

    if (head == 3) {
      long word = sourceTokenCode(source, starts, lengths, first);
      if (word != TOKEN_LONG) {
        if (word != TOKEN_BOOLEAN) {
          return false;
        }
      }

      if (kinds[first + 1] != 1) {
        return false;
      }
    }

    if (1 < head) {
      if (
        punctuationAt(source, kinds, starts, first + head - 1, PUNCTUATION_ASSIGN) == false
      ) {
        return false;
      }
    }

    return qualifier(source, kinds, starts, first + head, name);
  }

  // Count arguments rather than assuming the comma is two tokens away.
  // The final operand must leave room for its closing parenthesis.
  private long argumentEnd(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long count,
    boolean last
  ) {
    if (count - 2 < token) {
      return -1;
    }

    long width = 1;
    if (kinds[token] != 1) {
      width = signedNumberWidth(source, kinds, starts, token);
      if (width < 1) {
        return -1;
      }

      if (count - 1 < token + width) {
        return -1;
      }

      if (signedNumberValid(source, starts, lengths, token) == false) {
        return -1;
      }
    }

    long expected = PUNCTUATION_COMMA;
    if (last) {
      expected = PUNCTUATION_CLOSE_PAREN;
    }

    long end = token + width;
    if (punctuationAt(source, kinds, starts, end, expected)) {
      return end;
    }

    // A qualified constant owns the complete module path and symbol.
    // Stop exactly at the argument separator, even on the last call.
    if (kinds[token] != 1) {
      return -1;
    }

    long symbol = qualifiedConstantSymbol(source, starts, lengths, token, count);
    if (symbol < 0) {
      return -1;
    }

    if (count - 2 < symbol) {
      return -1;
    }

    if (punctuationAt(source, kinds, starts, symbol + 1, expected) == false) {
      return -1;
    }

    return symbol + 1;
  }

  private long firstArgument(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long count,
    long name,
    long arity
  ) {
    if (name < 0) {
      return -1;
    }

    if (count - 3 < name) {
      return -1;
    }

    if (kinds[name] != 1) {
      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, name + 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    if (arity == 0) {
      if (
        punctuationAt(source, kinds, starts, name + 2, PUNCTUATION_CLOSE_PAREN) == false
      ) {
        return -1;
      }
    }

    return name + 2;
  }

  /// Checks the exact name, qualifier, arguments and final semicolon.
  /// An empty call leaves the cursor on the closing parenthesis.
  public boolean sourceCallStatementValid(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long first,
    long statementLength,
    long callStart,
    long callLength,
    long arity,
    long headTokens
  ) {
    if (scannerWindow(kinds, starts, lengths, count, first) == false) {
      return false;
    }

    long start = starts[first];
    if (validRange(start, statementLength, bufferLength(source)) == false) {
      return false;
    }

    long last = lastToken(first, count, start + statementLength, kinds, starts, lengths);
    if (last < first + 3) {
      return false;
    }

    if (punctuationAt(source, kinds, starts, last, PUNCTUATION_SEMICOLON) == false) {
      return false;
    }

    long name = tokenAtStart(callStart, count, starts);
    if (name < 0) {
      return false;
    }

    if (lengths[name] != callLength) {
      return false;
    }

    return sourceCallWindow(
      source,
      kinds,
      starts,
      lengths,
      first,
      name,
      last,
      arity,
      headTokens
    );
  }

  /// Check one scanner window. Its first unread token is the statement
  /// semicolon or the closing parenthesis of a guard, never a call suffix.
  public boolean sourceCallWindow(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long name,
    long last,
    long arity,
    long headTokens
  ) {
    if (scannerWindow(kinds, starts, lengths, last, first) == false) {
      return false;
    }

    if (arity < 0) {
      return false;
    }

    if (SOURCE_CALL_ARITY_LIMIT < arity) {
      return false;
    }

    if (last - 3 < name) {
      return false;
    }

    if (
      validHead(source, kinds, starts, lengths, first, name, headTokens) == false
    ) {
      return false;
    }

    long token = firstArgument(source, kinds, starts, last, name, arity);
    if (token < 0) {
      return false;
    }

    long argument = 0;
    long end = token;
    while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
      argument += 1;
      end = argumentEnd(source, kinds, starts, lengths, token, last, argument == arity);
      if (end < 0) {
        return false;
      }

      token = end + 1;
    }

    return end + 1 == last;
  }

  private long argumentType(
    borrow utf8 source,
    long owner,
    long local,
    long valueCount,
    borrow mut words values,
    long count,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    long type = loopBodyValueType(
      source,
      owner,
      local,
      valueCount,
      values,
      count,
      starts,
      lengths
    );
    if (type == TOKEN_LONG) {
      return TYPE_SIGNED;
    }

    if (type == TOKEN_BOOLEAN) {
      return TYPE_BOOLEAN;
    }

    if (type != TOKEN_REGION) {
      if (type != TOKEN_LONGMAP) {
        return directBufferLocalType(
          source,
          owner,
          local,
          valueCount,
          values,
          count,
          starts,
          lengths
        );
      }
    }

    if (
      borrowedLoopBodyLocal(
        source,
        owner,
        local,
        valueCount,
        values,
        count,
        starts,
        lengths
      ) == false
    ) {
      return -1;
    }

    if (type == TOKEN_REGION) {
      return TYPE_REGION_BORROW;
    }

    return TYPE_LONG_MAP_BORROW;
  }

  private CallOperand frameOperand(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long token,
    long owner,
    long valueCount,
    borrow mut words values
  ) {
    long product = visibleValue(
      source,
      owner,
      starts[token],
      lengths[token],
      valueCount,
      values
    );
    if (product < 0) {
      return new CallOperand(0, 0, -1);
    }

    long local = values[3072 + product];
    long type = argumentType(
      source,
      owner,
      local,
      valueCount,
      values,
      count,
      starts,
      lengths
    );
    return new CallOperand(product, local, type);
  }

  private boolean stageArguments(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long token,
    long arity,
    long owner,
    long valueCount,
    borrow mut words values,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    long moduleOwner,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    long first,
    borrow mut words arguments,
    borrow mut words products
  ) {
    long argument = 0;
    while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
      long end = argumentEnd(
        source,
        kinds,
        starts,
        lengths,
        token,
        count,
        argument + 1 == arity
      );
      if (end < 0) {
        return false;
      }

      CallOperand value = sourceCallScalar(
        source,
        kinds,
        starts,
        lengths,
        token,
        end,
        owner,
        valueCount,
        values,
        constantNames,
        constants,
        symbolNames,
        moduleOwner,
        symbolCount,
        symbolOwners,
        symbolStarts,
        symbolLengths,
        symbolTypes,
        symbolValues,
        symbolResolved,
        globalNames,
        globalCount,
        globalStart,
        globals
      );
      if (value.type == 0) {
        value = frameOperand(
          source,
          starts,
          lengths,
          count,
          token,
          owner,
          valueCount,
          values
        );
      }

      if (value.type < 1) {
        return false;
      }

      long row = first + argument;
      set(arguments, row, value.operand);
      set(arguments, SOURCE_CALL_ARGUMENT_TYPE_ROW + row, value.type);
      set(products, row, value.product);
      token = end + 1;
      argument += 1;
    }

    return true;
  }

  private long collect(
    borrow utf8 source,
    long base,
    long callCount,
    borrow mut words calls,
    borrow mut words callStatements,
    long statementCount,
    borrow mut words statements,
    long valueCount,
    borrow mut words values,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    long moduleOwner,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words arguments,
    borrow mut words products
  ) {
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    if (count < 0) {
      return -1;
    }

    long total = 0;
    long call = 0;
    while (call < callCount) limit CALLS {
      long statement = callStatements[call];
      if (statement < 0) {
        return -1;
      }

      if (statementCount - 1 < statement) {
        return -1;
      }

      long arity = calls[2 * CALLS + call];
      if (arity < 0) {
        return -1;
      }

      if (SOURCE_CALL_ARITY_LIMIT < arity) {
        return -1;
      }

      if (SOURCE_CALL_ARGUMENT_LIMIT - total < arity) {
        return -1;
      }

      long size = calls[CALLS + call];
      if (validRange(calls[call], size, bufferLength(source) - base) == false) {
        return -1;
      }

      long name = tokenAtStart(base + calls[call], count, starts);
      long token = firstArgument(source, kinds, starts, count, name, arity);
      if (token < 0) {
        return -1;
      }

      if (lengths[name] != size) {
        return -1;
      }

      if (
        stageArguments(
          source,
          kinds,
          starts,
          lengths,
          count,
          token,
          arity,
          statements[statement],
          valueCount,
          values,
          constantNames,
          constants,
          symbolNames,
          moduleOwner,
          symbolCount,
          symbolOwners,
          symbolStarts,
          symbolLengths,
          symbolTypes,
          symbolValues,
          symbolResolved,
          globalNames,
          globalCount,
          globalStart,
          globals,
          total,
          arguments,
          products
        ) == false
      ) {
        return -1;
      }

      set(first, call, total);
      total += arity;
      call += 1;
    }

    return total;
  }

  /// Publish only after all operands resolve. A literal has no defining
  /// local. Its product tag leaves all 64 operand bits available for data.
  public SourceCallArgumentPlan materializeSourceCallArgumentProducts(
    borrow utf8 source,
    long callSourceBase,
    long callCount,
    borrow mut words callRows,
    borrow mut words callStatements,
    long statementCount,
    borrow mut words statementRows,
    long valueCount,
    borrow mut words valueRows,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    long moduleOwner,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    borrow mut words callArgumentStarts,
    borrow mut words callArgumentCounts,
    borrow mut words argumentRows,
    borrow mut words argumentValueProducts
  ) {
    assert(-1 < callSourceBase);
    assert(-1 < globalCount);
    assert(-1 < symbolCount);
    assert(-1 < callCount);
    assert(callCount < CALLS + 1);
    assert(bufferLength(callRows) == CALLS * 4);
    assert(bufferLength(callStatements) == CALLS);
    assert(-1 < statementCount);
    assert(statementCount < MAX_STATEMENTS + 1);
    assert(bufferLength(statementRows) == LOOP_STATEMENT_ROWS);
    assert(-1 < valueCount);
    assert(valueCount < LOOP_VALUE_COUNT_LIMIT + 1);
    assert(bufferLength(valueRows) == LOOP_VALUE_ROWS);
    assert(bufferLength(callArgumentStarts) == CALLS);
    assert(bufferLength(callArgumentCounts) == CALLS);
    assert(bufferLength(argumentRows) == SOURCE_CALL_ARGUMENT_ROWS);
    assert(bufferLength(argumentValueProducts) == SOURCE_CALL_ARGUMENT_ROWS);

    region staging = new region(STAGING_BYTES, /* allocations= */ 6);
    words kinds = allocate(staging, MAX_COMPILER_TOKENS);
    words starts = allocate(staging, MAX_COMPILER_TOKENS);
    words lengths = allocate(staging, MAX_COMPILER_TOKENS);
    words first = allocate(staging, CALLS);
    words arguments = allocate(staging, SOURCE_CALL_ARGUMENT_ROWS);
    words products = allocate(staging, SOURCE_CALL_ARGUMENT_LIMIT);

    long total = collect(
      source,
      callSourceBase,
      callCount,
      callRows,
      callStatements,
      statementCount,
      statementRows,
      valueCount,
      valueRows,
      constantNames,
      constants,
      symbolNames,
      moduleOwner,
      symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      globalNames,
      globalCount,
      globalStart,
      globals,
      kinds,
      starts,
      lengths,
      first,
      arguments,
      products
    );
    if (-1 < total) {
      long call = 0;
      while (call < callCount) limit CALLS {
        set(callArgumentStarts, call, first[call]);
        set(callArgumentCounts, call, callRows[2 * CALLS + call]);
        call += 1;
      }

      long row = 0;
      while (row < total) limit SOURCE_CALL_ARGUMENT_LIMIT {
        long type = SOURCE_CALL_ARGUMENT_TYPE_ROW + row;
        set(argumentRows, row, arguments[row]);
        set(argumentRows, type, arguments[type]);
        set(argumentValueProducts, row, products[row]);
        set(argumentValueProducts, type, 0);
        row += 1;
      }
    }

    drop(products);
    drop(arguments);
    drop(first);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(staging);
    if (total < 0) {
      return new SourceCallArgumentPlan(0, 0, false);
    }

    return new SourceCallArgumentPlan(callCount, total, true);
  }
}
