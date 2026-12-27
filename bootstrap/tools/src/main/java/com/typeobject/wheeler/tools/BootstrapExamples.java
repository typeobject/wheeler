package com.typeobject.wheeler.tools;

import static java.nio.charset.StandardCharsets.UTF_8;

import com.typeobject.wheeler.compiler.SourceModuleInspection;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeFormat;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageManifest.Target;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

/** Compares one compiler with the locked example package in a private bootstrap export. */
final class BootstrapExamples {
  private BootstrapExamples() {}

  public static void main(String[] args) throws IOException {
    if (args.length != 1 && args.length != 3) {
      throw new IllegalArgumentException("Expected output directory and optional seed and identity");
    }

    Seed seed = args.length == 1 ? null : Seed.load(Path.of(args[1]), args[2]);
    run(Path.of("."), Path.of(args[0]), seed, System.out);
  }

  record Seed(Program program, String identity) {
    static Seed load(Path file, String expected) throws IOException {
      var seed = PhysicalEvidenceFile.read(file, false, BytecodeFormat.MAX_ARTIFACT_BYTES,
          "Example compiler");
      if (!seed.identity().equals(expected)) {
        throw new IOException("Example compiler changed before execution");
      }

      return new Seed(BootstrapCompilerCommand.compiler(seed.bytes()), seed.identity());
    }
  }

  static void run(Path workspace, Path output, Seed seed, PrintStream out) throws IOException {
    Files.createDirectory(output);
    Path inputs = output.resolveSibling("inputs");
    if (seed == null) {
      Files.createDirectory(inputs);
    }

    var policy = BootstrapCompilerPolicy.load(workspace);
    var host = policy.limits().host();
    var project = PackageProject.load(workspace.resolve("wheeler-examples"));
    var codec = new PackageArchive();
    var examples = codec.decode(project.archive());
    var manifest = examples.manifest();
    if (!manifest.name().equals("wheeler.examples")
        || !manifest.profile().equals(policy.options().profile())) {
      throw new IOException("Expected the bootstrap example package");
    }

    var dependencies = LockedPackageSet.loadWorkspaceMembers(project.root(), manifest, Map.of(
        "wheeler.core", codec.decode(PackageProject.load(workspace.resolve("wheeler-core")).archive()),
        "wheeler.compiler", codec.decode(PackageProject.load(workspace.resolve("wheeler-compiler")).archive())));
    var libraries = dependencies.moduleSources();
    var direct = dependencies.directModuleSources();
    var entries = examples.entries();
    out.println("examples " + examples.identity() + " " + dependencies.lock().identity() + " "
        + manifest.identity() + " " + manifest.targets().size() + " "
        + (seed == null ? "-" : seed.identity()) + " " + host.committedTransitions() + " "
        + host.outputBytes());

    // Every target gets a reference. A directory name cannot tell us which
    // programs need quantum lowering. Several quantum tutorials are classical.
    for (Target target : manifest.targets()) {
      String name = target.name();
      try {
        Example example = select(target, entries, libraries, direct);
        byte[] artifact = example.reference();
        long transitions = 0;
        boolean supported = example.kind() == ProgramKind.CLASSICAL;
        if (seed == null) {
          PackageProject.writeNewAtomically(inputs.resolve(name + ".frame"), example.frame());
        } else if (supported) {
          var compiled = BootstrapCompilerCommand.rebuild(seed.program(), example.frame(), host);
          artifact = compiled.artifact();
          transitions = compiled.transitions();
        }

        Execution execution = supported ? exercise(name, example.reference(), artifact) : null;
        if (seed == null || supported) {
          PackageProject.writeNewAtomically(output.resolve(name + ".wbc"), artifact);
        }

        out.println(name + " " + example.kind() + " " + PackageProject.sha256(example.frame())
            + " " + PackageProject.sha256(artifact) + " " + transitions + " "
            + (execution == null ? "deferred" : execution.report()));
      } catch (IOException | RuntimeException failure) {
        throw new IOException("Example " + name + ": " + failure.getMessage(), failure);
      }
    }

    ArtifactSetManifest.write(output, out);
  }

  record Example(byte[] frame, ProgramKind kind, byte[] reference) {}

