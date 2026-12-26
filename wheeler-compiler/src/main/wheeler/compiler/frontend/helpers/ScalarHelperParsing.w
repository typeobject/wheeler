//! Parses scalar helpers in declaration order.

module wheeler.compiler.scalar_helper_parsing;

import wheeler.compiler.class_layouts;
import wheeler.compiler.helper_abi;
import wheeler.compiler.ir;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.scalar_helper_libraries;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class ScalarHelperParsing {
  /// Keeps the token that starts the entry or closes the library class.
  public record ScalarHelperTable(
    long helperCount,
    HelperList helpers,
    long nextToken,
    boolean valid
  ) {}

  /// A failed parse or resolution exposes no usable prefix.
  public ScalarHelperTable invalidTable() {
    return new ScalarHelperTable(0, new HelperList.Empty(), 0, false);
  }

  private boolean scalarHelperStartsAt(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long token
  ) {
    long declaration = token;
    long first = sourceTokenCode(source, tokenStarts, tokenLengths, declaration);
    if (first == TOKEN_PUBLIC) {
      declaration += 1;
    } else {
      if (first == TOKEN_PRIVATE) {
        declaration += 1;
      }
    }

    if (sourceTokenCode(source, tokenStarts, tokenLengths, declaration) == TOKEN_REV) {
      declaration += 1;
    }

    long result = sourceTokenCode(source, tokenStarts, tokenLengths, declaration);
    if (result == TOKEN_VOID) {
      return true;
    }

    if (result == TOKEN_LONG) {
      return true;
    }

    if (result == TOKEN_BOOLEAN) {
      return true;
    }

    return result == TOKEN_UTF8;
  }

  /// Parses one through twenty-three scalar helper declarations in source order.
  public ScalarHelperTable parseScalarHelpers(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words statementStarts,
    long count,
    ClassLayout layout
  ) {
    if (layout.globalCount < 0) {
      return invalidTable();
    }

    if (1 < layout.globalCount) {
      return invalidTable();
    }

    // The caller selected a helper declaration. Each successful parse gives
    // the next member's first token, so only subsequent members need a probe.
    long cursor = layout.memberStart;
    long helperCount = 0;
    HelperList helpers = new HelperList.Empty();
    boolean more = true;
    while (more) limit MAX_SCALAR_HELPERS {
      ParsedScalarHelper parsed = parseScalarHelper(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        statementStarts,
        cursor
      );
      if (parsed.valid == false) {
        return invalidTable();
      }

      helpers = new HelperList.More(parsed.body, helpers);
      helperCount += 1;
      cursor = parsed.nextToken;
      if (count < cursor + 1) {
        return invalidTable();
      }

      more = false;
      if (helperCount < MAX_SCALAR_HELPERS) {
        more = scalarHelperStartsAt(source, tokenStarts, tokenLengths, cursor);
      }
    }

    // At capacity a further declaration fails this same terminator check.
    // The loop never needs a twenty-fourth iteration to detect overflow.
    if (
      punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE)
    ) {
      if (count == cursor + 1) {} else {
        return invalidTable();
      }
    } else {
      if (sourceTokenCode(source, tokenStarts, tokenLengths, cursor) == TOKEN_ENTRY) {} else {
        return invalidTable();
      }
    }

    return new ScalarHelperTable(helperCount, helpers, cursor, true);
  }
}
