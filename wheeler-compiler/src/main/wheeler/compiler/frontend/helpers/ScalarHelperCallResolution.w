//! Resolves one helper's calls against the complete declaration table.

module wheeler.compiler.scalar_helper_call_resolution;

import wheeler.compiler.ir;
import wheeler.compiler.scalar_helper_parsing;
import wheeler.compiler.scalar_helper_tables;

classical class ScalarHelperCallResolution {
  /// Carries one helper after call resolution.
  public record ResolvedHelperBody(HelperBody body, boolean valid) {}

  /// Uses the same signature lookup for helper bodies and the program entry.
  public ResolvedHelperBody resolvedHelperBody(
    borrow utf8 source,
    HelperBody body,
    ScalarHelperTable table
  ) {
    ResolvedCalls calls = resolveCalls(source, body, table.helpers, table.helperCount);
    return new ResolvedHelperBody(withCalls(body, calls), calls.valid);
  }
}
