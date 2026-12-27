package com.typeobject.wheeler.tools;

import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeFormat;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.PackageFormatException;
import com.typeobject.wheeler.packageformat.PackageManifest.Target;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** Checks which bytes the stages see and which outputs enter the example set. */
final class BootstrapExamplesTest {
  private static final String MAIN = "module b; import a; classical class Main {"
      + " entry void main() { assert(answer() == 42); } }";
  private static final String LIB = "module a; import c; classical class A {"
      + " public long answer() { return value(); } }";
  private static final String LEAF = "module c; classical class C { public long value() { return 42; } }";
  private static final Target TARGET = new Target(TargetKind.DEPLOYABLE, "example", "Main.w",
      "b", List.of("Main.w"));

  @TempDir Path temporary;

  @Test
  void framesOnlyTheReachableOriginalSourcesInModuleOrder() throws Exception {
    var dependencies = Map.of("A.w", LIB, "C.w", LEAF, "Unused.w", "module d; classical class D {}");
    var sources = Map.of("Main.w", MAIN.getBytes(UTF_8));
    var selected = BootstrapExamples.select(TARGET, sources, dependencies, Map.of("A.w", LIB));
    assertArrayEquals(BootstrapCompilerInput.sources(
        List.of(LIB.getBytes(UTF_8), MAIN.getBytes(UTF_8), LEAF.getBytes(UTF_8)), 1), selected.frame());
    var expected = new WheelerCompiler().compilePackageModuleFiles(
        Map.of("Main.w", MAIN), dependencies, "b");
    assertArrayEquals(new BytecodeWriter().write(expected), selected.reference());

    var changed = Map.of("A.w", LIB, "C.w", LEAF.replace("42", "41"));
    var other = BootstrapExamples.select(TARGET, sources, changed, Map.of("A.w", LIB));
    assertFalse(java.util.Arrays.equals(selected.frame(), other.frame()));
    assertThrows(IOException.class, () -> BootstrapExamples.exercise(
        "example", selected.reference(), other.reference()));
  }

  @Test
  void rejectsBadHeadersVisibilityAndIncompleteSelections() {
    var sources = Map.of("Main.w", MAIN.getBytes(UTF_8));
    var both = Map.of("A.w", LIB, "C.w", LEAF);
    for (var invalid : List.of(Map.of("A.w", LIB), Map.of("A.w", LIB, "C.w", LEAF, "D.w", LEAF),
        Map.of("A.w", LIB, "C.w", LEAF, "D.w", "classical class D {}"))) {
      assertThrows(CompilerException.class,
          () -> BootstrapExamples.select(TARGET, sources, invalid, both));
    }

    assertThrows(CompilerException.class,
        () -> BootstrapExamples.select(TARGET, sources, both, Map.of()));
    assertThrows(PackageFormatException.class, () -> BootstrapExamples.select(
        TARGET, Map.of("Main.w", new byte[] {(byte) 0xff}), both, both));
    assertThrows(IOException.class, () -> BootstrapExamples.select(
        TARGET, Map.of("Main.w", LEAF.getBytes(UTF_8)), both, both));
  }

  @Test
  void checksTheOriginalBytesBeforeExecutionAndRequiresSuccessfulReplay() throws Exception {
    byte[] good = artifact("checkpoint();");
    byte[] trap = artifact("assert(1 == 0);");
    assertThrows(IOException.class, () -> BootstrapExamples.exercise("example", good, trap));
    assertThrows(VmTrap.class, () -> BootstrapExamples.exercise("example", trap, trap));
    assertThrows(IOException.class, () -> BootstrapExamples.exercise("calibrationcompiler", good, good));

    byte[] commit = artifact("commit();");
    assertThrows(IOException.class, () -> BootstrapExamples.exercise("example", commit, commit));
    assertEquals(1, BootstrapExamples.exercise("calibrationcompiler", commit, commit).rewound());
    var result = BootstrapExamples.exercise("example", good, good);
    assertEquals(result.steps(), result.rewound());

    good[BytecodeFormat.HEADER_SIZE + Integer.BYTES] = 0;
    assertThrows(IOException.class, () -> BootstrapExamples.exercise("example", good, good));
  }

