package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.SourceModuleInspection;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.BootstrapModuleManifest;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Differential evidence for counted package-closure execution. */
final class NativeCompilerCountedClosureExecutionExampleTest {
  @Test
  void keepsSevenFrameExecutionOutOfTheCompilerAndItsLibrary() throws Exception {
    var tool = CompilerSources.sortedModuleNames();
    var library = CompilerSources.sortedModuleNames("library");
    var fixtures = CompilerSources.graphFiles();
    assertFalse(fixtures.isEmpty());

    for (var path : fixtures) {
      String fixture = SourceModuleInspection.inspect(Files.readAllBytes(path)).name();
      assertFalse(tool.contains(fixture), fixture);
      assertFalse(library.contains(fixture), fixture);
    }
  }

  @Test
  void reproducesASevenImportArtifactFromCountedArchiveColumns() throws Exception {
    assertCountedFixture(directFixture(), 58);
  }

  @Test
  void reproducesARedundantSevenModuleDagFromCountedColumns() throws Exception {
    assertCountedFixture(dagFixture(), 7);
  }

  @Test
  void reproducesThreeExecutableOwnersBesideFourConstants() throws Exception {
    assertCountedFixture(mixedFixture(), -1);
  }

  @Test
  void reproducesPrivateHelperEdgesBesideFourConstants() throws Exception {
    // c0 through c3 precede the gamma subtree in the root header. Sorting
    // ready leaves by name would emit alpha and beta before those constants.
    assertEquals(23_450_167, assertCountedFixture(privateHelperFixture(), -1));
  }

  @Test
  void rejectsAValidGraphThatDisagreesWithTheSourceHeader() throws Exception {
    Fixture fixture = dagFixture();
    var program = program();
    var graph = fixture.manifest();
    for (var imports : List.of(List.of("examples.zeta"),
        List.of("examples.beta", "examples.zeta"),
        List.of("examples.alpha", "examples.beta", "examples.zeta"))) {
      // Each manifest is rooted, acyclic and has all the right digests.
      // Only the exact import window of examples.eta differs.
      var modules = graph.modules().stream().map(module -> module.name().equals("examples.eta")
          ? new BootstrapModuleManifest.Module(
              module.name(), module.source(), module.identity(), imports)
          : module).toList();
      var wrong = new BootstrapModuleManifest(graph.profile(), graph.root(), graph.externals(), modules);
      var machine = VirtualMachine.withBinaryInput(
          program, framed(fixture.archive(), wrong.canonicalBytes()), 32_768);

      assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
      assertEquals(0, machine.global("order"));
      assertEquals(0, machine.global("published"));
      assertArrayEquals(new byte[32_768], machine.hostOutput());
    }
  }

  @Test
  void rejectsBrokenImportColumnsBeforeLinkingTheRoot() throws Exception {
    Fixture fixture = dagFixture();
    byte[] input = framed(fixture.archive(), fixture.manifest().canonicalBytes());

    // The first module is a leaf. Its empty window still starts at zero.
    // The first edge belongs to beta, so the root rank checks cannot see it.
    for (String mutation : List.of("set(firstImports, 0, 1);", "set(directImportCounts, 0, -1);",
        "set(importRanks, 0, 1);")) {
      var machine = VirtualMachine.withBinaryInput(program(mutation), input, 32_768);
      VmTrap trap = assertThrows(VmTrap.class,
          () -> CompilerMachineRunner.runWithoutRewindHistory(machine), mutation);
      assertEquals(VmTrap.Code.ASSERTION, trap.code());
      assertEquals(0, machine.global("published"));
      assertArrayEquals(new byte[32_768], machine.hostOutput());
    }
  }

