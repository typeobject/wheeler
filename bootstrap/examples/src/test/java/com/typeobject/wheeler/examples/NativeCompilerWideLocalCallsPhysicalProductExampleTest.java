package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for the complete direct wide-local call product. */
final class NativeCompilerWideLocalCallsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsEveryHelperAndClosesImportedCallRelocations() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.wide_local_calls");
    Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var sourceDecoder = expectedProgram.functions().stream()
        .filter(function -> function.name().equals(module.name() + "::wideLocalCallSource"))
        .findFirst()
        .orElseThrow();
    assertEquals(120, sourceDecoder.forward().size());

    var product = NativeCompilerPhysicalBatch.callable(module);

    long expectedInstructions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(14, product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(8, product.relocations());
    assertEquals(8, product.resolved());
  }
}
