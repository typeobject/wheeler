package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import java.io.ByteArrayOutputStream;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** One archive pass compares exact source words and the admitted Boolean consumer. */
final class NativeCompilerSourceWordsPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsExactWordsWithCompleteBodiesAndCallTargets() throws Exception {
    var comparable = NativeCompilerPhysicalBatch.WORDS.comparable();
    var prefix = new ByteArrayOutputStream();
    for (var module : comparable) {
      byte[] artifact = new BytecodeWriter().write(new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name()));
      assertTrue(artifact.length <= 32768, module.name() + " exceeds the retained module buffer");
      prefix.writeBytes(artifact);
    }
    var callable = NativeCompilerPhysicalBatch.WORDS.callable();
    Map<String, Program> references = new LinkedHashMap<>();
    for (var module : callable) {
      references.put(module.name(), new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name()));
    }
    var manifest = CompilerSources.bootstrapModuleManifest();

    var product = NativeCompilerPhysicalBatch.WORDS.compile();
    byte[] transport = product.transport();
    assertEquals(2, product.moduleCount());
    assertEquals(2, product.callableCount());
    assertEquals(prefix.size(), product.moduleLength());
    assertArrayEquals(prefix.toByteArray(), Arrays.copyOf(transport, prefix.size()));
    assertEquals(2, product.relocations());
    assertEquals(2, product.resolved());
    NativeCompilerPhysicalProductAssertions.assertCallables(manifest, references, transport);
  }
}
