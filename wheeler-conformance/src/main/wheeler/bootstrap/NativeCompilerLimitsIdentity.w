//! Verifies and identifies one canonical bootstrap compiler-limits manifest.

module wheeler.conformance.bootstrap.compiler_limits_identity;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.manifest_syntax;
import wheeler.crypto.content_identity;

classical class NativeCompilerLimitsIdentity {
  state long limitCount = 0;
  state long published = 0;

  private record ParsedLimit(long cursor, long value) {}

  private long writeHeader(borrow mut bytes expected) {
    writeAscii(expected, 0, "schema: 1");
    setByte(expected, 9, 10);
    writeAscii(expected, 10, "limits:");
    setByte(expected, 17, 10);
    return 18;
  }

  private ParsedLimit parsePositive(
    borrow byteview source,
    long cursor,
    borrow mut bytes expected,
    long prefixLength
  ) {
    cursor = consumeMetadata(source, cursor, expected, prefixLength);
    long digitStart = cursor;
    long value = 0;
    // Ten digits may be followed by a newline. Stop before reading an
    // eleventh digit so the delimiter check rejects it without overflow.
    while (cursor - digitStart < 10) limit 10 {
      long scalar = source[cursor];
      if (47 < scalar) {
        if (scalar < 58) {
          value = value * 10 + scalar - 48;
          cursor += 1;
        } else {
          break;
        }
      } else {
        break;
      }
    }

    requireMetadata(digitStart < cursor);
    if (source[digitStart] == 48) {
      requireMetadata(false);
    }

    requireMetadata(0 < value);
    setByte(expected, 0, 10);
    cursor = consumeMetadata(source, cursor, expected, 1);
    return new ParsedLimit(cursor, value);
  }

  private ParsedLimit parseLimit(
    borrow byteview source,
    long cursor,
    borrow mut bytes expected,
    long prefixLength
  ) {
    ParsedLimit parsed = parsePositive(source, cursor, expected, prefixLength);
    requireMetadata(parsed.value < 1073741825);
    return parsed;
  }

  // Keep the program's step claim separate from the host loop that drives
  // the compiler one committed transition at a time.
  private long hostLimits(borrow byteview source, long cursor, borrow mut bytes expected) {
    writeAscii(expected, 0, "  output-bytes: ");
    ParsedLimit output = parseLimit(source, cursor, expected, 16);
    requireMetadata(output.value < 4194305);

    writeAscii(expected, 0, "  committed-transitions: ");
    ParsedLimit transitions = parsePositive(source, output.cursor, expected, 25);
    requireMetadata(transitions.value < 4000000001);
    return transitions.cursor;
  }

  /// Publishes SHA-256 only after checking every program and host limit.
  ///
  /// - Effects: Mutates fixture state and caller-owned identity output.
  entry void main(borrow byteview source, borrow mut bytes identity) {
    requireMetadata(bufferLength(source) < 513);
    requireMetadata(31 < bufferLength(identity));
    region arena = new region(1400, 6);
    bytes expected = allocateBytes(arena, 64);
    long headerLength = writeHeader(expected);
    boolean committed = source[8] == 50;
    if (committed) {
      setByte(expected, 8, 50);
    }

    long cursor = consumeMetadata(source, 0, expected, headerLength);

    writeAscii(expected, 0, "  source-bytes: ");
    ParsedLimit sourceBytes = parseLimit(source, cursor, expected, 16);
    cursor = sourceBytes.cursor;
    writeAscii(expected, 0, "  tokens: ");
    ParsedLimit tokens = parseLimit(source, cursor, expected, 10);
    cursor = tokens.cursor;
    writeAscii(expected, 0, "  nesting: ");
    ParsedLimit nesting = parseLimit(source, cursor, expected, 11);
    cursor = nesting.cursor;
    writeAscii(expected, 0, "  declarations: ");
    ParsedLimit declarations = parseLimit(source, cursor, expected, 16);
    cursor = declarations.cursor;
    writeAscii(expected, 0, "  symbols: ");
    ParsedLimit symbols = parseLimit(source, cursor, expected, 11);
    cursor = symbols.cursor;
    writeAscii(expected, 0, "  instructions: ");
    ParsedLimit instructions = parseLimit(source, cursor, expected, 16);
    cursor = instructions.cursor;
    writeAscii(expected, 0, "  diagnostics: ");
    ParsedLimit diagnostics = parseLimit(source, cursor, expected, 15);
    cursor = diagnostics.cursor;
    writeAscii(expected, 0, "  heap-bytes: ");
    ParsedLimit heapBytes = parseLimit(source, cursor, expected, 14);
    cursor = heapBytes.cursor;
    writeAscii(expected, 0, "  stack-depth: ");
    ParsedLimit stackDepth = parseLimit(source, cursor, expected, 15);
    cursor = stackDepth.cursor;
    writeAscii(expected, 0, "  steps: ");
    ParsedLimit steps = parseLimit(source, cursor, expected, 9);
    cursor = steps.cursor;
    long count = 10;
    if (committed) {
      cursor = hostLimits(source, cursor, expected);
      count += 2;
    }

    requireMetadata(cursor == bufferLength(source));
    publishSha256(source, identity, arena);
    limitCount = count;
    published = 1;
    setOutputLength(identity, 32);
    drop(expected);
    drop(arena);
  }
}
