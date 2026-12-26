package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct imported void-call operand products. */
final class NativeCompilerVoidCallOperandsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsVoidCallOperandsAndRelocatesShapeQueries() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.void_call_operands");
    var expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var localFunctions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .toList();
    long expectedInstructions = localFunctions.stream()
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(3, localFunctions.size());

    var product = NativeCompilerPhysicalBatch.callable(module);
    assertEquals(localFunctions.size(), product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(2, product.relocations());
    assertEquals(2, product.resolved());
  }
}
