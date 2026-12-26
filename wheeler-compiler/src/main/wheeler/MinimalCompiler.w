//! Compiles framed sources and packages through the Wheeler compiler entry.

module wheeler.compiler.main;

import wheeler.compiler.driver;

classical class MinimalCompiler {
  state long finalCursor = 0;
  state long codeStart = 0;
  state long verification = 0;

  /// Compiles a framed source or package and publishes only verified bytes.
  ///
  /// - Effects: Mutates compiler state and caller-owned byte output.
  entry void main(borrow byteview source, borrow mut bytes output) {
    Compilation compiled = compileInput(source, output);

    finalCursor = compiled.length;
    codeStart = compiled.codeStart;
    verification = 1;
    setOutputLength(output, compiled.length);
  }
}
