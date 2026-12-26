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

/** Native evidence for canonical package-manifest bounds and completion. */
final class NativeCompilerPackageCanonicalProfilePhysicalProductExampleTest {
  private static final String MODULE = "wheeler.compiler.packages.canonical_profile";

  @Tag("closure-evidence")
  @Test
  void compilesCanonicalProfileByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesBoundsAndCompletion() throws Exception {
    executeBounds("name\n", true);
    executeBounds("name", false);
    executeBounds("", false);
  }

  private static void executeBounds(String input, boolean expected) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageCanonicalProfileExample.w", """
        module example.package_canonical_profile;

        import wheeler.compiler.packages.canonical_profile;

        classical class PackageCanonicalProfileExample {
          entry void main(borrow utf8 source) {
            assert(canonicalManifestBounds(source) == %s);
            assert(canonicalManifestComplete(4, 4, 3));
            assert(canonicalManifestComplete(3, 4, 3) == false);
            assert(canonicalManifestComplete(4, 4, 2) == false);
          }
        }
        """.formatted(expected));
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_canonical_profile");

    new VirtualMachine(program, input.getBytes(StandardCharsets.US_ASCII)).run();
  }
}
