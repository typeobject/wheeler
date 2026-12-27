package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.packageformat.BuildPlan;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import com.typeobject.wheeler.runtime.ExecutionResult;
import com.typeobject.wheeler.runtime.SemanticCoverage;
import com.typeobject.wheeler.runtime.WheelerRuntime;
import com.typeobject.wheeler.runtime.quantum.StateVectorTarget;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageFormatException;
import com.typeobject.wheeler.packageformat.PackageLock;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.PosixFilePermission;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.stream.Stream;

/** Capability-minimal host adapter for one local Wheeler package directory. */
final class PackageProject {
  static final String BUILD_DIRECTORY_NAME = "build";
  static final String MANIFEST_NAME = "wheeler.package.yaml";
  private static final int MAX_EXPANDED_SOURCES = 1_024;

  record TestOutput(
      TestReport report,
      byte[] nativeJson,
      byte[] nativeJunit,
      byte[] nativeTerminal) {
    TestOutput {
      nativeJson = nativeJson.clone();
      nativeJunit = nativeJunit.clone();
      nativeTerminal = nativeTerminal.clone();
    }

    @Override
    public byte[] nativeJson() {
      return nativeJson.clone();
    }

    @Override
    public byte[] nativeJunit() {
      return nativeJunit.clone();
    }

    @Override
    public byte[] nativeTerminal() {
      return nativeTerminal.clone();
    }
  }

  private final Path root;
  private final PackageManifest manifest;

  private PackageProject(Path root, PackageManifest manifest) {
    this.root = root;
    this.manifest = manifest;
  }

  static PackageProject load(Path requestedRoot) throws IOException {
    Path root = requestedRoot.toRealPath(LinkOption.NOFOLLOW_LINKS);
    if (!Files.isDirectory(root, LinkOption.NOFOLLOW_LINKS) || Files.isSymbolicLink(root)) {
      throw new IOException("Package root is not a physical directory: " + requestedRoot);
    }
    Path manifestPath = root.resolve(MANIFEST_NAME);
    if (!Files.isRegularFile(manifestPath, LinkOption.NOFOLLOW_LINKS)
        || Files.isSymbolicLink(manifestPath)) {
      throw new IOException("Missing physical " + MANIFEST_NAME + " in " + root);
    }
    PackageManifest manifest = new PackageManifestParser().parse(Files.readAllBytes(manifestPath));
    return new PackageProject(root, manifest);
  }

  PackageManifest manifest() {
    return manifest;
  }

  Path root() {
    return root;
  }

  void check() throws IOException {
    LockedPackageSet dependencies = dependencies();
    if (dependencies != null) {
      dependencies.check();
    }
    WheelerCompiler compiler = new WheelerCompiler();
    Map<String, String> linkedModules = dependencies == null
        ? Map.of() : dependencies.moduleSources();
    Map<String, String> directModules = dependencies == null
        ? Map.of() : dependencies.directModuleSources();
    for (PackageManifest.Target target : manifest.targets()) {
      compileTarget(compiler, target, linkedModules, directModules);
    }
  }

  Program compileRunnable(String targetName) throws IOException {
    LockedPackageSet dependencies = dependencies();
    if (dependencies != null) {
      dependencies.check();
    }
    PackageManifest.Target selected = manifest.targets().stream()
        .filter(target -> target.name().equals(targetName))
        .findFirst()
        .orElseThrow(() -> new PackageFormatException("Unknown package target " + targetName));
    if (selected.kind() == TargetKind.LIBRARY) {
      throw new PackageFormatException(
          "Target is not directly runnable: " + selected.name());
    }
    return compileTarget(
        new WheelerCompiler(),
        selected,
        dependencies == null ? Map.of() : dependencies.moduleSources(),
        dependencies == null ? Map.of() : dependencies.directModuleSources());
  }

  TestReport test() throws IOException {
    return test(/* shardIndex= */ 0, /* shardCount= */ 1, Set.of());
  }

  TestReport test(int shardIndex, int shardCount) throws IOException {
    return test(shardIndex, shardCount, Set.of());
  }

  TestReport test(int shardIndex, int shardCount, Set<String> selectedTags) throws IOException {
    return testOutput(shardIndex, shardCount, selectedTags).report();
  }

