package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for the imported-call void-syntax product. */
final class NativeCompilerVoidCallSyntaxPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsVoidCallSyntaxAndRelocatesItsClassifierCalls() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.void_call_syntax");
    Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var expectedFunction = expectedProgram.functions().stream()
        .filter(function -> function.name().equals(module.name() + "::voidCallStatementWidth"))
        .findFirst()
        .orElseThrow();
    assertEquals(134, expectedFunction.forward().size());

    var product = NativeCompilerPhysicalBatch.callable(module);

    long expectedInstructions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(5, product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(1, product.relocations());
    assertEquals(1, product.resolved());
  }
}
