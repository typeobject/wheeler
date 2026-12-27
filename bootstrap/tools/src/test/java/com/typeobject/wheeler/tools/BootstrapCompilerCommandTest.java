package com.typeobject.wheeler.tools;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeException;
import com.typeobject.wheeler.core.bytecode.BytecodeFormat;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits.HostExecution;
import com.typeobject.wheeler.packageformat.BootstrapCompilerOptions;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageFormatException;
import com.typeobject.wheeler.packageformat.PackageLock;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifest.Dependency;
import com.typeobject.wheeler.packageformat.PackageManifest.DependencyKind;
import com.typeobject.wheeler.packageformat.PackageManifest.Target;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** Checks the locked compiler boundary without paying for a full rebuild per rejection. */
final class BootstrapCompilerCommandTest {
  private static final String ROOT = "wheeler.compiler.main";
  private static final String INPUT = "borrow byteview input, borrow mut bytes output";
  private static final String COPY = "setByte(output, 0, input[0]); setOutputLength(output, 1);";
  private final ByteArrayOutputStream log = new ByteArrayOutputStream();
  private final PrintStream messages = new PrintStream(log);

  @TempDir Path temporary;

  @Test
  void derivesThePackedTargetAndNeverReplacesAnEarlierStage() throws Exception {
    Path output = workspace();
    String[] args = {"bootstrap-compiler", temporary.toString(), "--output", output.toString()};
    assertEquals(0, Wheeler.execute(args, messages, messages));

    byte[] first = Files.readAllBytes(output);
    assertArrayEquals(artifact(ROOT, INPUT), first);
    String report = log.toString(StandardCharsets.UTF_8);
    assertTrue(report.contains("compiler " + PackageProject.sha256(first)));
    assertTrue(report.contains("options=" + BootstrapCompilerPolicy.load(temporary).options().identity()));
    assertThrows(IOException.class, () -> Wheeler.execute(args, messages, messages));
    assertThrows(IOException.class, () -> PackageProject.writeNewAtomically(output, new byte[1]));
    assertArrayEquals(first, Files.readAllBytes(output));
  }

  @Test
  void failsBeforeOpeningAnOutputOnMismatchedBytesOrSeeds() throws Exception {
    Path output = workspace();
    Path seed = Files.write(temporary.resolve("seed.wbc"), artifact(ROOT, INPUT));
    Path expected = Files.copy(seed, temporary.resolve("expected.wbc"));
    String[] args = {"bootstrap-compiler", temporary.toString(), "--output", output.toString(),
        "--seed", seed.toString(), "--compare", expected.toString()};

    // This seed copies the first frame byte. A comparison cannot turn
    // that single byte into the host's reference artifact.
    IOException mismatch = assertThrows(IOException.class,
        () -> Wheeler.execute(args, messages, messages));
    assertTrue(mismatch.getMessage().contains("differ at byte 0"));
    assertFalse(Files.exists(output));

    Files.write(expected, new byte[] {42});
    assertThrows(BytecodeException.class, () -> Wheeler.execute(args, messages, messages));
    Files.delete(expected);
    Files.createSymbolicLink(expected, seed);
    assertThrows(IOException.class, () -> Wheeler.execute(args, messages, messages));
    assertFalse(Files.exists(output));
    assertArrayEquals(artifact(ROOT, INPUT), Files.readAllBytes(seed));
  }

  @Test
  void requiresBothSeedArgumentsAndRejectsDanglingOutputs() throws Exception {
    Path output = temporary.resolve("absent.wbc");
    String[] args = {"bootstrap-compiler", ".", "--output", output.toString(), "--seed", "seed"};
    assertEquals(2, Wheeler.execute(args, messages, messages));
    assertTrue(log.toString(StandardCharsets.UTF_8).contains("--compare"));

    Path missing = temporary.resolve("missing");
    Files.createSymbolicLink(output, missing);
    assertThrows(IOException.class,
        () -> Wheeler.execute(Arrays.copyOf(args, 4), messages, messages));
    assertTrue(Files.isSymbolicLink(output));
    assertFalse(Files.exists(missing));
  }