  TestOutput testOutput(int shardIndex, int shardCount, Set<String> selectedTags)
      throws IOException {
    Optional<NativePackageTestRunner.Result> nativeResult = NativePackageTestRunner.run(
        root, manifest, shardIndex, shardCount, selectedTags);
    if (nativeResult.isPresent()) {
      NativePackageTestRunner.Result result = nativeResult.orElseThrow();
      return new TestOutput(
          result.report(), result.json(), result.junit(), result.terminal());
    }

    TestRun run = testRun(shardIndex, shardCount, selectedTags);
    rejectUnknownTags(selectedTags, run.availableTags());
    return new TestOutput(run.report(), new byte[0], new byte[0], new byte[0]);
  }

  TestRun testRun(int shardIndex, int shardCount, Set<String> selectedTags) throws IOException {
    LockedPackageSet dependencies = dependencies();
    if (dependencies != null) {
      dependencies.check();
    }
    WheelerCompiler compiler = new WheelerCompiler();
    BytecodeWriter writer = new BytecodeWriter();
    Map<String, String> linkedModules = dependencies == null
        ? Map.of() : dependencies.moduleSources();
    Map<String, String> directModules = dependencies == null
        ? Map.of() : dependencies.directModuleSources();
    List<TestReport.CaseResult> cases = new ArrayList<>();
    Set<String> availableTags = new java.util.TreeSet<>();
    for (PackageManifest.Target target : manifest.targets()) {
      if (!target.test()) {
        continue;
      }
      String sourceIdentity = sha256(readPlanInput(target));
      List<CompiledCase> compiled;
      try {
        compiled = compileTestCases(compiler, target, linkedModules, directModules);
      } catch (CompilerException exception) {
        String caseIdentity = TestReport.caseIdentity(
            manifest.identity(), target.name(), sourceIdentity);
        if (TestReport.assignedToShard(caseIdentity, shardIndex, shardCount)) {
          cases.add(TestReport.fail(
              manifest.name(), manifest.version(), target.name(), caseIdentity,
              sourceIdentity, "", "WTEST001", exception.getMessage(), 0));
        }
        continue;
      }
      for (CompiledCase compiledCase : compiled) {
        availableTags.addAll(compiledCase.tags());
        if (!compiledCase.tags().containsAll(selectedTags)) {
          continue;
        }
        String caseName = compiledCase.name().isEmpty()
            ? target.name() : target.name() + "::" + compiledCase.name();
        String caseIdentity = TestReport.caseIdentity(
            manifest.identity(), caseName, sourceIdentity);
        if (!TestReport.assignedToShard(caseIdentity, shardIndex, shardCount)) {
          continue;
        }
        Program program = withTestLimits(
            compiledCase.program(), compiledCase.maxHistory(), compiledCase.maxSteps());
        String artifactIdentity = sha256(writer.write(program));
        SemanticCoverage coverage = new SemanticCoverage();
        try {
          WheelerRuntime runtime = new WheelerRuntime();
          ExecutionResult execution = program.kind() == ProgramKind.CLASSICAL
              ? executeClassicalCase(program, compiledCase.fixtures(), coverage)
              : runtime.execute(program, new StateVectorTarget());
          String coverageIdentity = program.kind() == ProgramKind.CLASSICAL
              ? coverage.identity() : "";
          cases.add(TestReport.pass(
              manifest.name(), manifest.version(), caseName, caseIdentity,
              sourceIdentity, artifactIdentity, execution, coverageIdentity,
              coverage.successfulAssertions()));
        } catch (VmTrap exception) {
          cases.add(TestReport.fail(
              manifest.name(), manifest.version(), caseName, caseIdentity,
              sourceIdentity, artifactIdentity,
              exception.code() == VmTrap.Code.ASSERTION ? "WTEST003" : "WTEST002",
              exception.getMessage(),
              Math.addExact(
                  coverage.successfulAssertions(),
                  exception.code() == VmTrap.Code.ASSERTION ? 1 : 0)));
        }
      }
    }
    return new TestRun(new TestReport(cases), availableTags);
  }

