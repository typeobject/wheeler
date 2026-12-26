package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.InstructionForm.OperandRole;
import java.util.Map;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct imported call-form products. */
final class NativeCompilerCallFormsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesCallFormsByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.callable("wheeler.compiler.call_forms");
    var expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    var localFunctions = expectedProgram.functions().stream()
        .filter(function -> function.name().startsWith(module.name() + "::"))
        .toList();
    long expectedInstructions = localFunctions.stream()
        .mapToLong(function -> function.forward().size() + function.inverse().size())
        .sum();
    assertEquals(5, localFunctions.size());

    // A call to wideLocalCallStatement stays within this module. Only calls
    // whose targets live in another module need an imported relocation.
    long imported = localFunctions.stream()
        .flatMap(function -> function.forward().stream())
        .filter(instruction -> instruction.opcode().form().roles().contains(OperandRole.FUNCTION))
        .map(instruction -> expectedProgram.function(
            Math.toIntExact(instruction.operand(OperandRole.FUNCTION))))
        .filter(target -> !localFunctions.contains(target))
        .count();
    assertEquals(10, imported);

    var product = NativeCompilerPhysicalBatch.callable(module);
    assertEquals(localFunctions.size(), product.functions());
    assertEquals(expectedInstructions, product.instructions());
    assertEquals(1, product.callableCount());
    assertEquals(imported, product.relocations());
    assertEquals(imported, product.resolved());
    NativeCompilerPhysicalProductAssertions.assertCallables(
        CompilerSources.bootstrapModuleManifest(), Map.of(module.name(), expectedProgram),
        product.transport());
  }
}
