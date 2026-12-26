//! Reads each helper parameter once and keeps its name and type together.

module wheeler.compiler.helper_parameter_types;

import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.helper_abi;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class HelperParameterTypes {
  private record HelperParameter(long type, long nameToken) {}

  /// Names are token indices. Types carry the fixed array length when present.
  /// A negative count marks a rejected signature.
  public record HelperParameters(long count, long nextToken, long[16] names, long[16] types) {}

  /// Call sites use body-relative rows. Install the parameter markers only
  /// after collecting calls so name lookup can see the parameter prefix.
  public void prependParameters(
    HelperParameters parameters,
    borrow mut words starts,
    long statementCount
  ) {
    if (0 < parameters.count) {
      long shifted = statementCount;
      while (0 < shifted) limit MAX_MINIMAL_STATEMENTS {
        shifted -= 1;
        set(starts, shifted + parameters.count, starts[shifted]);
      }

      long index = 0;
      while (index < parameters.count) limit MAX_SCALAR_HELPER_PARAMETERS {
        long marker = 0 - parameters.names[index];
        if (parameters.types[index] == TYPE_BOOLEAN) {
          marker -= BOOLEAN_PARAMETER_TOKEN_BIAS;
        }

        set(starts, index, marker);
        index += 1;
      }
    }
  }

  private long borrowedParameterType(long token, boolean mutable) {
    if (token == TOKEN_BYTES) {
      return TYPE_BYTES_BORROW;
    }

    if (token == TOKEN_WORDS) {
      return TYPE_WORDS_BORROW;
    }

    if (token == TOKEN_REGION) {
      return TYPE_REGION_BORROW;
    }

    if (token == TOKEN_LONGMAP) {
      return TYPE_LONG_MAP_BORROW;
    }

    if (mutable) {
      return 0;
    }

    if (token == TOKEN_UTF8) {
      return TYPE_UTF8_BORROW;
    }

    if (token == TOKEN_BYTEVIEW) {
      return TYPE_BYTE_VIEW;
    }

    return 0;
  }

  private long arrayParameterType(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long lengthToken
  ) {
    if (tokenKinds[lengthToken] == 2) {} else {
      return 0;
    }

    if (signedNumberValid(source, tokenStarts, tokenLengths, lengthToken) == false) {
      return 0;
    }

    long length = parsedSignedNumber(source, tokenStarts, tokenLengths, lengthToken);
    if (length < 1) {
      return 0;
    }

    if (MAX_NATIVE_FIXED_ARRAY_LENGTH < length) {
      return 0;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, lengthToken + 1, PUNCTUATION_CLOSE_SQUARE)
    ) {
      return TYPE_ARRAY + length * TYPE_SOURCE_METADATA_SCALE;
    }

    return 0;
  }

  private HelperParameter parseHelperParameter(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long cursor
  ) {
    long token = sourceTokenCode(source, tokenStarts, tokenLengths, cursor);
    long type = 0;
    long name = cursor + 1;
    if (token == TOKEN_BOOLEAN) {
      type = TYPE_BOOLEAN;
    }

    if (token == TOKEN_LONG) {
      type = TYPE_SIGNED;
      if (
        punctuationAt(source, tokenKinds, tokenStarts, name, PUNCTUATION_OPEN_SQUARE)
      ) {
        type = arrayParameterType(source, tokenKinds, tokenStarts, tokenLengths, cursor + 2);
        name = cursor + 4;
      }
    }

    if (token == TOKEN_BORROW) {
      long borrowed = sourceTokenCode(source, tokenStarts, tokenLengths, name);
      boolean mutable = borrowed == TOKEN_MUT;
      if (mutable) {
        name += 1;
        borrowed = sourceTokenCode(source, tokenStarts, tokenLengths, name);
      }

      type = borrowedParameterType(borrowed, mutable);
      name += 1;
    }

    return new HelperParameter(type, name);
  }

  private boolean nameAvailable(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words names,
    long count,
    long name
  ) {
    if (256 < tokenLengths[name]) {
      return false;
    }

    if (classValueNameExists(source, tokenStarts, tokenLengths, name)) {
      return false;
    }

    long index = 0;
    while (index < count) limit MAX_SCALAR_HELPER_PARAMETERS {
      long prior = names[index];
      long order = compareAsciiSlices(
        source,
        tokenStarts[prior],
        tokenLengths[prior],
        tokenStarts[name],
        tokenLengths[name]
      );
      if (order == 0) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  // The next token after each name is either a comma or the closing parenthesis.
  // Check the terminator on the last pass so sixteen names fit in sixteen steps.
  private long readParameters(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long cursor,
    borrow mut words names,
    borrow mut words types
  ) {
    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_PAREN)
    ) {
      return 0;
    }

    long count = 0;
    while (count < MAX_SCALAR_HELPER_PARAMETERS) limit MAX_SCALAR_HELPER_PARAMETERS {
      HelperParameter parameter = parseHelperParameter(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        cursor
      );
      if (parameter.type == 0) {
        return -1;
      }

      long name = parameter.nameToken;
      if (tokenKinds[name] == 1) {} else {
        return -1;
      }

      if (
        nameAvailable(source, tokenStarts, tokenLengths, names, count, name) == false
      ) {
        return -1;
      }

      set(names, count, name);
      set(types, count, parameter.type);
      count += 1;
      cursor = name + 1;

      if (
        punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_PAREN)
      ) {
        return count;
      }

      if (
        punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_COMMA) == false
      ) {
        return -1;
      }

      cursor += 1;
    }

    return -1;
  }

  private long[16] parameterColumn(borrow mut words values) {
    return new long[16](
      values[0],
      values[1],
      values[2],
      values[3],
      values[4],
      values[5],
      values[6],
      values[7],
      values[8],
      values[9],
      values[10],
      values[11],
      values[12],
      values[13],
      values[14],
      values[15]
    );
  }

  /// Starts after the opening parenthesis and returns the body opener.
  public HelperParameters parseHelperParameters(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long start
  ) {
    region arena = new region(/* bytes= */ 256, /* allocations= */ 2);
    words names = allocate(arena, MAX_SCALAR_HELPER_PARAMETERS);
    words types = allocate(arena, MAX_SCALAR_HELPER_PARAMETERS);
    long count = readParameters(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      start,
      names,
      types
    );

    long next = start + 1;
    if (0 < count) {
      next = names[count - 1] + 2;
    }

    // A rejected signature must not expose the rows that preceded the error.
    if (count < 0) {
      next = 0;
      long index = 0;
      while (index < MAX_SCALAR_HELPER_PARAMETERS) limit MAX_SCALAR_HELPER_PARAMETERS {
        set(names, index, 0);
        set(types, index, 0);
        index += 1;
      }
    }

    HelperParameters result = new HelperParameters(
      count,
      next,
      parameterColumn(names),
      parameterColumn(types)
    );
    drop(types);
    drop(names);
    drop(arena);
    return result;
  }
}
