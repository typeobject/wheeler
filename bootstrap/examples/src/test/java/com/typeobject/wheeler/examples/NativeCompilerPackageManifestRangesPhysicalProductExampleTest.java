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

/** Native evidence for quoted package-manifest ranges. */
final class NativeCompilerPackageManifestRangesPhysicalProductExampleTest {
  private static final String MODULE = "wheeler.compiler.packages.manifest_ranges";

  @Tag("closure-evidence")
  @Test
  void compilesManifestRangesByteForByte() throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(MODULE);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  @Test
  void executesInteriorStartAndLengthProjections() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(MODULE));
    sources.put("PackageManifestRangesExample.w", """
        module example.package_manifest_ranges;

        import wheeler.compiler.packages.manifest_ranges;

        classical class PackageManifestRangesExample {
          entry void main() {
            region tokens = new region(/* bytes= */ 96, /* allocations= */ 2);
            words starts = allocate(tokens, /* length= */ 2);
            words lengths = allocate(tokens, /* length= */ 2);
            set(starts, 0, 4);
            set(starts, 1, 20);
            set(lengths, 0, 6);
            set(lengths, 1, 10);
            assert(manifestQuotedStart(starts, 0) == 5);
            assert(manifestQuotedStart(starts, 1) == 21);
            assert(manifestQuotedLength(lengths, 0) == 4);
            assert(manifestQuotedLength(lengths, 1) == 8);
            drop(lengths);
            drop(starts);
            drop(tokens);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(
        sources, "example.package_manifest_ranges");

    new VirtualMachine(program).run();
  }
}
