package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for the direct imported signed helper-result product. */
final class NativeCompilerSignedHelperResultKindsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsSignedHelperResultKindsAndRelocatesClassifiers() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.signed_helper_result_kinds");
    var expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var localFunctions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .toList();
    long expectedInstructions = localFunctions.stream()
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(1, localFunctions.size());

    var product = NativeCompilerPhysicalBatch.callable(module);
    assertEquals(localFunctions.size(), product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(0, product.relocations());
    assertEquals(0, product.resolved());
  }
}
