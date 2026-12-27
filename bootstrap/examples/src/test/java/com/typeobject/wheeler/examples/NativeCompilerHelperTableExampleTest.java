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
  void keepsTheEntryUnqualifiedWithoutAModuleHeader() throws Exception {
    // The entry sorts between the helpers. A stray separator would put it
    // first and shift both the function indices and the encoded length.
    String source = """
        classical class Names {
          private long zulu(long value) { return value; }
          private long alpha(long value) { return value; }

          entry void main() {
            long x = zulu(7);
            long y = alpha(x);
            assert(y == 7);
          }
        }
        """;
    byte[] expected = new WheelerCompiler().compileToBytecode(source);
    Program compiler = CompilerSources.minimalCompilerProgram();
    var writer = CompilerMachineRunner.singleSource(
        compiler, source.getBytes(StandardCharsets.UTF_8), expected.length);
    var before = writer.snapshot();
    writer.run();
    assertArrayEquals(expected, writer.hostOutput());

    while (writer.historySize() > 0) {
      writer.rewindOne();
    }
    assertEquals(before, writer.snapshot());
    writer.run();
    assertArrayEquals(expected, writer.hostOutput());
    assertNoPublication(compiler, source.replace("alpha", "zulu"));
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
    var writer = CompilerMachineRunner.singleSource(compiler, source.getBytes(StandardCharsets.UTF_8), artifact.length);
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
  void resolvesCallsAtBothEndsOfAFullTable() throws Exception {
    // The first helper calls the last. The last calls the second. The name
    // sort places all three at different positions from their function IDs.
    String source = helperSource(23, Map.of("omega", "eta(value)", "eta", "alpha(value)"));
    Program compiler = CompilerSources.minimalCompilerProgram();
    VirtualMachine writer = nativeWriter(compiler, source);
    CompilerMachineRunner.runWithoutRewindHistory(writer);

    Program expected = new WheelerCompiler().compileLibraryModuleFiles(
        Map.of("FullTable.w", source), "examples.two_helpers");
    assertArrayEquals(new BytecodeWriter().write(expected), writer.hostOutput());

    assertNoPublication(compiler, source.replace("return alpha(value);", "return missing(value);"));
    assertNoPublication(compiler, source.replace("long eta(", "long omega("));
  }

  @Test
  void rejectsTwentyFourthEntrylessHelperBeforePublication() throws Exception {
    assertNoPublication(CompilerSources.minimalCompilerProgram(), helperSource(24));
  }

  private static String helperSource(int count) {
    return helperSource(count, Map.of());
  }

  private static String helperSource(int count, Map<String, String> results) {
    StringBuilder members = new StringBuilder();
    for (int index = 0; index < count; index += 1) {
      String name = HELPER_NAMES[index];
      members.append("  public long ").append(name).append("(long value) {\n    return ")
          .append(results.getOrDefault(name, "value")).append(";\n  }\n\n");
    }

    return twoHelperSource(members.toString());
  }
}
