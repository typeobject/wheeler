package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for focused forwarding-result products. */
final class NativeCompilerForwardedHelperResultKindsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesForwardedHelperResultKindsByteForByte() throws Exception {
    assertPhysicalProduct("wheeler.compiler.forwarded_helper_result_kinds");
  }

  @Tag("closure-evidence")
  @Test
  void compilesForwardedHelperResultStatementsByteForByte() throws Exception {
    assertPhysicalProduct("wheeler.compiler.forwarded_helper_result_statements");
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
