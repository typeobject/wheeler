package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native physical evidence for package-manifest dependency prefixes. */
final class NativeCompilerPackageManifestDependencyPrefixPhysicalProductExampleTest {
  private static final String MODULE =
      "wheeler.compiler.packages.manifest_dependency_prefix";

  @Tag("closure-evidence")
  @Test
  void retainsManifestDependencyPrefixAndRelocatesPolicy() throws Exception {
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
    assertEquals(3, product.relocations());
    assertEquals(3, product.resolved());
  }
}
