package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.Arrays;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for package-manifest target source coordinates. */
final class NativeCompilerPackageManifestTargetSourceCoordinatesPhysicalProductExampleTest {
  private static final String MODULE =
      "wheeler.compiler.packages.manifest_target_source_coordinates";

  @Tag("closure-evidence")
  @Test
  void compilesManifestTargetSourceCoordinatesByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesManifestTargetSourceCoordinates() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageManifestTargetSourceCoordinatesExample.w", """
        module example.package_manifest_target_source_coordinates;

        import wheeler.compiler.packages.manifest_target_source_coordinates;

        classical class PackageManifestTargetSourceCoordinatesExample {
          entry void main() {
            region arena = new region(16, 2);
            words starts = allocate(arena, 1);
            words lengths = allocate(arena, 1);
            set(starts, 0, 41);
            set(lengths, 0, 13);
            assert(manifestTargetSourceStart(starts, 0) == 42);
            assert(manifestTargetSourceLength(lengths, 0) == 11);
            drop(lengths);
            drop(starts);
            drop(arena);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_manifest_target_source_coordinates");

    new VirtualMachine(program).run();
  }
}
