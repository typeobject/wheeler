package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct borrowed-intrinsic shape products. */
final class NativeCompilerBorrowedIntrinsicShapesPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesBorrowedIntrinsicShapesByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler.borrowed_intrinsic_shapes");
    var expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(module.name()), module.name());
    byte[] expected = new BytecodeWriter().write(expectedProgram);
    assertEquals(8, expectedProgram.functions().size());
    assertEquals(128, expectedProgram.functions().get(5).forward().size());

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
  }
}
