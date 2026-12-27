package com.typeobject.wheeler.examples;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Executes compiler fixtures across committed transitions without retaining rewind state. */
public final class CompilerMachineRunner {
  private CompilerMachineRunner() {}

  /** A zero archive length leaves the rest of the input for one source. */
  static VirtualMachine singleSource(Program compiler, byte[] source, int capacity) {
    return VirtualMachine.withBinaryInput(compiler, frame(new byte[0], source), capacity);
  }

  static byte[] frame(byte[] archive, byte[] payload) {
    return ByteBuffer.allocate(Integer.BYTES + archive.length + payload.length)
        .order(ByteOrder.LITTLE_ENDIAN).putInt(archive.length).put(archive).put(payload).array();
  }

  /** Runs from an empty-history boundary without supplying rewind evidence. */
  public static void runWithoutRewindHistory(VirtualMachine machine) {
    while (machine.status() != MachineStatus.HALTED) {
      machine.stepWithoutRewindHistory();
    }
  }
}
