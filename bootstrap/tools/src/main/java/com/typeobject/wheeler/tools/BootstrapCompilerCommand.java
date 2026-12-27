package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeFormat;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.core.bytecode.ValueType;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits.HostExecution;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageArchive.DecodedPackage;
import com.typeobject.wheeler.packageformat.PackageManifest.Dependency;
import com.typeobject.wheeler.packageformat.PackageManifest.DependencyKind;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** Builds the compiler target from a single snapshot of each locked package. */
final class BootstrapCompilerCommand {
  private static final String ENTRY = "wheeler.compiler.main::main";

  private BootstrapCompilerCommand() {}

  static int execute(String[] args, PrintStream out, PrintStream error) throws IOException {
    if ((args.length != 4 && args.length != 8) || !args[2].equals("--output")
        || (args.length == 8 && (!args[4].equals("--seed") || !args[6].equals("--compare")))) {
      error.println("Usage: wheeler bootstrap-compiler <workspace> --output <new.wbc>"
          + " [--seed <compiler.wbc> --compare <expected.wbc>]");
      return 2;
    }

    // Never overwrite the seed, the comparison artifact or any source input.
    Path output = Path.of(args[3]);
    if (Files.exists(output, LinkOption.NOFOLLOW_LINKS)) {
      throw new IOException("Bootstrap output already exists: " + output);
    }

    Path workspace = Path.of(args[1]);
    BootstrapCompilerPolicy policy = BootstrapCompilerPolicy.load(workspace);
    Inputs inputs = Inputs.load(workspace, policy);
    byte[] frame = inputs.frame(policy.options().packedFrames());
    byte[] artifact;
    if (args.length == 4) {
      artifact = inputs.stageZero();
    } else {
      byte[] bytes = read(args[5]);
      Program seed = compiler(bytes);
      byte[] expected = read(args[7]);
      compiler(expected);

      // The VM sees neither the expected artifact nor its length. Compare
      // the complete host output before opening a publication path.
      HostExecution host = policy.limits().host();
      Compilation compiled = rebuild(seed, frame, host);
      artifact = compiled.artifact();
      out.println("transitions=" + compiled.transitions() + " limit=" + host.committedTransitions()
          + " output-capacity=" + host.outputBytes());

      compare(expected, artifact);
      out.println("seed " + PackageProject.sha256(bytes) + " comparison=identical");
    }

    Program result = compiler(artifact);
    PackageProject.writeNewAtomically(output, artifact);
    out.println("input " + PackageProject.sha256(frame) + " layout=packed"
        + " options=" + policy.options().identity() + " limits=" + policy.limits().identity());
    out.println("compiler " + PackageProject.sha256(artifact) + " bytes=" + artifact.length
        + " functions=" + result.functions().size() + " archive=" + inputs.tool().identity()
        + " lock=" + inputs.dependencies().lock().identity());
    return 0;
  }

  private static byte[] read(String file) throws IOException {
    return PhysicalEvidenceFile.read(Path.of(file), false, BytecodeFormat.MAX_ARTIFACT_BYTES,
        "Compiler artifact").bytes();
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
    long transitions = 0;
    while (machine.status() != MachineStatus.HALTED) {
      if (transitions == host.committedTransitions() || Thread.currentThread().isInterrupted()) {
        throw new IOException("Compiler stopped after " + transitions + " committed transitions");
      }

      machine.stepWithoutRewindHistory();
      transitions++;
    }

    return new Compilation(machine.hostOutput(), transitions);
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

  private record Inputs(byte[] source, DecodedPackage tool, byte[] core, DecodedPackage library,
      LockedPackageSet dependencies) {
    static Inputs load(Path workspace, BootstrapCompilerPolicy policy) throws IOException {
      PackageProject project = PackageProject.load(workspace.resolve("wheeler-compiler"));
      byte[] source = project.archive();
      byte[] core = PackageProject.load(workspace.resolve("wheeler-core")).archive();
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

      var dependencies = LockedPackageSet.loadWorkspaceMembers(project.root(), tool.manifest(),
          Map.of(library.manifest().name(), library));

      return new Inputs(source, tool, core, library, dependencies);
    }

    byte[] stageZero() throws IOException {
      var target = BootstrapModuleSources.compilerTarget(tool);
      var sources = TargetSourceSet.strictText(target, tool.entries());
      var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
      compiler.validateDirectPackageImports(sources, dependencies.directModuleSources());
      var program = compiler.compilePackageModuleFiles(sources, dependencies.moduleSources(),
          target.module());
      return new BytecodeWriter().write(program);
    }

    byte[] frame(boolean packed) throws IOException {
      // Count libraries before looking at their roots. Otherwise the host
      // could admit two libraries and expose extra modules to stage 0.
      var libraries = library.manifest().targets().stream()
          .filter(target -> target.kind() == TargetKind.LIBRARY).toList();
      if (libraries.size() != 1 || !libraries.getFirst().modular()) {
        throw new IOException("Expected one modular core library");
      }

      byte[] graph = BootstrapModuleSources.derive(tool).canonicalBytes();
      byte[] imports = BootstrapModuleSources.derive(library, libraries.getFirst()).canonicalBytes();

      return BootstrapCompilerInput.locked(dependencies.lock(), source, graph, core, imports, packed);
    }
  }
}
