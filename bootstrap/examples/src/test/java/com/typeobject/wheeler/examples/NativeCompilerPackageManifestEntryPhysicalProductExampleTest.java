package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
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

/** Physical evidence for complete dependency and capability entry publication. */
final class NativeCompilerPackageManifestEntryPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void retainsEntriesCapacitiesAndCoordinatesWithExactCallTargets() throws Exception {
    var comparable = NativeCompilerPhysicalBatch.ENTRIES.comparable();
    var callable = NativeCompilerPhysicalBatch.ENTRIES.callable();
    ByteArrayOutputStream prefix = new ByteArrayOutputStream();
    for (var module : comparable) {
      prefix.writeBytes(new BytecodeWriter().write(
          new WheelerCompiler().compileLibraryModuleFiles(
              CompilerSources.moduleClosure(module.name()), module.name())));
    }
    Map<String, Program> references = new LinkedHashMap<>();
    for (var module : callable) {
      references.put(module.name(), new WheelerCompiler().compileLibraryModuleFiles(
          CompilerSources.moduleClosure(module.name()), module.name()));
    }
    var manifest = CompilerSources.bootstrapModuleManifest();

    var product = NativeCompilerPhysicalBatch.ENTRIES.compile();
    byte[] transport = product.transport();
    assertEquals(comparable.size(), product.moduleCount());
    assertEquals(callable.size(), product.callableCount());
    assertEquals(prefix.size(), product.moduleLength());
    assertArrayEquals(prefix.toByteArray(), Arrays.copyOf(transport, prefix.size()));
    assertEquals(29, product.relocations());
    assertEquals(29, product.resolved());
    NativeCompilerPhysicalProductAssertions.assertCallables(manifest, references, transport);

    byte[] misbound = transport.clone();
    int lastTarget = misbound.length - 9;
    assertTrue(0 < Byte.toUnsignedInt(misbound[lastTarget]));
    misbound[lastTarget] -= 1;
    assertThrows(AssertionError.class,
        () -> NativeCompilerPhysicalProductAssertions.assertCallables(manifest, references, misbound));
  }
}
