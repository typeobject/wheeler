package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native evidence for direct semantic-version coordinate products. */
final class NativeCompilerSemverCoordinatesPhysicalProductExampleTest {
  @Tag("closure-evidence")
  @Test
  void compilesSemverCoordinatesByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler.packages.semver_coordinates");
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesBoundedSemverCoordinates() throws Exception {
    String coordinates = CompilerSources.read("compiler/packages/semver/SemverCoordinates.w");
    String root = """
        module example.semver_coordinates;

        import wheeler.compiler.packages.semver_coordinates;

        classical class SemverCoordinateExample {
          entry void main(borrow utf8 source) {
            assert(semverCoreComponent(source, 0, 16, 0) == 10);
            assert(semverCoreComponent(source, 0, 16, 1) == 20);
            assert(semverCoreComponent(source, 0, 16, 2) == 30);
            long prerelease = semverPrereleaseStart(source, 0, 16);
            assert(prerelease == 9);
            long firstEnd = semverIdentifierEnd(source, prerelease, 16);
            assert(firstEnd == 14);
            assert(semverIdentifierEnd(source, firstEnd + 1, 16) == 16);
          }
        }
        """;
    var sources = new LinkedHashMap<String, String>();
    sources.put("SemverCoordinates.w", coordinates);
    sources.put("SemverCoordinateExample.w", root);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.semver_coordinates");
    var machine = new VirtualMachine(
        program, "10.20.30-alpha.7".getBytes(StandardCharsets.US_ASCII));

    machine.run();
  }
}
