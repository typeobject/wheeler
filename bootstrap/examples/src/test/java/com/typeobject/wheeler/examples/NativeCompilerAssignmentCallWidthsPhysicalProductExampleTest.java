package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct imported assignment-call width products. */
final class NativeCompilerAssignmentCallWidthsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsWidthFunctionsAndRelocatesTheirArityCalls() throws Exception {
    var modules = NativeCompilerPhysicalBatch.ASSIGNMENT.callable();
    for (var module : modules) {
      Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name());
      var expectedFunction = expectedProgram.functions().stream()
          .filter(function -> function.name().startsWith(module.name() + "::"))
          .findFirst()
          .orElseThrow();
      assertEquals(19, expectedFunction.forward().size());
    }

    var product = NativeCompilerPhysicalBatch.ASSIGNMENT.compile();

    assertEquals(3, product.functions());
    assertEquals(57, product.instructions());
    assertEquals(3, product.callableCount());
    assertEquals(3, product.relocations());
    assertEquals(3, product.resolved());
  }
}