  @Test
  void refusesChangedLibraryAndPolicy() throws Exception {
    Path output = workspace();
    String[] args = {"bootstrap-compiler", temporary.toString(), "--output", output.toString()};
    Path options = temporary.resolve("bootstrap/compiler").resolve(BootstrapCompilerOptions.FILE_NAME);
    String canonical = Files.readString(options);
    Files.writeString(options, canonical + "\n");
    assertThrows(IOException.class, () -> Wheeler.execute(args, messages, messages));

    Files.writeString(options, canonical);
    Files.writeString(temporary.resolve("wheeler-core/Core.w"), "module core; classical class Changed {}");
    assertThrows(PackageFormatException.class, () -> Wheeler.execute(args, messages, messages));
    assertFalse(Files.exists(output));
  }

  @Test
  void rejectsACompatibleRangeEvenWhenTheLockSelectsTheInstalledVersion() throws Exception {
    rejectWorkspace(workspace("^1.0.0", false, false));
  }

  @Test
  void rejectsAnExtraLibraryBeforeBindingEitherRoot() throws Exception {
    rejectWorkspace(workspace("=1.0.0", true, false));
  }

  @Test
  void rejectsATestToolWithTheCompilerNameAndSignature() throws Exception {
    rejectWorkspace(workspace("=1.0.0", false, true));
  }

  private void rejectWorkspace(Path output) {
    String[] args = {"bootstrap-compiler", temporary.toString(), "--output", output.toString()};
    assertThrows(IOException.class, () -> Wheeler.execute(args, messages, messages));
    assertFalse(Files.exists(output));
  }

  @Test
  void enforcesThePhysicalHostBudgetAndOutputSize() throws Exception {
    Path output = workspace();
    Path limits = temporary.resolve("bootstrap/compiler").resolve(BootstrapCompilerLimits.FILE_NAME);
    Files.writeString(limits, Files.readString(limits).replace("4000000000", "4000000001"));
    rejectWorkspace(output);

    var program = BootstrapCompilerCommand.compiler(artifact(ROOT, INPUT));
    BootstrapCompilerPolicy.check(program, 4_194_304);
    assertThrows(IOException.class, () -> BootstrapCompilerPolicy.check(program, 4_194_305));
  }

