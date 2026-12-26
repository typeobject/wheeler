package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct comparison-operand classifier products. */
final class NativeCompilerNamedReturnComparisonOperandsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesNamedReturnComparisonOperandsByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler.named_return_comparison_operands");
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
  }
}
