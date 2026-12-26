package com.typeobject.wheeler.examples;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.examples.NativeCompilerArchiveClosureProgram.PhysicalModule;
import java.util.List;

/** Builds focused programs over selected physical compiler products. */
final class NativeCompilerPhysicalPrograms {
  private NativeCompilerPhysicalPrograms() {}

  static Program comparable(PhysicalModule module) throws Exception {
    return NativeCompilerArchiveClosureProgram.program(
        /* compilePhysicalProducts= */ true,
        List.of(module),
        List.of());
  }

  static Program metadata() throws Exception {
    return NativeCompilerArchiveClosureProgram.program(
        /* compilePhysicalProducts= */ false,
        NativeCompilerArchiveClosureProgram.PHYSICAL_MODULES,
        NativeCompilerArchiveClosureProgram.PHYSICAL_CALLABLE_MODULES);
  }

  static void runClosure(VirtualMachine machine, Program program) {
    try {
      CompilerMachineRunner.runWithoutRewindHistory(machine);
    } catch (VmTrap trap) {
      var snapshot = machine.snapshot();
      var frames = snapshot.selectedFrames().stream()
          .map(frame -> program.function(frame.functionId()).name() + "@" + frame.programCounter())
          .toList();
      long liveBytes = snapshot.regions().stream().mapToLong(region -> region.usedBytes()).sum();
      long owner = machine.global("physicalModuleOwner");
      var regions = snapshot.regions();

      throw new AssertionError(
          "Counted closure trapped for physical owner " + owner + " in " + frames
              + " regions=" + regions.size()
              + " buffers=" + snapshot.buffers().size() + " liveBytes=" + liveBytes
              + " lastRegion=" + (regions.isEmpty() ? "none" : regions.getLast()),
          trap);
    }
  }
}