  @Test
  void rejectsWrongEntryEffectsAndNoncanonicalBytes() {
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.compiler(artifact("other", INPUT)));
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.compiler(artifact(ROOT, "")));
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.compiler(
        artifact(ROOT, "borrow utf8 input, borrow mut bytes output")));

    // The reader accepts an optional manifest. Only the canonical writer
    // requires its directory bit, so checking decoded programs misses this.
    byte[] bytes = artifact(ROOT, INPUT);
    bytes[BytecodeFormat.HEADER_SIZE + Integer.BYTES] = 0;
    new BytecodeReader().read(bytes);
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.compiler(bytes));
  }

  @Test
  void reportsSectionOffsetsFromTheReferenceEvenForShortOutput() throws Exception {
    byte[] reference = artifact(ROOT, INPUT);
    var header = ByteBuffer.wrap(reference).order(ByteOrder.LITTLE_ENDIAN);
    int start = Math.toIntExact(header.getLong(
        BytecodeFormat.HEADER_SIZE + BytecodeFormat.DIRECTORY_SECTION_OFFSET));
    BootstrapCompilerCommand.compare(reference, reference.clone());

    byte[] partial = Arrays.copyOf(reference, start + 3);
    IOException shortFile = assertThrows(IOException.class,
        () -> BootstrapCompilerCommand.compare(reference, partial));
    assertTrue(shortFile.getMessage().contains("byte " + partial.length + " (section 1 + 3)"));
    IOException trailing = assertThrows(IOException.class, () -> BootstrapCompilerCommand.compare(
        reference, Arrays.copyOf(reference, reference.length + 1)));
    assertTrue(trailing.getMessage().contains("byte " + reference.length + " (header"));
  }

  @Test
  void checksTheTransitionBudgetBeforeEachStepAndHonorsInterruption() throws Exception {
    var seed = BootstrapCompilerCommand.compiler(artifact(ROOT, INPUT));
    byte[] input = {42};
    long count = seed.function(seed.entryFunctionId()).forward().size();
    var exact = new HostExecution(1, count);
    var compiled = BootstrapCompilerCommand.rebuild(seed, input, exact);
    assertArrayEquals(input, compiled.artifact());
    assertEquals(count, compiled.transitions());

    var shortRun = new HostExecution(1, count - 1);
    assertThrows(IOException.class,
        () -> BootstrapCompilerCommand.rebuild(seed, input, shortRun));

    Thread.currentThread().interrupt();
    try {
      IOException stopped = assertThrows(IOException.class,
          () -> BootstrapCompilerCommand.rebuild(seed, input, exact));
      assertTrue(stopped.getMessage().contains("after 0 committed transitions"));
    } finally {
      Thread.interrupted();
    }
  }

  private static String source(String name, String arguments) {
    return "module " + name + "; classical class Tool { entry void main(" + arguments + ") {"
        + (arguments.equals(INPUT) ? COPY : "") + "} }";
  }

  private static byte[] artifact(String module, String arguments) {
    var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    return new BytecodeWriter().write(compiler.compileModuleFiles(
        Map.of("Tool.w", source(module, arguments)), module));
  }

  private Path workspace() throws IOException {
    return workspace("=1.0.0", false, false);
  }

  private Path workspace(String constraint, boolean extraLibrary, boolean test) throws IOException {
    Path config = Files.createDirectories(temporary.resolve("bootstrap/compiler"));
    for (String file : List.of(BootstrapCompilerLimits.FILE_NAME, BootstrapCompilerOptions.FILE_NAME)) {
      Files.copy(Path.of("bootstrap/compiler", file), config.resolve(file));
    }

    Path library = Files.createDirectory(temporary.resolve("wheeler-core"));
    var primary = new Target(TargetKind.LIBRARY, "library", "Core.w", "core", List.of("Core.w"));
    var other = new Target(TargetKind.LIBRARY, "other", "Other.w", "other", List.of("Other.w"));
    if (extraLibrary) {
      Files.writeString(library.resolve("Other.w"), "module other; classical class Other {}");
    }

    var core = new PackageManifest("wheeler.core", "1.0.0", "bootstrap-1",
        extraLibrary ? List.of(primary, other) : List.of(primary), List.of(), List.of());
    Files.write(library.resolve("wheeler.package.yaml"), core.canonicalBytes());
    Files.writeString(library.resolve("Core.w"), "module core; classical class Core {}");
    byte[] archive = PackageProject.load(library).archive();

    Path root = Files.createDirectory(temporary.resolve("wheeler-compiler"));
    var tool = new PackageManifest("wheeler.compiler", "1.0.0", "bootstrap-1",
        List.of(new Target(TargetKind.TOOL, "compiler", "Tool.w", ROOT, List.of("Tool.w"), test)),
        List.of(new Dependency(DependencyKind.NORMAL, core.name(), constraint)), List.of());
    Files.write(root.resolve("wheeler.package.yaml"), tool.canonicalBytes());
    Files.writeString(root.resolve("Tool.w"), source(ROOT, INPUT));

    var entry = new PackageLock.Entry(core.name(), core.version(), "11".repeat(32),
        "22".repeat(32), new PackageArchive().identity(archive), core.identity(), List.of());
    var lock = new PackageLock(PackageLock.SCHEMA_VERSION, tool.identity(), List.of(entry));
    Files.writeString(root.resolve(PackageLock.FILE_NAME), lock.canonicalText());
    return temporary.resolve("compiler.wbc");
  }
}
