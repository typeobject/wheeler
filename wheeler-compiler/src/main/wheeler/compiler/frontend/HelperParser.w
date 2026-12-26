//! Parses a single helper, its optional inverse proof and its entry.

module wheeler.compiler.helper_parser;

import wheeler.compiler.body_parser;
import wheeler.compiler.class_constants;
import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_calls;
import wheeler.compiler.helper_parameter_types;
import wheeler.compiler.helper_programs;
import wheeler.compiler.helper_signatures;
import wheeler.compiler.ir;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.source_scalars;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.statements;
import wheeler.compiler.structure;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class HelperParser {
  private record HelperHeader(long name, long kind, HelperParameters parameters) {}

  private record ProofHeader(long entryStart, long token) {}

  private long signatureKind(long result, boolean reversible, HelperParameters parameters) {
    long count = parameters.count;
    if (count < 0) {
      return -1;
    }

    if (2 < count) {
      return -1;
    }

    if (result == TOKEN_VOID) {
      if (0 < count) {
        return -1;
      }

      if (reversible) {
        return HELPER_REVERSIBLE;
      }

      return HELPER_VOID;
    }

    // The single-helper encodings distinguish two equal parameter types.
    // The wider scalar table handles mixed signatures on its own path.
    long type = parameters.types[0];
    if (count == 2) {
      if (parameters.types[1] == type) {} else {
        return -1;
      }
    }

    if (result == TOKEN_LONG) {
      if (0 < count) {
        if (type == TYPE_SIGNED) {} else {
          return -1;
        }
      }

      if (reversible) {
        if (count == 0) {
          return HELPER_REVERSIBLE_SIGNED;
        }

        if (count == 1) {
          return HELPER_REVERSIBLE_SIGNED_ONE;
        }

        return HELPER_REVERSIBLE_SIGNED_TWO;
      }

      return signedScalarHelperKind(count);
    }

    if (reversible) {
      return -1;
    }

    if (result == TOKEN_BOOLEAN) {
      if (count == 0) {
        return HELPER_BOOLEAN;
      }

      if (type == TYPE_SIGNED) {
        if (count == 1) {
          return HELPER_BOOLEAN_SIGNED_ONE;
        }

        return HELPER_BOOLEAN_SIGNED_TWO;
      }

      if (type == TYPE_BOOLEAN) {
        if (count == 1) {
          return HELPER_BOOLEAN_ONE;
        }

        return HELPER_BOOLEAN_TWO;
      }
    }

    return -1;
  }

  private long resultToken(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long start
  ) {
    long visibility = sourceTokenCode(source, tokenStarts, tokenLengths, start);
    if (visibility == TOKEN_PUBLIC) {
      return start + 1;
    }

    if (visibility == TOKEN_PRIVATE) {
      return start + 1;
    }

    return start;
  }

  private boolean validName(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long name
  ) {
    if (tokenKinds[name] == 1) {} else {
      return false;
    }

    if (256 < tokenLengths[name]) {
      return false;
    }

    if (classConstantNameExists(source, tokenStarts, tokenLengths, name)) {
      return false;
    }

    return punctuationAt(source, tokenKinds, tokenStarts, name + 1, PUNCTUATION_OPEN_PAREN);
  }

  private boolean directReturnValid(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    HelperHeader header,
    long start
  ) {
    // A direct signed return uses its first parameter on the left. The
    // second operand may name a signed class constant instead of a parameter.
    long right = 0;
    if (header.kind == HELPER_SIGNED_TWO) {
      right = 1;
    } else {
      if (header.kind == HELPER_SIGNED_ONE) {} else {
        return true;
      }
    }

    long first = header.parameters.names[0];
    if (sameTokenText(source, tokenStarts, tokenLengths, first, start + 1) == false) {
      return false;
    }

    long opcode = statementOpcode(source, tokenStarts, tokenLengths, start);
    if (returnLocalPairStatement(opcode) == false) {
      return right == 0;
    }

    long other = header.parameters.names[right];
    if (sameTokenText(source, tokenStarts, tokenLengths, other, start + 3)) {
      return true;
    }

    return classConstantHasType(source, tokenStarts, tokenLengths, start + 3, true);
  }

  private ProofHeader proofHeader(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long start,
    HelperHeader header
  ) {
    ProofHeader absent = new ProofHeader(start, -1);
    if (reversibleHelper(header.kind) == false) {
      return absent;
    }

    if (sourceTokenCode(source, tokenStarts, tokenLengths, start) == TOKEN_THEOREM) {} else {
      return absent;
    }

    if (tokenKinds[start + 1] == 1) {} else {
      return absent;
    }

    if (sourceTokenCode(source, tokenStarts, tokenLengths, start + 2) == TOKEN_PROVES) {} else {
      return absent;
    }

    if (
      sourceTokenCode(source, tokenStarts, tokenLengths, start + 3) == TOKEN_INVERSE
    ) {} else {
      return absent;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, start + 4, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return absent;
    }

    if (
      sameTokenText(source, tokenStarts, tokenLengths, header.name, start + 5) == false
    ) {
      return absent;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, start + 6, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return absent;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, start + 7, PUNCTUATION_SEMICOLON) == false
    ) {
      return absent;
    }

    return new ProofHeader(start + 8, start + 1);
  }

  private HelperEntry invalidEntry() {
    return new HelperEntry(-1, 0, 0, false);
  }

  private boolean closesEntry(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long cursor,
    long count
  ) {
    if (cursor + 2 == count) {} else {
      return false;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE) == false
    ) {
      return false;
    }

    return punctuationAt(source, tokenKinds, tokenStarts, cursor + 1, PUNCTUATION_CLOSE_BRACE);
  }

  private HelperEntry resultEntry(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    long count,
    long name,
    long start
  ) {
    BodyScan body = scanBody(source, tokenKinds, tokenStarts, tokenLengths, starts, start);
    if (body.valid == false) {
      return invalidEntry();
    }

    if (closesEntry(source, tokenKinds, tokenStarts, body.end, count) == false) {
      return invalidEntry();
    }

    boolean called = false;
    long index = 0;
    while (index < body.count) limit MAX_MINIMAL_STATEMENTS {
      long target = resultCallTargetToken(source, tokenStarts, tokenLengths, starts[index]);
      if (-1 < target) {
        if (sameTokenText(source, tokenStarts, tokenLengths, name, target) == false) {
          return invalidEntry();
        }

        called = true;
      }

      index += 1;
    }

    if (called == false) {
      return invalidEntry();
    }

    return new HelperEntry(body.count, 0, 0, false);
  }

  private long reverseEnd(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long name,
    long cursor,
    long calls
  ) {
    if (sourceTokenCode(source, tokenStarts, tokenLengths, cursor) == TOKEN_REVERSE) {} else {
      return -1;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor + 1, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return -1;
    }

    // The reverse block must undo exactly the forward calls we counted.
    cursor += 2;
    long index = 0;
    while (index < calls) limit 2 {
      if (
        callValid(source, tokenKinds, tokenStarts, tokenLengths, name, cursor) == false
      ) {
        return -1;
      }

      cursor += 4;
      index += 1;
    }

    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE)
    ) {
      return cursor + 1;
    }

    return -1;
  }

  private HelperEntry voidEntry(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    long count,
    HelperHeader header,
    long cursor
  ) {
    if (
      callValid(source, tokenKinds, tokenStarts, tokenLengths, header.name, cursor) == false
    ) {
      return invalidEntry();
    }

    long calls = 1;
    cursor += 4;
    if (
      callValid(source, tokenKinds, tokenStarts, tokenLengths, header.name, cursor)
    ) {
      calls += 1;
      cursor += 4;
    }

    long before = 0;
    if (header.kind == HELPER_REVERSIBLE) {
      if (sourceTokenCode(source, tokenStarts, tokenLengths, cursor) == TOKEN_REVERSE) {} else {
        long width = statementWidth(source, tokenKinds, tokenStarts, tokenLengths, cursor);
        if (width < 1) {
          return invalidEntry();
        }

        set(starts, 0, cursor);
        before = 1;
        cursor += width;
      }

      cursor = reverseEnd(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        header.name,
        cursor,
        calls
      );
      if (cursor < 0) {
        return invalidEntry();
      }
    }

    long statements = before;
    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE) == false
    ) {
      long lastWidth = statementWidth(source, tokenKinds, tokenStarts, tokenLengths, cursor);
      if (lastWidth < 1) {
        return invalidEntry();
      }

      set(starts, statements, cursor);
      statements += 1;
      cursor += lastWidth;
    }

    if (closesEntry(source, tokenKinds, tokenStarts, cursor, count) == false) {
      return invalidEntry();
    }

    return new HelperEntry(statements, calls, before, false);
  }

  private HelperEntry parseEntry(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    long count,
    HelperHeader header,
    long start
  ) {
    if (
      punctuationAt(source, tokenKinds, tokenStarts, start, PUNCTUATION_CLOSE_BRACE)
    ) {
      if (count == start + 1) {
        if (resultSlotHelper(header.kind) == false) {
          return new HelperEntry(0, 0, 0, true);
        }
      }

      return invalidEntry();
    }

    long body = minimalBodyStart(source, tokenKinds, tokenStarts, tokenLengths, start);
    if (body < 1) {
      return invalidEntry();
    }

    if (HELPER_REVERSIBLE < header.kind) {
      return resultEntry(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        starts,
        count,
        header.name,
        body
      );
    }

    return voidEntry(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      starts,
      count,
      header,
      body
    );
  }

  private MinimalProgramResult parseBodies(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words starts,
    long count,
    ClassLayout layout,
    HelperHeader header
  ) {
    long open = header.parameters.nextToken;
    if (
      punctuationAt(source, tokenKinds, tokenStarts, open, PUNCTUATION_OPEN_BRACE) == false
    ) {
      return new MinimalProgramResult.Error(0);
    }

    BodyScan body = scanBody(source, tokenKinds, tokenStarts, tokenLengths, starts, open + 1);
    if (body.valid == false) {
      return new MinimalProgramResult.Error(0);
    }

    if (body.count == 1) {
      if (
        directReturnValid(source, tokenStarts, tokenLengths, header, starts[0]) == false
      ) {
        return new MinimalProgramResult.Error(0);
      }
    }

    CheckedHelper helper = checkHelperBody(
      source,
      tokenStarts,
      tokenLengths,
      starts,
      body.count,
      header.name,
      header.kind,
      header.parameters
    );
    if (helper.valid == false) {
      return new MinimalProgramResult.Error(0);
    }

    // The helper now owns immutable statement columns. Its starts can hold
    // the entry, including all sixty-four rows of a full result entry.
    ProofHeader proof = proofHeader(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      body.end + 1,
      header
    );
    HelperEntry entry = parseEntry(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      starts,
      count,
      header,
      proof.entryStart
    );
    return helperProgram(
      source,
      tokenStarts,
      tokenLengths,
      starts,
      layout,
      helper.body,
      proof.token,
      entry
    );
  }

  /// Parses the helper and entry after the class layout has consumed constants.
  public MinimalProgramResult parseHelperProgram(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words statementStarts,
    long count,
    ClassLayout layout
  ) {
    long token = resultToken(source, tokenStarts, tokenLengths, layout.memberStart);
    boolean reversible = sourceTokenCode(source, tokenStarts, tokenLengths, token) == TOKEN_REV;
    if (reversible) {
      token += 1;
    }

    long name = token + 1;
    if (validName(source, tokenKinds, tokenStarts, tokenLengths, name) == false) {
      return new MinimalProgramResult.Error(0);
    }

    long result = sourceTokenCode(source, tokenStarts, tokenLengths, token);
    HelperParameters parameters = parseHelperParameters(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      name + 2
    );
    long kind = signatureKind(result, reversible, parameters);
    if (kind < 0) {
      return new MinimalProgramResult.Error(0);
    }

    HelperHeader header = new HelperHeader(name, kind, parameters);
    return parseBodies(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      statementStarts,
      count,
      layout,
      header
    );
  }
}
