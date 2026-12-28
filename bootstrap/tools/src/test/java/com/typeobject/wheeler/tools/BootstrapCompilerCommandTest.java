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
  private static final String COPY = "setByte(output, 0, input[0]); setOutputLength(output, 1);"
      + " verification = 1; finalCursor = 1;";
  private static final String STATE = "state long finalCursor = 0; state long codeStart = 0;"
      + " state long verification = 0;";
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
    Path seed = Files.write(temporary.resolve("seed.wbc"), headerSeed(COPY));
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
    assertArrayEquals(headerSeed(COPY), Files.readAllBytes(seed));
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
  void requiresFreshPublicationStateBeforeCallingTheSeed() {
    var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    String text = source(ROOT, INPUT).replace(COPY, "assert(false);");
    for (String state : List.of("", STATE.replace("verification = 0", "verification = 1"),
        STATE.replace("codeStart", "unknown"), STATE.replace("finalCursor", "other"))) {
      byte[] bad = new BytecodeWriter().write(compiler.compileModuleFiles(
          Map.of("Tool.w", text.replace(STATE, state)), ROOT));
      IOException error = assertThrows(IOException.class, () -> BootstrapCompilerCommand.compiler(bad));
      assertTrue(error.getMessage().contains("publication state"));
    }
  }

  @Test
  void refusesMissingPinsAndChangedPhysicalInputs() throws Exception {
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(new String[6]));
    Path output = workspace();
    Path tool = temporary.resolve("wheeler-compiler");
    Path lock = tool.resolve(PackageLock.FILE_NAME);
    String original = Files.readString(lock);
    String identity = PackageFiles.load(tool).manifest().identity();
    Files.writeString(lock, original.replace(identity, "0".repeat(64)));
    rejectWorkspace(output);

    Files.writeString(lock, original);
    Path path = tool.resolve("Tool.w");
    Files.createSymbolicLink(path, Files.move(path, temporary.resolve("saved.w")));
    rejectWorkspace(output);
    Files.delete(path);
    Files.createDirectory(path);
    assertThrows(IOException.class, () -> PhysicalEvidenceFile.read(path, false, 64, "seed"));
    assertThrows(IOException.class, () -> PhysicalEvidenceFile.read(lock, false, 64, "lock"));
    assertFalse(Files.exists(output));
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

  @Test
  void checksAllRecoveryPinsBeforeRebuilding() throws Exception {
    Path output = workspace();
    var inputs = BootstrapCompilerCommand.Inputs.load(temporary, output);
    var seed = Files.write(temporary.resolve("seed.wbc"), headerSeed("assert(false);"));
    String digest = PackageProject.sha256(Files.readAllBytes(seed));
    String frame = PackageProject.sha256(inputs.frame(BootstrapStageZero::headers));
    String lock = inputs.lock().identity();
    String changed = "0".repeat(64);

    for (var pins : List.of(new BootstrapCompilerCommand.Pins(changed, frame, lock),
        new BootstrapCompilerCommand.Pins(digest, frame, changed),
        new BootstrapCompilerCommand.Pins(digest, changed, lock))) {
      IOException failure = assertThrows(IOException.class, () -> BootstrapCompilerCommand.recover(
          temporary, output, seed, seed, pins, messages));
      assertTrue(failure.getMessage().contains("changed before"));
      assertFalse(Files.exists(output));
    }

    var original = new BootstrapCompilerCommand.Pins(digest, frame, lock);
    Path changedReference = Files.write(temporary.resolve("changed.wbc"), artifact(ROOT, INPUT));
    IOException mismatch = assertThrows(IOException.class, () -> BootstrapCompilerCommand.recover(
        temporary, output, seed, changedReference, original, messages));
    assertTrue(mismatch.getMessage().contains("reference changed"));
    assertFalse(Files.exists(output));

    // A fresh tool archive can still satisfy a lock on the same manifest.
    Path source = temporary.resolve("wheeler-compiler/Tool.w");
    Files.writeString(source, Files.readString(source) + "\n");
    IOException failure = assertThrows(IOException.class, () -> BootstrapCompilerCommand.recover(
        temporary, output, seed, seed, original, messages));
    assertTrue(failure.getMessage().contains("input changed"));
    assertFalse(Files.exists(output));
  }

  @Test
  void checksTheSuccessorBeforePublishingWithoutAReferenceFile() throws Exception {
    Path output = workspace();
    var inputs = BootstrapCompilerCommand.Inputs.load(temporary, output);
    String frame = PhysicalEvidenceFile.sha256(inputs.frame(BootstrapStageZero::headers));
    byte[] successor = artifact(ROOT, INPUT);

    byte[] prior = writingSeed(successor);
    Path seed = Files.write(temporary.resolve("prior.wbc"), prior);
    String[] args = {"--successor", temporary.toString(), output.toString(), seed.toString(),
        PhysicalEvidenceFile.sha256(prior), frame, inputs.lock().identity(), "0".repeat(64)};
    IOException mismatch = assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(args));
    assertTrue(mismatch.getMessage().contains("successor digest"), mismatch.getMessage());
    assertFalse(Files.exists(output));

    for (String invalid : List.of(args[4], "1".repeat(63), "A".repeat(64))) {
      args[7] = invalid;
      IOException failure = assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(args));
      assertTrue(failure.getMessage().contains("different compiler"));
      assertFalse(Files.exists(output));
    }

    args[7] = PhysicalEvidenceFile.sha256(successor);
    BootstrapCompilerCommand.main(args);
    assertArrayEquals(successor, Files.readAllBytes(output));
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(args));
    assertArrayEquals(prior, Files.readAllBytes(seed));
  }

  @Test
  void developsAnEditedCompilerWithOnlyTheSeedAndLockPinned() throws Exception {
    Path output = workspace();
    var inputs = BootstrapCompilerCommand.Inputs.load(temporary, output);
    String lock = inputs.lock().identity();
    byte[] candidate = artifact(ROOT, INPUT);
    Path seed = Files.write(temporary.resolve("seed.wbc"), writingSeed(candidate));
    String digest = PhysicalEvidenceFile.sha256(Files.readAllBytes(seed));
    String[] args = {"--develop", temporary.toString(), output.toString(), seed.toString(), digest, lock};

    // A compiler edit changes the input frame. The installed compiler
    // and its locked dependency must still match the reviewed build.
    Path tool = temporary.resolve("wheeler-compiler/Tool.w");
    Files.writeString(tool, Files.readString(tool) + "\n");
    for (int index : List.of(4, 5)) {
      String[] bad = args.clone();
      bad[index] = "0".repeat(64);
      IOException error = assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(bad));
      assertTrue(error.getMessage().contains("changed before execution"), error.getMessage());
      assertFalse(Files.exists(output));
    }

    BootstrapCompilerCommand.main(args);
    assertArrayEquals(candidate, Files.readAllBytes(output));
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.main(args));
    assertArrayEquals(candidate, Files.readAllBytes(output));
  }

  @Test
  void refusesAnInvalidDevelopmentCompilerBeforePublication() throws Exception {
    Path output = workspace();
    var inputs = BootstrapCompilerCommand.Inputs.load(temporary, output);
    byte[] prior = headerSeed(COPY);
    Path seed = Files.write(temporary.resolve("seed.wbc"), prior);
    String[] args = {"--develop", temporary.toString(), output.toString(), seed.toString(),
        PhysicalEvidenceFile.sha256(prior), inputs.lock().identity()};
    assertThrows(BytecodeException.class, () -> BootstrapCompilerCommand.main(args));
    assertFalse(Files.exists(output));
  }

  // This tiny compiler emits a known program without reading a reference file.
  private static byte[] writingSeed(byte[] successor) {
    var body = new StringBuilder();
    for (int i = 0; i < successor.length; i++) {
      if (successor[i] != 0) {
        body.append("setByte(output, ").append(i).append(", ")
            .append(Byte.toUnsignedInt(successor[i])).append(");");
      }
    }

    body.append("verification = 1; finalCursor = ").append(successor.length)
        .append("; setOutputLength(output, finalCursor);");
    return headerSeed(body.toString());
  }

  @Test
  void checksImportsAgainstTheOnlyLockedProvider() throws Exception {
    Path output = workspace();
    var inputs = BootstrapCompilerCommand.Inputs.load(temporary, output);
    byte[] original = inputs.frame(BootstrapStageZero::headers);
    Files.writeString(temporary.resolve("wheeler-compiler/Tool.w"), "changed");
    assertArrayEquals(original, inputs.frame(BootstrapStageZero::headers));

    for (String external : List.of("tool", "library")) {
      IOException failure = assertThrows(IOException.class, () -> inputs.frame(files -> {
        var header = BootstrapStageZero.headers(files).getFirst();
        boolean tool = files.containsKey("Tool.w");
        if (tool == external.equals("tool")) {
          return List.of(new BootstrapModuleSources.Header(header.name(), List.of("missing")));
        }
        return List.of(header);
      }));
      assertTrue(failure.getMessage().contains("locked core library"));
    }
    assertFalse(Files.exists(output));
  }

  @Test
  void rejectsAnArtifactInPlaceOfAHeaderAndUnverifiedOutput() throws Exception {
    var seed = BootstrapCompilerCommand.compiler(artifact(ROOT, INPUT));
    var headers = new BootstrapHeaders(seed, 1000);
    var files = new java.util.TreeMap<>(
        Map.of("Tool.w", source(ROOT, INPUT).getBytes(StandardCharsets.UTF_8)));
    assertThrows(IOException.class, () -> headers.inspect(files));

    var silent = BootstrapCompilerCommand.compiler(headerSeed("setOutputLength(output, 1);"));
    assertThrows(IOException.class, () -> BootstrapCompilerCommand.rebuild(
        silent, new byte[] {42}, new HostExecution(1, 1000)));
  }

  // Each package in this fixture has one source. Both names start after
  // "module ". Only the tool starts with 'w' at byte 8 + 7 of the frame.
  private static byte[] headerSeed(String compile) {
    String body = "if (input[0] == 252) { setByte(output, 1, 7);"
        + " if (input[15] == 119) { setByte(output, 3, 21); } else { setByte(output, 3, 4); }"
        + " finalCursor = 5; setOutputLength(output, 5); } else { " + compile + " }";
    var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    return new BytecodeWriter().write(compiler.compileModuleFiles(
        Map.of("Tool.w", source(ROOT, INPUT).replace(COPY, body)), ROOT));
  }

  private static String source(String name, String arguments) {
    return "module " + name + "; classical class Tool { " + STATE + " entry void main(" + arguments + ") {"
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