  static Example select(Target target, Map<String, byte[]> entries,
      Map<String, String> libraries, Map<String, String> direct) throws IOException {
    if (target.kind() != TargetKind.DEPLOYABLE) {
      throw new IOException("Expected an executable example");
    }

    var compiler = new WheelerCompiler();
    var sources = TargetSourceSet.strictText(target, entries);
    byte[] root = entries.get(target.root());
    List<byte[]> files;
    int ordinal;
    Program program;
    if (target.modular()) {
      if (!SourceModuleInspection.inspect(root).name().equals(target.module())) {
        throw new IOException("Example root path and module disagree");
      }

      // Share selection with package builds. Strict UTF-8 lets us recover
      // the original bytes, including comments and line endings, in name order.
      compiler.validateDirectPackageImports(sources, direct);
      var selected = WheelerCompiler.selectPackageModules(sources, libraries, target.module());
      files = selected.values().stream().map(text -> text.getBytes(UTF_8)).toList();
      ordinal = List.copyOf(selected.keySet()).indexOf(target.module());
      program = compiler.compileModules(selected, target.module());
    } else {
      files = List.of(root);
      ordinal = 0;
      program = compiler.compile(sources.get(target.root()));
    }

    byte[] reference = new BytecodeWriter().write(program);
    return new Example(BootstrapCompilerInput.sources(files, ordinal), program.kind(), reference);
  }

  // Keep input bytes and output capacity fixed across both hosts and all
  // stages. A binary example must never pass through a UTF-8 decoder.
  private record Fixture(String mode, String input, String output) {
    static Fixture forTarget(String name) {
      return switch (name) {
        case "hostbinaryinput" -> new Fixture("binary", "00ff7f80", "0080");
        case "hostinput" -> text("A\u00a2", "A!");
        case "utf8lexer" -> text("long x2=123;/*c*/", "123");
        default -> new Fixture("none", "-", "-");
      };
    }

    private static Fixture text(String input, String output) {
      var hex = HexFormat.of();
      return new Fixture("utf8", hex.formatHex(input.getBytes(UTF_8)), hex.formatHex(output.getBytes(UTF_8)));
    }

    VirtualMachine machine(Program program) {
      if (mode.equals("none")) {
        return new VirtualMachine(program);
      }

      byte[] bytes = HexFormat.of().parseHex(input);
      int capacity = output.length() / 2;
      return mode.equals("binary") ? VirtualMachine.withBinaryInput(program, bytes, capacity)
          : new VirtualMachine(program, bytes, capacity);
    }
  }

  record Execution(long steps, int rewound, Fixture fixture) {
    String report() {
      return steps + " " + rewound + " " + fixture.mode() + " " + fixture.input() + " " + fixture.output();
    }
  }

  static Execution exercise(String name, byte[] reference, byte[] artifact) throws IOException {
    BootstrapCompilerCommand.compare(reference, artifact);
    Program program = new BytecodeReader().read(artifact);
    if (!Arrays.equals(artifact, new BytecodeWriter().write(program))
        || program.maxSteps() != Program.DEFAULT_MAX_STEPS
        || program.maxHistoryRecords() != Program.DEFAULT_MAX_HISTORY) {
      throw new IOException("Unexpected example encoding or limits");
    }

    Fixture fixture = Fixture.forTarget(name);
    VirtualMachine machine = fixture.machine(program);
    var initial = machine.snapshot();
    machine.run();
    var halted = machine.snapshot();
    byte[] output = machine.hostOutput();
    String hex = output.length == 0 ? "-" : HexFormat.of().formatHex(output);
    if (!hex.equals(fixture.output())) {
      throw new IOException("Unexpected example output");
    }

    // Calibration commits just before halt. Only that last instruction
    // can rewind. Every other classical example must reach its starting state.
    int rewound = machine.historySize();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    var previous = machine.snapshot();
    if (name.equals("calibrationcompiler")
        ? rewound != 1 || previous.sequence() == 0 || previous.sequence() + 1 != halted.sequence()
        : !previous.equals(initial)) {
      throw new IOException("Unexpected rewind boundary");
    }

    machine.run();
    if (!machine.snapshot().equals(halted) || !Arrays.equals(machine.hostOutput(), output)) {
      throw new IOException("Replay changed the example result");
    }

    return new Execution(halted.sequence(), rewound, fixture);
  }
}