  private static long assertCountedFixture(Fixture fixture, long outcome) throws Exception {
    VirtualMachine writer = VirtualMachine.withBinaryInput(
        program(),
        framed(fixture.archive(), fixture.manifest().canonicalBytes()),
        32_768);
    CompilerMachineRunner.runWithoutRewindHistory(writer);

    Program expectedProgram;
    if (outcome < 0) {
      expectedProgram = new WheelerCompiler().compileLibraryModuleFiles(
          fixture.sources(),
          "examples.root");
    } else {
      expectedProgram = new WheelerCompiler().compileModuleFiles(
          fixture.sources(),
          "examples.root");
    }
    byte[] expected = new BytecodeWriter().write(expectedProgram);
    assertArrayEquals(expected, writer.hostOutput());
    assertEquals(1, writer.global("published"));

    // Feed the same files to the shipped entry in the opposite order.
    // The fixture and compiler must agree on both library and tool roots.
    var windows = fixture.sources().values().stream().map(s -> s.getBytes(StandardCharsets.UTF_8))
        .toList().reversed();
    byte[] frame = outcome < 0 ? BootstrapCompilerInput.library(windows, 0)
        : BootstrapCompilerInput.sources(windows, 0);
    var machine = VirtualMachine.withBinaryInput(
        NativeCompilerBinaryInputExampleTest.serializedCompiler(), frame, expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(expected, machine.hostOutput());

    if (-1 < outcome) {
      VirtualMachine artifact = new VirtualMachine(
          new BytecodeReader().read(writer.hostOutput()));
      artifact.run();
      assertEquals(outcome, artifact.global("outcome"));
    }

    return writer.global("order");
  }

  private static Fixture directFixture() throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.put(
        "src/Two.w",
        "module examples.two; classical class Two { public const long TWO = 2; }");
    sources.put(
        "src/Three.w",
        "module examples.three; classical class Three { public const long THREE = 3; }");
    sources.put(
        "src/Five.w",
        "module examples.five; classical class Five { public const long FIVE = 5; }");
    sources.put(
        "src/Seven.w",
        "module examples.seven; classical class Seven { public const long SEVEN = 7; }");
    sources.put(
        "src/Eleven.w",
        "module examples.eleven; classical class Eleven { public const long ELEVEN = 11; }");
    sources.put(
        "src/Thirteen.w",
        "module examples.thirteen; classical class Thirteen { "
            + "public const long THIRTEEN = 13; }");
    sources.put(
        "src/Seventeen.w",
        "module examples.seventeen; classical class Seventeen { "
            + "public const long SEVENTEEN = 17; }");
    sources.put(
        "src/Root.w",
        "module examples.root; import examples.eleven; import examples.five; "
            + "import examples.seven; import examples.seventeen; "
            + "import examples.thirteen; import examples.three; import examples.two; "
            + "classical class Root { state long outcome = 0; entry void main() { "
            + "outcome += TWO; outcome += THREE; outcome += FIVE; outcome += SEVEN; "
            + "outcome += ELEVEN; outcome += THIRTEEN; outcome += SEVENTEEN; } }");

    return fixture(sources);
  }

