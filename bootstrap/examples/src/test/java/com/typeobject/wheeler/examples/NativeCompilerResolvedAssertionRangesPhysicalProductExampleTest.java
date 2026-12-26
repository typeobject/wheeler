package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.io.ByteArrayOutputStream;
import java.util.Arrays;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** One archive pass compares complete Boolean assertion and signed ordering owners. */
final class NativeCompilerResolvedAssertionRangesPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesResolvedAssertionRangesByteForByte() throws Exception {
    var modules = NativeCompilerPhysicalBatch.ASSERTIONS.comparable();
    var expected = new ByteArrayOutputStream();
    for (var module : modules) {
      byte[] artifact = new BytecodeWriter().write(new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name()));
      assertTrue(artifact.length <= 32_768, module.name());
      expected.writeBytes(artifact);
    }

    var product = NativeCompilerPhysicalBatch.ASSERTIONS.compile();
    assertEquals(3, product.moduleCount());
    assertEquals(0, product.callableCount());
    assertEquals(expected.size(), product.moduleLength());
    assertArrayEquals(expected.toByteArray(), Arrays.copyOf(product.transport(), expected.size()));
  }
}
