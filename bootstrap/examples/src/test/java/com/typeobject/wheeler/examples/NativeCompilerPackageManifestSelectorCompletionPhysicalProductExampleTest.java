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

/** Native evidence for package-manifest selector completion. */
final class NativeCompilerPackageManifestSelectorCompletionPhysicalProductExampleTest {
  private static final String MODULE =
      "wheeler.compiler.packages.manifest_selector_completion";

  @Tag("closure-evidence")
  @Test
  void compilesManifestSelectorCompletionByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesEqualPrefixAndNonseparatorCompletion() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageManifestSelectorCompletionExample.w", """
        module example.package_manifest_selector_completion;

        import wheeler.compiler.packages.manifest_selector_completion;

        classical class PackageManifestSelectorCompletionExample {
          entry void main(borrow utf8 source) {
            assert(manifestSelectorRangeComplete(source, 1, 0, 3));
            assert(manifestSelectorRangeComplete(source, 0, 4, 3));
            assert(manifestSelectorRangeComplete(source, 0, 13, 3) == false);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_manifest_selector_completion");

    new VirtualMachine(
        program,
        "src src/Main srcx".getBytes(StandardCharsets.US_ASCII)).run();
  }
}