  private static ExecutionResult executeClassicalCase(
      Program program,
      WheelerCompiler.FixtureFunctions fixtures,
      SemanticCoverage coverage) {
    if (!fixtures.present()) {
      return new WheelerRuntime().executeObserved(program, coverage);
    }
    VirtualMachine machine = new VirtualMachine(program, coverage);
    VmTrap primary = null;
    boolean suiteAcquired = false;
    boolean caseAcquired = false;
    try {
      machine.invokeFixture(fixtures.suiteAcquire());
      suiteAcquired = true;
      machine.invokeFixture(fixtures.caseAcquire());
      caseAcquired = true;
      machine.run();
    } catch (VmTrap exception) {
      primary = exception;
    }
    List<String> cleanupFailures = new ArrayList<>();
    if (caseAcquired) {
      invokeRelease(machine, fixtures.caseRelease(), "case_release", cleanupFailures);
    }
    if (suiteAcquired) {
      invokeRelease(machine, fixtures.suiteRelease(), "suite_release", cleanupFailures);
    }
    String cleanup = cleanupFailures.isEmpty()
        ? "" : "; cleanup failures: " + String.join(" | ", cleanupFailures);
    if (primary != null) {
      throw new VmTrap(
          primary.code(),
          primary.getMessage() + cleanup + "; cleanup globals: "
              + canonicalGlobals(machine.snapshot().globals()));
    }
    if (!cleanupFailures.isEmpty()) {
      throw new VmTrap(
          "Fixture release failed: " + String.join(" | ", cleanupFailures)
              + "; cleanup globals: " + canonicalGlobals(machine.snapshot().globals()));
    }
    return new ExecutionResult(
        program.name(), program.kind(), machine.snapshot().globals(),
        List.of(), List.of(), machine.snapshot().sequence(), machine.hostOutput());
  }

  private static void invokeRelease(
      VirtualMachine machine, int function, String phase, List<String> failures) {
    try {
      machine.invokeFixture(function);
    } catch (VmTrap cleanup) {
      failures.add(phase + ": " + cleanup.getMessage());
    }
  }

  private static String canonicalGlobals(Map<String, Long> globals) {
    return new TreeMap<>(globals).entrySet().stream()
        .map(entry -> entry.getKey() + "=" + entry.getValue())
        .collect(java.util.stream.Collectors.joining(","));
  }

  static void rejectUnknownTags(Set<String> selectedTags, Set<String> availableTags) {
    Set<String> unknown = new java.util.TreeSet<>(selectedTags);
    unknown.removeAll(availableTags);
    if (!unknown.isEmpty()) {
      throw new PackageFormatException("Unknown test tags: " + String.join(", ", unknown));
    }
  }

  private static Program withTestLimits(Program program, int maxHistory, long maxSteps) {
    return new Program(
        program.name(),
        program.kind(),
        program.entryFunctionId(),
        program.globals(),
        program.recordTypes(),
        program.variantTypes(),
        program.arrayTypes(),
        program.sliceTypes(),
        program.functions(),
        program.proofCertificates(),
        program.quantumRegisters(),
        program.quantumCircuits(),
        program.workflow(),
        program.requiredInstructionExtensions(),
        maxHistory,
        maxSteps);
  }

  Map<String, byte[]> compile() throws IOException {
    LockedPackageSet dependencies = dependencies();
    WheelerCompiler compiler = new WheelerCompiler();
    Map<String, byte[]> artifacts = new TreeMap<>();
    if (dependencies != null) {
      artifacts.putAll(dependencies.compile());
    }
    Map<String, String> linkedModules = dependencies == null
        ? Map.of() : dependencies.moduleSources();
    Map<String, String> directModules = dependencies == null
        ? Map.of() : dependencies.directModuleSources();
    for (PackageManifest.Target target : manifest.targets()) {
      artifacts.put(
          target.name() + ".wbc",
          new BytecodeWriter().write(
              compileTarget(compiler, target, linkedModules, directModules)));
    }
    return Map.copyOf(artifacts);
  }

  void build(Path requestedOutput) throws IOException {
    Path output = requestedOutput.toAbsolutePath().normalize();
    Files.createDirectories(output);
    if (!Files.isDirectory(output) || Files.isSymbolicLink(output)) {
      throw new IOException("Build output is not a physical directory: " + output);
    }
    for (Map.Entry<String, byte[]> artifact : compile().entrySet()) {
      writeAtomically(output.resolve(artifact.getKey()), artifact.getValue());
    }
  }

