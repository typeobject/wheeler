package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.Test;

/** Native byte parity for the direct manifest-syntax product. */
final class NativeCompilerManifestProductExampleTest {
  private static final String ASSERTIONS =
      "compiler/closure/syntax/ManifestAssertions.w";
  private static final String ASSERTIONS_MODULE =
      "wheeler.compiler.closure.manifest_assertions";
  private static final String PROFILE = "compiler/closure/syntax/ManifestProfile.w";
  private static final String PROFILE_MODULE = "wheeler.compiler.closure.manifest_profile";

  @Test
  void compilesPhysicalManifestAssertionsByteForByte() throws Exception {
    assertPhysicalLibrary(ASSERTIONS, ASSERTIONS_MODULE, "requireMetadata");
  }

  @Test
  void compilesPhysicalManifestProfileByteForByte() throws Exception {
    assertPhysicalLibrary(PROFILE, PROFILE_MODULE, "profileByte");
  }

  private static void assertPhysicalLibrary(
      String path, String module, String function) throws Exception {
    String source = CompilerSources.read(path);
    byte[] actual = NativeModuleCompilerHarness.compile(
        NativeModuleCompilerHarness.program(), List.of(), source);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(Map.of(path, source), module));

    assertArrayEquals(expected, actual);
    var decoded = new BytecodeReader().read(actual);
    assertEquals(module + "::" + function, decoded.functions().getFirst().name());
    assertEquals("$library", decoded.functions().getLast().name());
  }

  @Tag("closure-evidence")
  @Test
  void retainsManifestMetadataClassifiers() throws Exception {
    assertCountedPhysical(ASSERTIONS, ASSERTIONS_MODULE);
    assertCountedPhysical(PROFILE, PROFILE_MODULE);
  }

  @Tag("closure-evidence")
  @Test
  void compilesManifestSyntaxThroughDirectProducts() throws Exception {
    var module = NativeCompilerArchiveClosureProgram.PHYSICAL_MANIFEST_MODULE;
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals("wheeler.compiler.closure.manifest_syntax", module.name());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }

  private static void assertCountedPhysical(String path, String moduleName) throws Exception {
    var module = NativeCompilerPhysicalSelection.comparable(moduleName);
    byte[] expected = new BytecodeWriter().write(
        new WheelerCompiler().compileLibraryModuleFiles(
            CompilerSources.moduleClosure(module.name()), module.name()));

    var product = NativeCompilerPhysicalBatch.comparable(module);
    assertEquals(path, module.path());
    assertArrayEquals(expected, Arrays.copyOf(product.transport(), expected.length));
    assertEquals(expected.length, product.moduleLength());
  }
}
