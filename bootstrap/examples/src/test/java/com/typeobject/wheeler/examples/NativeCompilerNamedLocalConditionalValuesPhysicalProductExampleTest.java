package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct named conditional-value classifier products. */
final class NativeCompilerNamedLocalConditionalValuesPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesNamedLocalConditionalValuesByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler.named_local_conditional_values");
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
  }
}
