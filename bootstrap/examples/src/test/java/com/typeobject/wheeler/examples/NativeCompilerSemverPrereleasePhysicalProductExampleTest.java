package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for semantic-version validation over imported core helpers. */
final class NativeCompilerSemverPrereleasePhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsPrereleaseValidationAndRelocatesCoreCalls() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.packages.semver_prerelease_validation");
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
    assertEquals(1, product.callableCount());
    assertTrue(0 < product.relocations());
    assertEquals(
        product.relocations(),
        product.resolved());
  }
}