  List<BuildPlan.Node> planNodes(
      String memberName, boolean grantRequestedCapabilities) throws IOException {
    LockedPackageSet dependencies = dependencies();
    List<BuildPlan.Node> nodes = new ArrayList<>();
    List<BuildPlan.PackageInput> inputs = List.of();
    if (dependencies != null) {
      nodes.addAll(dependencies.planNodes(memberName, grantRequestedCapabilities));
      inputs = dependencies.rootInputs(manifest);
    }
    for (PackageManifest.Target target : manifest.targets()) {
      nodes.add(BuildPlan.Node.create(
          manifest.name(),
          manifest.version(),
          manifest.identity(),
          target.name(),
          target.kind(),
          sha256(readPlanInput(target)),
          memberName + "/" + target.name() + ".wbc",
          inputs,
          manifest.capabilities(),
          BuildPlan.ExecutionLimits.DEFAULT,
          grantRequestedCapabilities ? manifest.capabilities() : List.of()));
    }
    return List.copyOf(nodes);
  }

  byte[] archive() throws IOException {
    Map<String, byte[]> entries = new TreeMap<>();
    for (PackageManifest.Target target : manifest.targets()) {
      entries.putAll(targetEntries(target, false));
    }
    return new PackageArchive().encode(manifest, entries);
  }

  void clean() throws IOException {
    cleanOutput(defaultBuildDirectory());
  }

  Path defaultBuildDirectory() {
    Path repositoryRoot = root.getParent();
    if (repositoryRoot != null) {
      Path workspace = repositoryRoot.resolve(WorkspaceProject.MANIFEST_NAME);
      if (Files.isRegularFile(workspace, LinkOption.NOFOLLOW_LINKS)
          && !Files.isSymbolicLink(workspace)) {
        return repositoryRoot.resolve(BUILD_DIRECTORY_NAME).resolve(root.getFileName());
      }
    }
    return root.resolve(BUILD_DIRECTORY_NAME);
  }

  Path defaultArchivePath() {
    return defaultBuildDirectory().resolve(
        manifest.name() + "-" + manifest.version() + ".wpk");
  }

  private LockedPackageSet dependencies() throws IOException {
    if (manifest.dependencies().isEmpty()) {
      return null;
    }
    Map<String, PackageArchive.DecodedPackage> workspacePackages =
        WorkspaceProject.adjacentPackageArchives(root);
    if (!workspacePackages.isEmpty()
        && Files.isRegularFile(
            root.resolve(PackageLock.FILE_NAME), LinkOption.NOFOLLOW_LINKS)) {
      return LockedPackageSet.loadWorkspaceMembers(root, manifest, workspacePackages);
    }
    return LockedPackageSet.load(root, manifest);
  }

  private List<CompiledCase> compileTestCases(
      WheelerCompiler compiler,
      PackageManifest.Target target,
      Map<String, String> linkedModules,
      Map<String, String> directModules) throws IOException {
    List<WheelerCompiler.TestCase> declarations;
    if (target.modular()) {
      Map<String, String> sources = TargetSourceSet.strictText(
          target, targetEntries(target, false));
      compiler.validateDirectPackageImports(sources, directModules);
      declarations = compiler.compilePackageTests(
          sources, linkedModules, target.module());
    } else {
      declarations = compiler.compileTests(source(target.root()));
    }
    if (!declarations.isEmpty()) {
      return declarations.stream()
          .map(test -> new CompiledCase(
              test.name(), Set.copyOf(test.tags()), test.maxHistory(), test.maxSteps(),
              test.fixtures(), test.program()))
          .toList();
    }
    Program fallback = compileTarget(compiler, target, linkedModules, directModules);
    return List.of(new CompiledCase(
        "", Set.of(), fallback.maxHistoryRecords(), fallback.maxSteps(),
        WheelerCompiler.FixtureFunctions.NONE, fallback));
  }