  private static Fixture dagFixture() throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.put(
        "src/Alpha.w",
        "module examples.alpha; classical class Alpha { public const long ALPHA = 1; }");
    sources.put(
        "src/Beta.w",
        "module examples.beta; import examples.alpha; classical class Beta { "
            + "public const long BETA = ALPHA + 1; }");
    sources.put(
        "src/Gamma.w",
        "module examples.gamma; import examples.beta; classical class Gamma { "
            + "public const long GAMMA = BETA + 1; }");
    sources.put(
        "src/Delta.w",
        "module examples.delta; import examples.gamma; classical class Delta { "
            + "public const long DELTA = GAMMA + 1; }");
    sources.put(
        "src/Epsilon.w",
        "module examples.epsilon; import examples.delta; classical class Epsilon { "
            + "public const long EPSILON = DELTA + 1; }");
    sources.put(
        "src/Zeta.w",
        "module examples.zeta; import examples.epsilon; classical class Zeta { "
            + "public const long ZETA = EPSILON + 1; }");
    sources.put(
        "src/Eta.w",
        "module examples.eta; import examples.alpha; import examples.zeta; "
            + "classical class Eta { public const long ETA = ALPHA + ZETA; }");
    sources.put(
        "src/Root.w",
        "module examples.root; import examples.eta; classical class Root { "
            + "state long outcome = 0; entry void main() { outcome += ETA; } }");
    return fixture(sources);
  }

  private static Fixture privateHelperFixture() throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.put(
        "src/Alpha.w",
        "module examples.alpha; classical class Alpha { "
            + "public boolean alpha(long value) { return value == 1; } }");
    sources.put(
        "src/Beta.w",
        "module examples.beta; import examples.alpha; classical class Beta { "
            + "public boolean beta(long value) { return alpha(value); } }");
    sources.put(
        "src/Gamma.w",
        "module examples.gamma; import examples.beta; classical class Gamma { "
            + "public boolean gamma(long value) { return beta(value); } }");
    for (int index = 0; index < 4; index++) {
      sources.put(
          "src/C%d.w".formatted(index),
          "module examples.c%d; classical class C%d { public const long C%d = %d; }"
              .formatted(index, index, index, index + 2));
    }
    sources.put(
        "src/Root.w",
        "module examples.root; import examples.c0; import examples.c1; "
            + "import examples.c2; import examples.c3; import examples.gamma; "
            + "classical class Root { public boolean accepted(long value) { "
            + "if (value == C0) { return false; } if (value == C1) { return true; } "
            + "if (value == C2) { return false; } if (value == C3) { return true; } "
            + "return gamma(value); } }");
    return fixture(sources);
  }

  private static Fixture mixedFixture() throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.put(
        "src/Alpha.w",
        "module examples.alpha; classical class Alpha { "
            + "public boolean alpha(long value) { return value == 1; } }");
    sources.put(
        "src/Beta.w",
        "module examples.beta; classical class Beta { public const long BETA = 2; }");
    sources.put(
        "src/Delta.w",
        "module examples.delta; classical class Delta { public const long DELTA = 4; }");
    sources.put(
        "src/Epsilon.w",
        "module examples.epsilon; classical class Epsilon { "
            + "public boolean epsilon(long value) { return value == 5; } }");
    sources.put(
        "src/Gamma.w",
        "module examples.gamma; classical class Gamma { public const long GAMMA = 3; }");
    sources.put(
        "src/Theta.w",
        "module examples.theta; classical class Theta { "
            + "public boolean theta(long value) { return value == 8; } }");
    sources.put(
        "src/Zeta.w",
        "module examples.zeta; classical class Zeta { public const long ZETA = 6; }");
    sources.put(
        "src/Root.w",
        "module examples.root; import examples.alpha; import examples.beta; "
            + "import examples.delta; import examples.epsilon; import examples.gamma; "
            + "import examples.theta; import examples.zeta; classical class Root { "
            + "public boolean accepted(long value) { if (alpha(value)) { return true; } "
            + "if (epsilon(value)) { return false; } if (theta(value)) { return true; } "
            + "if (value == BETA) { return false; } if (value == DELTA) { return true; } "
            + "if (value == GAMMA) { return false; } return value == ZETA; } }");
    return fixture(sources);
  }

  private static Fixture fixture(Map<String, String> sources) throws Exception {
    MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
    List<BootstrapModuleManifest.Module> modules = new ArrayList<>();
    Map<String, byte[]> archiveSources = new LinkedHashMap<>();
    for (Map.Entry<String, String> entry : sources.entrySet()) {
      byte[] source = entry.getValue().getBytes(StandardCharsets.UTF_8);
      SourceModuleInspection.Header header = SourceModuleInspection.inspect(source);
      modules.add(new BootstrapModuleManifest.Module(
          header.name(),
          entry.getKey(),
          HexFormat.of().formatHex(sha256.digest(source)),
          header.imports()));
      archiveSources.put(entry.getKey(), source);
    }

    BootstrapModuleManifest manifest = new BootstrapModuleManifest(
        "bootstrap-1",
        "examples.root",
        List.of(),
        modules);
    byte[] archive = new PackageArchive().encode(
        new PackageManifestParser().parse("""
            schema: 1
            package:
              name: "examples.counted"
              version: "1.0.0"
              profile: "bootstrap-1"
            targets:
              - kind: "tool"
                name: "compiler"
                root: "src/Root.w"
                module: "examples.root"
                sources:
                  - "src"
                test: false
            dependencies: []
            capabilities: []
            """),
        archiveSources);
    return new Fixture(archive, manifest, sources);
  }

  static Program program() throws Exception {
    return program("");
  }

  private static Program program(String mutation) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    CoreSources.addBinaryClosure(sources);
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.closure.compiler_inputs"));
    sources.putAll(CompilerSources.graphClosure("wheeler.compiler.closure.small_executor"));

    String path = "NativeCountedClosure.w";
    String source = Files.readString(CompilerSources.FIXTURES.resolve(path));
    if (!mutation.isEmpty()) {
      String call = "GraphPlanExecution execution =";
      source = source.replace(call, mutation + "\n" + call);
    }

    sources.put(path, source);
    return new WheelerCompiler().compileModuleFiles(
        sources, "wheeler.conformance.compiler.counted_closure");
  }

  private static byte[] framed(byte[] archive, byte[] manifest) {
    ByteArrayOutputStream output = new ByteArrayOutputStream();
    writeU32(output, archive.length);
    output.writeBytes(archive);
    output.writeBytes(manifest);
    return output.toByteArray();
  }

  private static void writeU32(ByteArrayOutputStream output, int value) {
    output.write(value & 0xff);
    output.write(value >>> 8 & 0xff);
    output.write(value >>> 16 & 0xff);
    output.write(value >>> 24 & 0xff);
  }

  private record Fixture(
      byte[] archive,
      BootstrapModuleManifest manifest,
      Map<String, String> sources) {}
}
