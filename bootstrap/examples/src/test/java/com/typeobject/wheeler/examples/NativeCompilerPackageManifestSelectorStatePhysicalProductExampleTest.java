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

/** Native evidence for package-manifest selector scalar state. */
final class NativeCompilerPackageManifestSelectorStatePhysicalProductExampleTest {
  private static final String MODULE = "wheeler.compiler.packages.manifest_selector_state";

  @Tag("closure-evidence")
  @Test
  void compilesManifestSelectorStateByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesLengthAndEqualityStates() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageManifestSelectorStateExample.w", """
        module example.package_manifest_selector_state;

        import wheeler.compiler.packages.manifest_selector_state;

        classical class PackageManifestSelectorStateExample {
          entry void main() {
            assert(manifestSelectorLengthKind(3, 2) == -1);
            assert(manifestSelectorLengthKind(2, 3) == 0);
            assert(manifestSelectorLengthKind(3, 3) == 1);
            assert(manifestSelectorSame(true, 97, 97));
            assert(manifestSelectorSame(true, 96, 97) == false);
            assert(manifestSelectorSame(true, 98, 97) == false);
            assert(manifestSelectorSame(false, 97, 97) == false);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_manifest_selector_state");

    new VirtualMachine(program).run();
  }
}
