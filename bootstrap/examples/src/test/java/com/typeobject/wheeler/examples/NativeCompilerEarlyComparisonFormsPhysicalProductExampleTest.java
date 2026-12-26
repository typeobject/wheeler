package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for the direct imported early-comparison form product. */
final class NativeCompilerEarlyComparisonFormsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsTheComparisonFormAndRelocatesBothClassifiers() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.early_comparison_forms");
    Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var expectedFunction = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .findFirst()
        .orElseThrow();
    assertEquals(11, expectedFunction.forward().size());

    var product = NativeCompilerPhysicalBatch.callable(module);
    assertEquals(1, product.functions());
    assertEquals(11, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(2, product.relocations());
    assertEquals(2, product.resolved());
  }
}
