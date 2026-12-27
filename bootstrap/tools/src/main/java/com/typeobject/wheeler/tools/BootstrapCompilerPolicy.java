package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimits.HostExecution;
import com.typeobject.wheeler.packageformat.BootstrapCompilerLimitsParser;
import com.typeobject.wheeler.packageformat.BootstrapCompilerOptions;
import com.typeobject.wheeler.packageformat.BootstrapCompilerOptionsParser;
import java.io.IOException;
import java.nio.file.Path;
import java.util.Arrays;

/** Binds evidence to the one layout and resource policy the compiler entry implements. */
record BootstrapCompilerPolicy(BootstrapCompilerOptions options, BootstrapCompilerLimits limits) {
  private static final BootstrapCompilerOptions PACKED =
      new BootstrapCompilerOptions("bootstrap-1", false, true);
  private static final BootstrapCompilerLimits LIMITS = new BootstrapCompilerLimits(
      32_768, 4_096, 256, 4_096, 16_384, 131_072, 1, 32 * 1024 * 1024,
      VirtualMachine.MAX_CALL_DEPTH, Math.toIntExact(Program.DEFAULT_MAX_STEPS),
      new HostExecution(4 * 1024 * 1024, 4_000_000_000L));

  static BootstrapCompilerPolicy load(Path workspace) throws IOException {
    Path directory = workspace.resolve("bootstrap/compiler");
    byte[] options = PhysicalEvidenceFile.read(directory.resolve(BootstrapCompilerOptions.FILE_NAME),
        false, 256, "Compiler options").bytes();
    byte[] limits = PhysicalEvidenceFile.read(directory.resolve(BootstrapCompilerLimits.FILE_NAME),
        false, 512, "Compiler limits").bytes();

    // Most limits live in the Wheeler passes and VM. Accepting arbitrary
    // numbers here would record a policy those passes never executed.
    if (!Arrays.equals(options, PACKED.canonicalBytes())
        || !Arrays.equals(limits, LIMITS.canonicalBytes())) {
      throw new IOException("Compiler options or limits differ from the bootstrap policy");
    }

    return new BootstrapCompilerPolicy(new BootstrapCompilerOptionsParser().parse(options),
        new BootstrapCompilerLimitsParser().parse(limits));
  }

  static void check(Program program, int length) throws IOException {
    long instructions = 0;
    for (var function : program.functions()) {
      instructions += function.forward().size() + function.inverse().size();
      if (function.localCount() > 256 || function.parameterCount() > 64) {
        throw new IOException("Compiler frame exceeds its window: " + function.name());
      }
    }

    if (length > LIMITS.host().outputBytes() || program.maxSteps() != LIMITS.steps()
        || program.maxHistoryRecords() != Program.DEFAULT_MAX_HISTORY
        || program.functions().size() > LIMITS.declarations()
        || instructions > LIMITS.instructions()) {
      throw new IOException("Compiler artifact exceeds the bootstrap policy");
    }
  }
}
