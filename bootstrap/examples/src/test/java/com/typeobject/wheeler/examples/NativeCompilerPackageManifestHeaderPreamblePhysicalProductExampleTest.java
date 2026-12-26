package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native physical evidence for the package-manifest header preamble. */
final class NativeCompilerPackageManifestHeaderPreamblePhysicalProductExampleTest {
  private static final String MODULE =
      "wheeler.compiler.packages.manifest_header_preamble";

  @Tag("closure-evidence")
  @Test
  void retainsManifestHeaderPreambleAndRelocatesPolicy() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(MODULE);
    var expected = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    long expectedFunctions = 0;
    long expectedInstructions = 0;
    for (var function : expected.functions()) {
      if (function.name().startsWith(module.name() + "::")) {
        expectedFunctions += 1;
        expectedInstructions += function.forward().size();
        expectedInstructions += function.inverse().size();
      }
    }

    var product = NativeCompilerPhysicalBatch.callable(module);
    assertEquals(expectedFunctions, product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(5, product.relocations());
    assertEquals(5, product.resolved());
  }
}
