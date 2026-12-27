//! Compiles framed sources and packages through the Wheeler compiler entry.

module wheeler.compiler.main;

import wheeler.compiler.closure.plan;
import wheeler.compiler.driver;
import wheeler.core.encoding.binary;

classical class MinimalCompiler {
  state long finalCursor = 0;
  state long codeStart = 0;
  state long verification = 0;

  /// Inspect source headers or compile a framed source or package.
  /// Only a verified artifact sets the verification flag.
  ///
  /// - Effects: Mutates compiler state and caller-owned byte output.
  entry void main(borrow byteview source, borrow mut bytes output) {
    if (readUnsigned(source, 0, 4) == 4294967292) {
      finalCursor = inspectSourceHeaders(source, output);
    } else {
      Compilation compiled = compileInput(source, output);
      finalCursor = compiled.length;
      codeStart = compiled.codeStart;
      verification = 1;
    }

    setOutputLength(output, finalCursor);
  }
}
