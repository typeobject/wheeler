package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for the complete direct assignment-call syntax product. */
final class NativeCompilerAssignmentCallSyntaxPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsEveryHelperAndRelocatesTheRecursiveCallGraph() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler.assignment_call_syntax");
    Program expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var classifier = expectedProgram.functions().stream()
        .filter(function -> function.name().equals(module.name() + "::classifyArguments"))
        .findFirst()
        .orElseThrow();
    assertEquals(75, classifier.forward().size());

    var product = NativeCompilerPhysicalBatch.callable(module);

    long expectedInstructions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(12, product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(5, product.relocations());
    assertEquals(5, product.resolved());
  }
}
