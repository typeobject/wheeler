package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for focused signed-return statement products. */
final class NativeCompilerSignedReturnStatementProductsExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesSignedReturnStatementsByteForByte() throws Exception {
    assertPhysicalProduct("wheeler.compiler.signed_return_statements");
  }

  @Tag("closure-evidence")
  @Test
  void compilesResolvedLocalReturnStatementsByteForByte() throws Exception {
    assertPhysicalProduct("wheeler.compiler.resolved_local_return_statements");
  }

  @Tag("closure-evidence")
  @Test
  void compilesResolvedLocalResultKindsByteForByte() throws Exception {
    assertPhysicalProduct("wheeler.compiler.resolved_local_result_kinds");
  }

  private static void assertPhysicalProduct(String moduleName) throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(moduleName);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(expected.length, product.moduleLength());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
  }
}
