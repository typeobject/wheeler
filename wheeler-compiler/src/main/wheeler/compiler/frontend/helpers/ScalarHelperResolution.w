//! Resolves calls against the complete set of parsed helper signatures.

module wheeler.compiler.scalar_helper_resolution;

import wheeler.compiler.helper_abi;
import wheeler.compiler.ir;
import wheeler.compiler.scalar_helper_call_resolution;
import wheeler.compiler.scalar_helper_parsing;
import wheeler.compiler.scalar_helper_tables;

classical class ScalarHelperResolution {
  /// Resolves every helper before publishing any of the resolved bodies.
  public ScalarHelperTable resolveScalarHelperTable(borrow utf8 source, ScalarHelperTable parsed) {
    if (parsed.valid == false) {
      return invalidTable();
    }

    if (uniqueHelpers(source, parsed.helpers, parsed.helperCount) == false) {
      return invalidTable();
    }

    // A call may name a later helper or its own caller. Always look up the
    // target in the original list, even after we have resolved earlier calls.
    HelperList helpers = new HelperList.Empty();
    long index = 0;
    while (index < parsed.helperCount) limit MAX_SCALAR_HELPERS {
      HelperBody body = declaredHelper(parsed.helpers, parsed.helperCount, index);
      ResolvedHelperBody resolved = resolvedHelperBody(source, body, parsed);
      if (resolved.valid == false) {
        return invalidTable();
      }

      helpers = new HelperList.More(resolved.body, helpers);
      index += 1;
    }

    return new ScalarHelperTable(index, helpers, parsed.nextToken, true);
  }
}
