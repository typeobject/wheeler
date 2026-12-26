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

/** Native evidence for package-manifest selector prefix comparison. */
final class NativeCompilerPackageManifestSelectorPrefixPhysicalProductExampleTest {
  private static final String MODULE = "wheeler.compiler.packages.manifest_selector_prefix";

  @Tag("closure-evidence")
  @Test
  void compilesManifestSelectorPrefixByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesEqualAndMismatchedPrefixes() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageManifestSelectorPrefixExample.w", """
        module example.package_manifest_selector_prefix;

        import wheeler.compiler.packages.manifest_selector_prefix;

        classical class PackageManifestSelectorPrefixExample {
          entry void main(borrow utf8 source) {
            assert(manifestSelectorPrefixSame(source, 0, 3, 4));
            assert(manifestSelectorPrefixSame(source, 0, 3, 8) == false);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_manifest_selector_prefix");

    new VirtualMachine(program, "src src lib".getBytes(StandardCharsets.US_ASCII)).run();
  }
}
