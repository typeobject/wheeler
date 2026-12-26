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

/** Native evidence for canonical package-manifest token-window state. */
final class NativeCompilerPackageCanonicalTokenStatePhysicalProductExampleTest {
  private static final String MODULE = "wheeler.compiler.packages.canonical_token_state";

  @Tag("closure-evidence")
  @Test
  void compilesCanonicalTokenStateByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesAdvanceAndStopState() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageCanonicalTokenStateExample.w", """
        module example.package_canonical_token_state;

        import wheeler.compiler.packages.canonical_token_state;

        classical class PackageCanonicalTokenStateExample {
          entry void main() {
            assert(canonicalProjectedToken(true, 4, 5) == 5);
            assert(canonicalProjectedToken(false, 4, 5) == 4);
            assert(canonicalProjectedTokenLimit(true, 4, 9) == 9);
            assert(canonicalProjectedTokenLimit(false, 4, 9) == 4);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_canonical_token_state");

    new VirtualMachine(program).run();
  }
}