  private Program compileTarget(
      WheelerCompiler compiler,
      PackageManifest.Target target,
      Map<String, String> linkedModules,
      Map<String, String> directModules) throws IOException {
    if (!target.modular()) {
      if (target.kind() == TargetKind.LIBRARY) {
        throw new PackageFormatException(
            "Library target must declare an exact module source set: " + target.name());
      }
      return compiler.compile(source(target.root()));
    }
    Map<String, String> sources = TargetSourceSet.strictText(
        target, targetEntries(target, false));
    compiler.validateDirectPackageImports(sources, directModules);
    return target.kind() == TargetKind.LIBRARY
        ? compiler.compilePackageLibraryModuleFiles(sources, linkedModules, target.module())
        : compiler.compilePackageModuleFiles(sources, linkedModules, target.module());
  }

  record TestRun(TestReport report, Set<String> availableTags) {
    TestRun {
      availableTags = Set.copyOf(availableTags);
    }
  }

  private record CompiledCase(
      String name,
      Set<String> tags,
      int maxHistory,
      long maxSteps,
      WheelerCompiler.FixtureFunctions fixtures,
      Program program) {
    private CompiledCase {
      tags = Set.copyOf(tags);
      if (name == null || fixtures == null || program == null
          || maxHistory < 1 || maxSteps < 1) {
        throw new IllegalArgumentException("Compiled test case is incomplete");
      }
    }
  }

  private byte[] readPlanInput(PackageManifest.Target target) throws IOException {
    byte[] input = TargetSourceSet.canonicalInput(target, targetEntries(target, true));
    if (input.length > BuildPlan.ExecutionLimits.DEFAULT.maxInputBytes()) {
      throw new PackageFormatException("Target module sources exceed the build input limit: "
          + target.name());
    }
    return input;
  }

