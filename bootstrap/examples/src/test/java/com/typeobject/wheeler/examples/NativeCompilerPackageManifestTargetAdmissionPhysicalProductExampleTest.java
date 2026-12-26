package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** One archive pass compares complete target admission and its head, source, and tail owners. */
final class NativeCompilerPackageManifestTargetAdmissionPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsTargetAdmissionWithExactCallTargets() throws Exception {
    var coordinates = NativeCompilerPhysicalBatch.TARGET.comparable().getFirst();
    byte[] prefix = new BytecodeWriter().write(new WheelerCompiler().compileLibraryModuleFiles(
        CompilerSources.moduleClosure(coordinates.name()), coordinates.name()));
    var callable = NativeCompilerPhysicalBatch.TARGET.callable();
    Map<String, Program> references = new LinkedHashMap<>();
    for (var module : callable) {
      references.put(module.name(), new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name()));
    }
    var manifest = CompilerSources.bootstrapModuleManifest();

    var product = NativeCompilerPhysicalBatch.TARGET.compile();
    byte[] transport = product.transport();
    assertEquals(1, product.moduleCount());
    assertEquals(5, product.callableCount());
    assertEquals(prefix.length, product.moduleLength());
    assertArrayEquals(prefix, Arrays.copyOf(transport, prefix.length));
    assertEquals(35, product.relocations());
    assertEquals(35, product.resolved());
    NativeCompilerPhysicalProductAssertions.assertCallables(manifest, references, transport);
  }
}
