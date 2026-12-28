//! Binds signed state initializers from shared fronts and scoped constants.

module wheeler.compiler.closure.source_global_products;

import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_expressions;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceGlobalProducts {
  private const long MODULE_RANGE_WORDS = 2;
  private const long FRONT_COLUMNS = 2;
  private const long FRONT_NAME_ROW = MODULE_RANGE_WORDS;
  private const long CLASS_PREFIX_TOKENS = 4;
  private const long INITIALIZER_OFFSET = 2;
  private const long TERMINATOR_TOKENS = 1;

  /// Sizes the module coordinates and two front columns for a source-local artifact.
  public const long SOURCE_GLOBAL_FRONT_ROWS = MODULE_RANGE_WORDS + MAX_SOURCE_GLOBALS
    * FRONT_COLUMNS;

  /// A linked module keeps the scanner rows for proofs and bodies. A local
  /// product returns zero live tokens because its caller needs empty columns.
  public record SourceGlobalPlan(
    long globalCount,
    long nameBytes,
    long tokenCount,
    boolean hasClaims,
    boolean valid
  ) {}

  private record StateFronts(long count, boolean hasClaims) {}

  private void clearScratch(
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long rows
  ) {
    long token = 0;
    while (token < MAX_COMPILER_TOKENS) limit MAX_COMPILER_TOKENS {
      set(kinds, token, 0);
      set(starts, token, 0);
      set(lengths, token, 0);
      token += 1;
    }

    long front = 0;
    while (front < rows) limit MODULE_RANGE_WORDS + LINKED_STATE_ROWS * FRONT_COLUMNS {
      set(fronts, front, 0);
      front += 1;
    }
  }

  private StateFronts collectGlobals(
    borrow utf8 source,
    long tokenCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long stride
  ) {
    StateFronts invalid = new StateFronts(-1, false);
    if (tokenCount < 1) {
      return invalid;
    }

    long body = moduleBodyStart(source, kinds, starts, lengths, fronts, tokenCount);
    if (body < 0) {
      return invalid;
    }

    if (classPrefixValid(source, kinds, starts, lengths, body, tokenCount) == false) {
      return invalid;
    }

    // Only a member front can start a theorem. A local with that name
    // belongs to the body that the front skips.
    boolean claims = false;
    long cursor = body + CLASS_PREFIX_TOKENS;
    long count = 0;
    while (cursor < tokenCount) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        if (cursor + 1 == tokenCount) {
          return new StateFronts(count, claims);
        }

        return invalid;
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        tokenCount,
        cursor
      );
      if (front.valid == false) {
        return invalid;
      }

      if (front.kind == TOKEN_THEOREM) {
        claims = true;
      }

      if (front.kind == TOKEN_STATE) {
        if (count == stride) {
          return invalid;
        }

        if (SOURCE_GLOBAL_NAME_BYTES < lengths[front.nameToken]) {
          return invalid;
        }

        set(fronts, FRONT_NAME_ROW + count, front.nameToken);
        set(fronts, FRONT_NAME_ROW + stride + count, front.nextToken);
        count += 1;
      }

      cursor = front.nextToken;
    }

    return invalid;
  }

  // The scanner restricts value names to ASCII. Keep their token indices
  // until every name and initializer passes. Once a value is known its
  // expression end is dead, so the second front column can hold the value.
  private long bindGlobals(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long stride,
    long count
  ) {
    long size = 0;
    long global = 0;
    while (global < count) limit LINKED_STATE_ROWS {
      long name = fronts[FRONT_NAME_ROW + global];
      long earlier = 0;
      while (earlier < global) limit LINKED_STATE_ROWS {
        if (
          sameTokenText(source, starts, lengths, name, fronts[FRONT_NAME_ROW + earlier])
        ) {
          return -1;
        }

        earlier += 1;
      }

      // Header parsing has finished. Its first coordinate can now count
      // evaluation steps without consuming a buffer ID for every field.
      long row = FRONT_NAME_ROW + stride + global;
      ExpressionValue initial = evaluateScalarExpressionWithProducts(
        source,
        starts,
        lengths,
        /* firstDeclaration= */ 0,
        /* memberStart= */ 0,
        name + INITIALIZER_OFFSET,
        fronts[row] - TERMINATOR_TOKENS,
        constantNames,
        constants,
        fronts
      );
      if (initial.valid == false) {
        return -1;
      }

      if (initial.signed == false) {
        return -1;
      }

      set(fronts, row, initial.value);
      size += lengths[name];
      global += 1;
    }

    return size;
  }

  private void publishGlobals(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long stride,
    long count,
    long cursor,
    borrow mut bytes names,
    long base,
    borrow mut words products
  ) {
    long global = 0;
    while (global < count) limit LINKED_STATE_ROWS {
      long name = fronts[FRONT_NAME_ROW + global];
      long start = starts[name];
      long length = lengths[name];
      long row = base + global;
      set(products, row, cursor);
      set(products, row + stride, length);
      set(products, row + 2 * stride, fronts[FRONT_NAME_ROW + stride + global]);
      set(products, row + 3 * stride, start);

      long copied = 0;
      while (copied < length) limit SOURCE_GLOBAL_NAME_BYTES {
        setByte(names, cursor + copied, utf8Scalar(source, start + copied));
        copied += 1;
      }

      cursor += length;
      global += 1;
    }
  }

  /// Bind every state front against the visible local and imported constants.
  /// Source-local artifacts and linked roots use separate column widths.
  /// Effects: clear scratch on rejection and for local products. On linked
  /// success the caller owns the token rows and can overwrite the fronts.
  public SourceGlobalPlan materializeSourceGlobalProducts(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words fronts,
    long stride,
    long nameStart,
    borrow mut bytes names,
    long productStart,
    borrow mut words products
  ) {
    if (stride != MAX_SOURCE_GLOBALS) {
      assert(stride == LINKED_STATE_ROWS);
    }

    long rows = MODULE_RANGE_WORDS + stride * FRONT_COLUMNS;
    assert(bufferLength(kinds) == MAX_COMPILER_TOKENS);
    assert(bufferLength(starts) == MAX_COMPILER_TOKENS);
    assert(bufferLength(lengths) == MAX_COMPILER_TOKENS);
    assert(rows < bufferLength(fronts) + 1);
    assert(-1 < nameStart);
    assert(nameStart < bufferLength(names) + 1);
    assert(-1 < productStart);
    assert(productStart < bufferLength(products) + 1);
    assert(stride * SOURCE_GLOBAL_COLUMNS < bufferLength(products) - productStart + 1);

    long tokens = scanSemanticTokens(source, kinds, starts, lengths);
    StateFronts members = collectGlobals(
      source,
      tokens,
      kinds,
      starts,
      lengths,
      fronts,
      stride
    );
    long count = members.count;
    long size = -1;
    if (-1 < count) {
      size = bindGlobals(
        source,
        constantNames,
        constants,
        starts,
        lengths,
        fronts,
        stride,
        count
      );
      if (bufferLength(names) - nameStart < size) {
        size = -1;
      }
    }

    if (size < 0) {
      clearScratch(kinds, starts, lengths, fronts, rows);
      return new SourceGlobalPlan(0, 0, 0, false, false);
    }

    if (stride == MAX_SOURCE_GLOBALS) {
      tokens = 0;
    }

    // Allocate the result before the first caller write. Only checked
    // scanner coordinates and preflighted destination windows remain.
    SourceGlobalPlan result = new SourceGlobalPlan(
      count,
      size,
      tokens,
      members.hasClaims,
      true
    );
    publishGlobals(
      source,
      starts,
      lengths,
      fronts,
      stride,
      count,
      nameStart,
      names,
      productStart,
      products
    );
    if (tokens == 0) {
      clearScratch(kinds, starts, lengths, fronts, rows);
    }

    return result;
  }
}