  private Map<String, byte[]> targetEntries(
      PackageManifest.Target target, boolean enforcePlanLimit) throws IOException {
    Map<String, byte[]> entries = new TreeMap<>();
    for (String selector : target.sources()) {
      Path selected = sourceSelection(selector);
      if (Files.isRegularFile(selected, LinkOption.NOFOLLOW_LINKS)) {
        addSource(entries, selector, selected, enforcePlanLimit);
      } else {
        int before = entries.size();
        try (Stream<Path> paths = Files.walk(selected)) {
          for (Path path : paths.toList()) {
            if (Files.isSymbolicLink(path)) {
              throw new IOException("Source directory contains a symbolic link: " + selector);
            }
            if (Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)) {
              continue;
            }
            if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS)) {
              throw new IOException("Source directory contains a special file: " + selector);
            }
            if (!path.getFileName().toString().endsWith(".w")) {
              continue;
            }
            String separator = path.getFileSystem().getSeparator();
            String logicalPath = root.relativize(path).toString().replace(separator, "/");
            addSource(entries, logicalPath, path, enforcePlanLimit);
          }
        }
        if (entries.size() == before) {
          throw new PackageFormatException(
              "Source directory contains no Wheeler files: " + selector);
        }
      }
      if (entries.size() > MAX_EXPANDED_SOURCES) {
        throw new PackageFormatException(
            "Target source expansion exceeds " + MAX_EXPANDED_SOURCES + " files");
      }
    }
    if (!entries.containsKey(target.root())) {
      throw new PackageFormatException("Target source selectors omit root " + target.root());
    }
    return Map.copyOf(entries);
  }

  private void addSource(
      Map<String, byte[]> entries,
      String logicalPath,
      Path path,
      boolean enforcePlanLimit) throws IOException {
    byte[] source = Files.readAllBytes(path);
    if (enforcePlanLimit
        && source.length > BuildPlan.ExecutionLimits.DEFAULT.maxInputBytes()) {
      throw new PackageFormatException(
          "Target source exceeds the build input limit: " + logicalPath);
    }
    entries.put(logicalPath, source);
  }

  private byte[] readSource(String logicalPath) throws IOException {
    return Files.readAllBytes(source(logicalPath));
  }

  private Path source(String logicalPath) throws IOException {
    Path source = sourceSelection(logicalPath);
    if (!Files.isRegularFile(source, LinkOption.NOFOLLOW_LINKS)) {
      throw new IOException("Target root is not a physical package file: " + logicalPath);
    }
    return source;
  }

  private Path sourceSelection(String logicalPath) throws IOException {
    Path current = root;
    for (String component : logicalPath.split("/")) {
      current = current.resolve(component);
      if (Files.isSymbolicLink(current)) {
        throw new IOException("Target source crosses a symbolic link: " + logicalPath);
      }
    }
    Path source = current.toRealPath(LinkOption.NOFOLLOW_LINKS);
    if (!source.startsWith(root)
        || Files.isSymbolicLink(source)
        || (!Files.isRegularFile(source, LinkOption.NOFOLLOW_LINKS)
            && !Files.isDirectory(source, LinkOption.NOFOLLOW_LINKS))) {
      throw new IOException("Target source is not a physical package input: " + logicalPath);
    }
    return source;
  }

  static String sha256(byte[] bytes) {
    try {
      return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes));
    } catch (NoSuchAlgorithmException exception) {
      throw new IllegalStateException("SHA-256 is unavailable", exception);
    }
  }

  static void cleanOutput(Path output) throws IOException {
    Path normalized = output.toAbsolutePath().normalize();
    if (!Files.exists(normalized, LinkOption.NOFOLLOW_LINKS)) {
      return;
    }
    if (!Files.isDirectory(normalized, LinkOption.NOFOLLOW_LINKS)
        || Files.isSymbolicLink(normalized)) {
      throw new IOException("Build output is not a physical directory: " + normalized);
    }
    List<Path> paths;
    try (Stream<Path> entries = Files.walk(normalized)) {
      paths = entries.sorted(java.util.Comparator.reverseOrder()).toList();
    }
    for (Path path : paths) {
      if (Files.isSymbolicLink(path)) {
        throw new IOException("Refusing to clean symbolic link: " + path);
      }
    }
    for (Path path : paths) {
      Files.delete(path);
    }
  }

  static void writeAtomically(Path destination, byte[] bytes) throws IOException {
    writeAtomically(destination, bytes, /* executable= */ false, /* replace= */ true);
  }

  static void writeNewAtomically(Path destination, byte[] bytes) throws IOException {
    writeAtomically(destination, bytes, /* executable= */ false, /* replace= */ false);
  }

  static void writeExecutableAtomically(Path destination, byte[] bytes) throws IOException {
    writeAtomically(destination, bytes, /* executable= */ true, /* replace= */ true);
  }

  private static void writeAtomically(
      Path destination, byte[] bytes, boolean executable, boolean replace) throws IOException {
    Path absolute = destination.toAbsolutePath().normalize();
    Path parent = absolute.getParent();
    if (parent == null) {
      throw new IOException("Output has no parent: " + destination);
    }
    Files.createDirectories(parent);
    if (Files.exists(absolute, LinkOption.NOFOLLOW_LINKS)
        && (!Files.isRegularFile(absolute, LinkOption.NOFOLLOW_LINKS)
            || Files.isSymbolicLink(absolute))) {
      throw new IOException("Output must be a physical file or absent: " + destination);
    }
    Path temporary = Files.createTempFile(parent, ".wheeler-", ".tmp");
    try {
      Files.write(temporary, bytes);
      if (executable) {
        setExecutable(temporary);
      }

      // An atomic move may overwrite a destination created after preflight.
      // A new bootstrap artifact must never replace an input or prior stage.
      if (!replace) {
        Files.createLink(absolute, temporary);
        return;
      }

      try {
        Files.move(
            temporary,
            absolute,
            StandardCopyOption.ATOMIC_MOVE,
            StandardCopyOption.REPLACE_EXISTING);
      } catch (java.nio.file.AtomicMoveNotSupportedException exception) {
        Files.move(temporary, absolute, StandardCopyOption.REPLACE_EXISTING);
      }
    } finally {
      Files.deleteIfExists(temporary);
    }
  }

  private static void setExecutable(Path path) throws IOException {
    try {
      Files.setPosixFilePermissions(path, Set.of(
          PosixFilePermission.OWNER_READ,
          PosixFilePermission.OWNER_WRITE,
          PosixFilePermission.OWNER_EXECUTE,
          PosixFilePermission.GROUP_READ,
          PosixFilePermission.GROUP_EXECUTE,
          PosixFilePermission.OTHERS_READ,
          PosixFilePermission.OTHERS_EXECUTE));
    } catch (UnsupportedOperationException exception) {
      if (!path.toFile().setExecutable(true, false)) {
        throw new IOException("Cannot make native image executable: " + path, exception);
      }
    }
  }
}
