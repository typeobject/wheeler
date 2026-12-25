package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerSelfSourceExampleTest.assertCompilerLibrary;
import static com.typeobject.wheeler.examples.NativeCompilerSelfSourceExampleTest.assertImportedConstantCompilerLibrary;
import static com.typeobject.wheeler.examples.NativeCompilerSelfSourceExampleTest.assertNoPublication;
import static com.typeobject.wheeler.examples.NativeCompilerSelfSourceExampleTest.nativeWriter;
import static com.typeobject.wheeler.examples.NativeCompilerSelfSourceExampleTest.twoHelperSource;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Differential evidence for bounded native scalar helper tables. */
final class NativeCompilerHelperTableExampleTest {
  private static final String[] HELPER_NAMES = {
      "omega", "alpha", "theta", "beta", "zeta", "gamma", "sigma", "delta", "kappa", "lambda", "iota", "mu", "nu", "xi", "omicron", "pi", "rho", "tau", "upsilon", "phi", "chi", "psi", "eta", "omegaTwo"
  };

  @Test
  void compilesCanonicalHelperAbiByteForByte() throws Exception {
    Program decoded = assertCompilerLibrary(
        "compiler/syntax/helpers/HelperAbi.w",
        "wheeler.compiler.helper_abi");
    assertEquals("$library", decoded.functions().getFirst().name());
  }

  @Test
  void compilesCanonicalHelperSignaturesByteForByte() throws Exception {
    Program decoded = assertImportedConstantCompilerLibrary(
        "compiler/syntax/helpers/HelperSignatures.w",
        "wheeler.compiler.helper_signatures");
    assertEquals(
        "wheeler.compiler.helper_signatures::parameterCountForHelper",
        decoded.functions().getFirst().name());
    assertEquals(10, decoded.functions().size());
    assertEquals("$library", decoded.functions().getLast().name());
  }

  @Test
  void placesHelperCodeAndTypesInDeclarationOrder() throws Exception {
    // A void helper has a return instruction and no result type. Put it
    // between two value helpers so either offset error shows up in next().
    String source = twoHelperSource("""
          public boolean ready(long value) { return value == 7; }
          public void check() {}
          public long next(long value) { return value + 1; }
        """);
    Program expected = new WheelerCompiler().compileLibraryModuleFiles(
        Map.of("Mixed.w", source), "examples.two_helpers");
    byte[] artifact = new BytecodeWriter().write(expected);

    Program compiler = CompilerSources.minimalCompilerProgram();
    var writer = new VirtualMachine(compiler, source.getBytes(StandardCharsets.UTF_8), artifact.length);
    writer.run();
    assertArrayEquals(artifact, writer.hostOutput());
  }

  @Test
  void compilesTwentyThreeEntrylessHelpersByteForByte() throws Exception {
    Program compiler = CompilerSources.minimalCompilerProgram();
    String source = helperSource(23);
    VirtualMachine writer = nativeWriter(compiler, source);
    CompilerMachineRunner.runWithoutRewindHistory(writer);

    Program expected = new WheelerCompiler().compileLibraryModuleFiles(
        Map.of("TwentyThreeHelpers.w", source),
        "examples.two_helpers");
    byte[] artifact = writer.hostOutput();
    assertArrayEquals(new BytecodeWriter().write(expected), artifact);
    Program decoded = new BytecodeReader().read(artifact);
    assertEquals("examples.two_helpers::omega", decoded.functions().getFirst().name());
    assertEquals("examples.two_helpers::eta", decoded.functions().get(22).name());
    assertEquals("$library", decoded.functions().getLast().name());
  }

  @Test
  void rejectsTwentyFourthEntrylessHelperBeforePublication() throws Exception {
    assertNoPublication(CompilerSources.minimalCompilerProgram(), helperSource(24));
  }

  private static String helperSource(int count) {
    StringBuilder members = new StringBuilder();
    for (int index = 0; index < count; index += 1) {
      members.append("  public long ")
          .append(HELPER_NAMES[index])
          .append("(long value) {\n    return value;\n  }\n\n");
    }
    return twoHelperSource(members.toString());
  }
}
