package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Opcode;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct early-return classifiers. */
final class NativeCompilerEarlyReturnKindsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesEarlyReturnKindsByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler.early_return_kinds");
    var expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    byte[] expected = new BytecodeWriter().write(expectedProgram);

    var classifier = expectedProgram.functions().get(1);
    assertEquals("wheeler.compiler.early_return_kinds::earlyReturnStatement", classifier.name());
    assertEquals(Opcode.CALL_VALUE, classifier.forward().get(2).opcode());

    var localCount = expectedProgram.functions().get(2);
    assertEquals("wheeler.compiler.early_return_kinds::sourceEarlyReturnLocalCount",
        localCount.name());
    assertEquals(Opcode.CALL_VALUE, localCount.forward().get(37).opcode());
    assertEquals(4, localCount.forward().get(39).operands().get(1));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
  }
}
