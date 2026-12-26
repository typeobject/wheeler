package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct named scalar-classifier products. */
final class NativeCompilerNamedScalarClassifiersPhysicalProductExampleTest {
  private static final List<String> MODULES = List.of(
      "wheeler.compiler.named_local_update_kinds",
      "wheeler.compiler.named_long_operations");

  @Tag("closure-evidence")
  @Test
  void compilesNamedScalarClassifiersByteForByte() throws Exception {
    for (String name : MODULES) {
      assertPhysicalProduct(name);
    }
  }

  private static void assertPhysicalProduct(String name) throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(name);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength(), name);
    assertArrayEquals(
        expected,
        Arrays.copyOf(product.transport(), expected.length),
        name);
  }
}
