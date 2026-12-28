package com.typeobject.wheeler.tools;

import static com.typeobject.wheeler.tools.PhysicalEvidenceFile.sha256;

import com.typeobject.wheeler.core.bytecode.BytecodeFormat;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Global;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.core.bytecode.ValueType;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits.HostExecution;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageArchive.DecodedPackage;
import com.typeobject.wheeler.packageformat.PackageLock;
import com.typeobject.wheeler.packageformat.PackageLockParser;
import com.typeobject.wheeler.packageformat.PackageManifest.Dependency;
import com.typeobject.wheeler.packageformat.PackageManifest.DependencyKind;
import com.typeobject.wheeler.packageformat.PackageManifest.Target;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;

/** Builds the compiler target from a single snapshot of each locked package. */
final class BootstrapCompilerCommand {
  private static final String ENTRY = "wheeler.compiler.main::main";

  private BootstrapCompilerCommand() {}

  // A developer can pin the seed and lock before editing the compiler.
  // Recovery also knows the complete frame from a reviewed build.
  record Pins(String seed, Optional<String> input, String lock) {
    Pins(String seed, String input, String lock) {
      this(seed, Optional.of(input), lock);
    }
  }

  public static void main(String[] args) throws IOException {
    if (args.length == 6 && "--develop".equals(args[0])) {
      var pins = new Pins(args[4], Optional.empty(), args[5]);
      Path output = Path.of(args[2]);
      var candidate = build(Path.of(args[1]), output, Path.of(args[3]), pins);
      candidate.publish(output, "none", System.out);
      return;
    }

    if (args.length == 8 && args[0].equals("--successor")) {
      var pins = new Pins(args[4], args[5], args[6]);
      String successor = args[7];
      if (!successor.matches("[0-9a-f]{64}") || successor.equals(pins.seed())) {
        throw new IOException("Expected the digest of a different compiler");
      }

      Path output = Path.of(args[2]);
      var candidate = build(Path.of(args[1]), output, Path.of(args[3]), pins);
      if (!sha256(candidate.compilation().artifact()).equals(successor)) {
        throw new IOException("Wrong successor digest");
      }

      candidate.publish(output, "sha256", System.out);
      return;
    }

    if (args.length != 7) {
      throw new IOException("Expected workspace, output, seed, reference and three identities");
    }

    recover(Path.of(args[0]), Path.of(args[1]), Path.of(args[2]), Path.of(args[3]),
        new Pins(args[4], args[5], args[6]), System.out);
  }

  static void recover(Path workspace, Path output, Path file, Path reference, Pins pins,
      PrintStream out) throws IOException {
    var comparison = PhysicalEvidenceFile.read(reference, false, BytecodeFormat.MAX_ARTIFACT_BYTES,
        "Compiler reference");
    if (pins != null && !comparison.identity().equals(pins.seed())) {
      throw new IOException("Compiler reference changed before execution");
    }

    byte[] expected = comparison.bytes();
    compiler(expected);
    var candidate = build(workspace, output, file, pins);
    compare(expected, candidate.compilation().artifact());
    candidate.publish(output, "identical", out);
  }

  private static Candidate build(Path workspace, Path output, Path file, Pins pins) throws IOException {
    Inputs inputs = Inputs.load(workspace, output);
    var bytes = PhysicalEvidenceFile.read(file, false, BytecodeFormat.MAX_ARTIFACT_BYTES,
        "Compiler seed");
    if (pins != null && (!bytes.identity().equals(pins.seed())
        || !inputs.lock().identity().equals(pins.lock()))) {
      throw new IOException("Compiler seed or lock changed before execution");
    }

    Program seed = compiler(bytes.bytes());
    HostExecution host = inputs.policy().limits().host();
    var headers = new BootstrapHeaders(seed, host.committedTransitions());
    byte[] frame = inputs.frame(headers);
    if (pins != null && pins.input().isPresent() && !sha256(frame).equals(pins.input().get())) {
      throw new IOException("Locked compiler input changed before compilation");
    }

    // The VM sees neither the expected artifact nor its length. Give the
    // caller the complete result for comparison before opening any output.
    return new Candidate(inputs, bytes.identity(), headers, frame, rebuild(seed, frame, host));
  }

