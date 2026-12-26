package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeException;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.BufferKind;
import com.typeobject.wheeler.core.vm.BufferValue;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** The byte and identity publishers must agree on the entire verified artifact. */
final class NativeCompilerAtomicLinkedContainerExampleTest {
  private static final int SECTIONS = 6;
  private static final int HEADER = 40;
  private static final int ROW = 32;

  @Test
  void publishesOneVerifiedContainerAndIdentity() throws Exception {
    Program publisher = program();
    byte[] artifact = artifact();
    byte[] expected = MessageDigest.getInstance("SHA-256").digest(artifact);
    for (byte[] input : List.of(artifact, reverseStorage(artifact))) {
      VirtualMachine machine = prepare(publisher, input, artifact.length + 1);
      while (machine.global("published") == 0) {
        machine.stepWithoutRewindHistory();
      }

      assertEquals(artifact.length, machine.global("length"));
      assertEquals(SECTIONS, machine.global("sections"));
      assertEquals(197, machine.hostOutput()[artifact.length] & 255);
      BufferValue identity = identity(machine);
      byte[] actual = new byte[expected.length];
      for (int index = 0; index < actual.length; index++) {
        actual[index] = identity.elements().get(index).byteValue();
      }

      assertArrayEquals(expected, actual);
      CompilerMachineRunner.runWithoutRewindHistory(machine);
      assertArrayEquals(artifact, machine.hostOutput());
      new VirtualMachine(new BytecodeReader().read(machine.hostOutput())).run();
    }
  }

  @Test
  void rejectsBadFramingCapacityAndCodeWithoutChangingEitherBuffer() throws Exception {
    Program publisher = program();
    byte[] artifact = artifact();
    byte[] malformed = artifact.clone();
    view(malformed).putInt(HEADER + ROW, 1);
    byte[] invalid = artifact.clone();
    invalid[offset(artifact, 5)] = (byte) 255;
    assertThrows(BytecodeException.class, () -> new BytecodeReader().read(invalid));

    for (byte[] input : List.of(malformed, invalid, artifact)) {
      int capacity = input == artifact ? artifact.length - 1 : artifact.length;
      VirtualMachine machine = prepare(publisher, input, capacity);
      byte[] output = machine.hostOutput().clone();
      BufferValue identity = identity(machine);
      VmTrap trap = assertThrows(VmTrap.class,
          () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
      assertEquals(VmTrap.Code.ASSERTION, trap.code());
      assertArrayEquals(output, machine.hostOutput());
      assertEquals(identity, identity(machine));
      assertEquals(0, machine.global("published"));
      assertEquals(0, machine.global("length"));
      assertEquals(0, machine.global("sections"));
    }
  }

  private static byte[] artifact() {
    return new WheelerCompiler().compileToBytecode("""
        classical class Atomic {
          entry void main() { long value = 1; assert(value == 1); }
        }
        """);
  }

  private static VirtualMachine prepare(Program program, byte[] input, int capacity) {
    VirtualMachine machine = VirtualMachine.withBinaryInput(program, input, capacity);
    while (machine.global("prepared") == 0) {
      machine.stepWithoutRewindHistory();
    }

    return machine;
  }

  private static BufferValue identity(VirtualMachine machine) {
    return machine.snapshot().buffers().stream()
        .filter(buffer -> buffer.kind() == BufferKind.BYTES && buffer.length() == 32)
        .findFirst().orElseThrow();
  }

  private static ByteBuffer view(byte[] bytes) {
    return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
  }

  private static int offset(byte[] bytes, int section) {
    return Math.toIntExact(view(bytes).getLong(HEADER + ROW * section + 8));
  }

  // The input is a section archive. Change storage order without changing
  // any section byte or its logical rank in the directory.
  private static byte[] reverseStorage(byte[] bytes) {
    int cursor = HEADER + ROW * SECTIONS;
    byte[] reordered = Arrays.copyOf(bytes, bytes.length);
    for (int section = SECTIONS - 1; section >= 0; section--) {
      int row = HEADER + ROW * section;
      int length = Math.toIntExact(view(bytes).getLong(row + 16));
      System.arraycopy(bytes, offset(bytes, section), reordered, cursor, length);
      view(reordered).putLong(row + 8, cursor);
      cursor += length;
    }

    return reordered;
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.atomic_linked_container"));
    CoreSources.addBinaryClosure(sources);
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    sources.put("AtomicLinkedContainerExample.w", """
        module example.atomic_linked_container;

        import wheeler.compiler.closure.atomic_linked_container;
        import wheeler.core.encoding.binary;

        classical class AtomicLinkedContainerExample {
          state long length = 0;
          state long sections = 0;
          state long prepared = 0;
          state long published = 0;

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(1568, 4);
            words types = allocate(arena, 64);
            words starts = allocate(arena, 64);
            words lengths = allocate(arena, 64);
            bytes identity = allocateBytes(arena, 32);
            long section = 0;
            while (section < 6) limit 6 {
              long row = 40 + section * 32;
              set(types, section, readUnsigned(input, row, 4));
              set(starts, section, readUnsigned(input, row + 8, 8));
              set(lengths, section, readUnsigned(input, row + 16, 8));
              section += 1;
            }

            setByte(identity, 0, 209);
            setByte(output, 0, 193);
            setByte(output, bufferLength(output) - 1, 197);
            prepared = 1;
            AtomicLinkedContainerPlan plan = publishAtomicLinkedContainer(
              input, bufferLength(input), 6, types, starts, lengths, output, identity
            );
            length = plan.length;
            sections = plan.sectionCount;
            published = 1;
            setOutputLength(output, length);

            drop(identity);
            drop(lengths);
            drop(starts);
            drop(types);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.atomic_linked_container");
  }
}
