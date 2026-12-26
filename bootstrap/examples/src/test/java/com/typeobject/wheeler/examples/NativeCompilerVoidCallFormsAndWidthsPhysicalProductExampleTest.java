package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct imported void-call form and width products. */
final class NativeCompilerVoidCallFormsAndWidthsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsFormsAndWidthsAndRelocatesTheirClassifierCalls() throws Exception {
    var modules = NativeCompilerPhysicalBatch.VOID_CALLS.callable();
    long expectedFunctions = 0;
    long expectedInstructions = 0;
    for (var module : modules) {
      Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name());
      var localFunctions = expectedProgram.functions().stream()
          .filter(function -> function.name().startsWith(module.name() + "::"))
          .toList();
      expectedFunctions += localFunctions.size();
      expectedInstructions += localFunctions.stream()
          .mapToLong(function -> function.forward().size() + function.inverse().size())
          .sum();
    }
    assertEquals(6, expectedFunctions);
    assertEquals(343, expectedInstructions);

    var product = NativeCompilerPhysicalBatch.VOID_CALLS.compile();

    assertEquals(expectedFunctions, product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(3, product.callableCount());
    assertEquals(4, product.relocations());
    assertEquals(4, product.resolved());
  }
}