  private record Candidate(Inputs inputs, String seed, BootstrapHeaders headers, byte[] frame,
      Compilation compilation) {
    void publish(Path output, String method, PrintStream out) throws IOException {
      HostExecution host = inputs.policy().limits().host();
      out.println("transitions=" + compilation.transitions() + " limit=" + host.committedTransitions()
          + " output-capacity=" + host.outputBytes());
      out.println("headers tool=" + headers.transitions(0) + " core=" + headers.transitions(1)
          + " output-capacity=" + BootstrapHeaders.REPORT_BYTES);
      out.println("seed " + seed + " comparison=" + method);
      inputs.publish(output, frame, compilation.artifact(), out);
    }
  }

  static Program compiler(byte[] bytes) throws IOException {
    Program program = new BytecodeReader().read(bytes);
    var entry = program.function(program.entryFunctionId());
    if (program.kind() != ProgramKind.CLASSICAL || !entry.name().equals(ENTRY)
        || entry.returnsValue() || entry.reversible() || entry.parameterCount() != 2
        || !entry.localType(0).equals(ValueType.BYTE_VIEW)
        || !entry.localType(1).equals(ValueType.BYTES_BORROW)) {
      throw new IOException("Expected the binary compiler entry " + ENTRY);
    }

    // Each query starts with fresh state. A preset flag could otherwise
    // make an entry that never verified its output look successful.
    for (String name : List.of("finalCursor", "codeStart", "verification")) {
      if (!program.globals().contains(new Global(name, 0))) {
        throw new IOException("Expected zero compiler publication state: " + name);
      }
    }

    // Check the original container. A round trip must never repair the bytes
    // that we compare, execute or publish.
    if (!Arrays.equals(bytes, new BytecodeWriter().write(program))) {
      throw new IOException("Compiler artifact is not canonical");
    }

    BootstrapCompilerPolicy.check(program, bytes.length);
    return program;
  }

  record Compilation(byte[] artifact, long transitions) {}

  static Compilation rebuild(Program seed, byte[] input, HostExecution host) throws IOException {
    VirtualMachine machine = VirtualMachine.withBinaryInput(seed, input, host.outputBytes());
    long transitions = run(machine, host.committedTransitions());
    byte[] artifact = machine.hostOutput();
    if (machine.global("verification") != 1 || artifact.length == 0
        || machine.global("finalCursor") != artifact.length) {
      throw new IOException("Compiler did not publish a verified artifact");
    }
    return new Compilation(artifact, transitions);
  }

  static long run(VirtualMachine machine, long limit) throws IOException {
    long transitions = 0;
    while (machine.status() != MachineStatus.HALTED) {
      if (transitions == limit || Thread.currentThread().isInterrupted()) {
        throw new IOException("Compiler stopped after " + transitions + " committed transitions");
      }

      machine.stepWithoutRewindHistory();
      transitions++;
    }

    return transitions;
  }

  // Only the already verified reference can tell us where a difference
  // falls. The produced directory could itself be the first broken byte.
  static void compare(byte[] expected, byte[] actual) throws IOException {
    int offset = Arrays.mismatch(expected, actual);
    if (offset == -1) {
      return;
    }

    var header = ByteBuffer.wrap(expected).order(ByteOrder.LITTLE_ENDIAN);
    int count = header.getInt(BytecodeFormat.HEADER_SECTION_COUNT_OFFSET);
    int row = Math.toIntExact(header.getLong(BytecodeFormat.HEADER_DIRECTORY_OFFSET));
    String location = "header, directory, padding or end";
    for (int index = 0; index < count; index++) {
      long start = header.getLong(row + BytecodeFormat.DIRECTORY_SECTION_OFFSET);
      long length = header.getLong(row + BytecodeFormat.DIRECTORY_SECTION_OFFSET + Long.BYTES);
      if (start <= offset && offset < start + length) {
        location = "section " + header.getInt(row) + " + " + (offset - start);
        break;
      }
      row += BytecodeFormat.DIRECTORY_ENTRY_SIZE;
    }

    throw new IOException("Compiler artifacts differ at byte " + offset + " (" + location + ")");
  }

