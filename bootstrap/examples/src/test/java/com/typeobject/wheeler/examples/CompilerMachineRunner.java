package com.typeobject.wheeler.examples;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.PackageLock;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.HexFormat;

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

  /** Take the expected identities from the lock, independently of the WPK bytes under test. */
  static byte[] lockedFrame(
      PackageLock lock, byte[] tool, byte[] graph, byte[] library, byte[] libraryGraph) {
    if (lock.entries().size() != 1 || !lock.entries().getFirst().dependencies().isEmpty()) {
      throw new IllegalArgumentException("Expected one leaf package in the compiler lock");
    }

    var selected = lock.entries().getFirst();
    var hex = HexFormat.of();
    int header = 5 * Integer.BYTES + 3 * 32;
    return ByteBuffer.allocate(header + tool.length + graph.length + library.length + libraryGraph.length)
        .order(ByteOrder.LITTLE_ENDIAN)
        .putInt(-1).putInt(tool.length).putInt(graph.length)
        .putInt(library.length).putInt(libraryGraph.length)
        .put(hex.parseHex(lock.rootManifestIdentity()))
        .put(hex.parseHex(selected.archiveIdentity()))
        .put(hex.parseHex(selected.manifestIdentity()))
        .put(tool).put(graph).put(library).put(libraryGraph).array();
  }

  /** Runs from an empty-history boundary without supplying rewind evidence. */
  public static void runWithoutRewindHistory(VirtualMachine machine) {
    while (machine.status() != MachineStatus.HALTED) {
      machine.stepWithoutRewindHistory();
    }
  }
}