  @Test
  void refusesAChangedOrLinkedSeedBeforeOpeningTheOutput() throws Exception {
    Path seed = temporary.resolve("seed.wbc");
    Path output = temporary.resolve("stage2");
    byte[] original = artifact("checkpoint();");
    Files.write(seed, artifact("commit();"));
    String[] args = {output.toString(), seed.toString(), PackageProject.sha256(original)};
    IOException changed = assertThrows(IOException.class, () -> BootstrapExamples.main(args));
    assertTrue(changed.getMessage().contains("changed before execution"));
    assertFalse(Files.exists(output));

    Files.delete(seed);
    Files.createSymbolicLink(seed, Files.write(temporary.resolve("other.wbc"), original));
    assertThrows(IOException.class, () -> BootstrapExamples.main(args));
    assertFalse(Files.exists(output));
  }

  @Test
  void executesTheWorkflowOnlyAfterCheckingAllItsBytes() throws Exception {
    String source = """
        quantum class Example {
          state long sample = 0;
          qreg q = new qreg(1);
          entry void main() { prepare(q, 1); sample = measure(q); assert(sample == 1); }
        }
        """;
    var compiler = new WheelerCompiler();
    byte[] good = compiler.compileToBytecode(source);
    byte[] trap = compiler.compileToBytecode(source.replace("== 1", "== 0"));
    assertThrows(IOException.class, () -> BootstrapExamples.exercise("example", good, trap));
    assertThrows(VmTrap.class, () -> BootstrapExamples.exercise("example", trap, trap));

    var first = BootstrapExamples.exercise("example", good, good);
    assertTrue(first.report().matches("4 0 wheeler-state-vector discarded 1 sample=1 [0-9a-f]{64}"));
    assertEquals(first.report(), BootstrapExamples.exercise("example", good, good).report());
  }

  @Test
  void executesEveryPhysicalManifestTarget() throws Exception {
    Path output = temporary.resolve("references");
    var log = new ByteArrayOutputStream();
    BootstrapExamples.run(Path.of("."), output, null, new PrintStream(log));
    var lines = log.toString(UTF_8).lines().toList();
    var targets = PackageProject.load(Path.of("wheeler-examples")).manifest().targets();
    assertEquals(targets.stream().map(Target::name).toList(), lines.subList(1, lines.size() - 1)
        .stream().map(line -> line.substring(0, line.indexOf(' '))).toList());
    assertEquals(35, lines.stream().filter(line -> line.contains(" CLASSICAL ")).count());
    assertEquals(14, lines.stream().filter(line -> line.contains(" QUANTUM ")).count());
    assertEquals(3, lines.stream().filter(line -> line.contains(" HYBRID ")).count());
    assertFalse(lines.stream().anyMatch(line -> line.contains("deferred")));
    assertEquals(15, lines.stream().filter(line -> line.contains(" wheeler-state-vector ")).count());
    assertEquals(2, lines.stream().filter(line -> line.contains(" wheeler-dynamic-state-vector ")).count());
    assertTrue(lines.stream().anyMatch(line -> line.startsWith("adaptivephaseestimation QUANTUM ")
        && line.contains(" 4 0 wheeler-dynamic-state-vector discarded 0 measured=0 ")));
    assertTrue(lines.stream().anyMatch(line -> line.startsWith("quantumoptimizer HYBRID ")
        && line.matches(".* 12 0 wheeler-state-vector committed 0,1 accepted=1,bestCost=1,sample=1 "
            + "[0-9a-f]{64},[0-9a-f]{64}")));
    assertTrue(lines.stream().anyMatch(line -> line.startsWith("coherentoracle HYBRID ")));
    assertTrue(lines.stream().anyMatch(line -> line.startsWith("delegatedcomputation CLASSICAL ")));
    assertTrue(lines.getLast().startsWith("manifested 52 artifacts"));
    ArtifactSetManifest.verify(output);
    assertThrows(IOException.class,
        () -> BootstrapExamples.run(Path.of("."), output, null, new PrintStream(log)));
  }

  private static byte[] artifact(String body) {
    return new BytecodeWriter().write(new WheelerCompiler().compile(
        "classical class Example { entry void main() { " + body + " } }"));
  }
}