  record Inputs(byte[] source, DecodedPackage tool, Target target, byte[] core,
      DecodedPackage library, Target coreTarget, PackageLock lock, BootstrapCompilerPolicy policy) {
    static Inputs load(Path workspace, Path output) throws IOException {
      if (Files.exists(output, LinkOption.NOFOLLOW_LINKS)) {
        throw new IOException("Bootstrap output already exists: " + output);
      }

      var policy = BootstrapCompilerPolicy.load(workspace);
      var project = PackageFiles.load(workspace.resolve("wheeler-compiler"));
      byte[] source = project.archive();
      byte[] core = PackageFiles.load(workspace.resolve("wheeler-core")).archive();
      PackageArchive codec = new PackageArchive();
      DecodedPackage tool = codec.decode(source);
      DecodedPackage library = codec.decode(core);

      // A lock can satisfy a range or include development dependencies.
      // The Wheeler package reader requires one exact normal release.
      var dependency = new Dependency(DependencyKind.NORMAL, library.manifest().name(),
          "=" + library.manifest().version());
      if (!tool.manifest().name().equals("wheeler.compiler")
          || !tool.manifest().dependencies().equals(List.of(dependency))
          || !library.manifest().name().equals("wheeler.core")
          || !tool.manifest().profile().equals(policy.options().profile())
          || !library.manifest().profile().equals(policy.options().profile())
          || !library.manifest().dependencies().isEmpty()) {
        throw new IOException("Expected the compiler and its core library");
      }

      var file = PhysicalEvidenceFile.read(project.root().resolve(PackageLock.FILE_NAME),
          false, 4 * 1024 * 1024, "Compiler lock");
      var lock = new PackageLockParser().parse(file.bytes());
      if (!lock.rootManifestIdentity().equals(tool.manifest().identity())
          || lock.entries().size() != 1 || !lock.entries().getFirst().dependencies().isEmpty()) {
        throw new IOException("Expected one locked core release for the compiler");
      }
      PackageFiles.requireLockedPackage(tool.manifest(), lock.entries().getFirst(), library);

      // Count libraries before looking at their roots. Otherwise the host
      // could admit two libraries and expose extra modules to stage 0.
      var libraries = library.manifest().targets().stream()
          .filter(target -> target.kind() == TargetKind.LIBRARY).toList();
      if (libraries.size() != 1 || !libraries.getFirst().modular()) {
        throw new IOException("Expected one modular core library");
      }

      return new Inputs(source, tool, BootstrapModuleSources.compilerTarget(tool), core, library,
          libraries.getFirst(), lock, policy);
    }

    byte[] frame(BootstrapModuleSources.Inspector inspector) throws IOException {
      var graph = BootstrapModuleSources.derive(tool, target, inspector);
      var imports = BootstrapModuleSources.derive(library, coreTarget, inspector);
      var providers = new HashSet<String>();
      imports.modules().forEach(module -> providers.add(module.name()));
      if (!imports.externals().isEmpty() || graph.externals().size() > 64
          || !providers.containsAll(graph.externals())
          || graph.modules().stream().anyMatch(module -> providers.contains(module.name()))) {
        throw new IOException("Compiler imports do not match the locked core library");
      }

      return BootstrapCompilerInput.locked(lock, source, graph.canonicalBytes(), core,
          imports.canonicalBytes(), policy.options().packedFrames());
    }

    void publish(Path output, byte[] frame, byte[] artifact, PrintStream out) throws IOException {
      Program result = compiler(artifact);
      PackageFiles.writeAtomically(output, artifact, /* executable= */ false, /* replace= */ false);
      out.println("input " + sha256(frame) + " layout=packed"
          + " options=" + policy.options().identity() + " limits=" + policy.limits().identity());
      out.println("compiler " + sha256(artifact) + " bytes=" + artifact.length
          + " functions=" + result.functions().size() + " archive=" + tool.identity()
          + " lock=" + lock.identity());
    }
  }
}
