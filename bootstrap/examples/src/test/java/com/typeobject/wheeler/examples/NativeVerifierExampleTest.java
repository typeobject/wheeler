package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Conformance tests for Wheeler-native canonical bytecode verification. */
class NativeVerifierExampleTest {
  @Test
  void checksCoherentEffectsInBothDirectionsWithoutAProof() throws Exception {
    var verifier = verifierProgram();
    byte[] artifact = new WheelerCompiler().compileToBytecode("""
        classical class Coherent {
          coherent rev void outer() { inner(); }
          coherent rev void inner() {}
          rev void mark() { checkpoint(); }
          entry void main() { outer(); }
        }
        """);
    var accepted = VirtualMachine.withBinaryInput(verifier, artifact);
    accepted.run();
    assertEquals(1, accepted.global("verification"));

    // Remove the caller's reversible bit, remove the callee's coherent
    // bit, then forge coherence on a method that takes a checkpoint.
    var data = ByteBuffer.wrap(artifact).order(ByteOrder.LITTLE_ENDIAN);
    int first = Math.toIntExact(data.getLong(40 + 4 * 32 + 8)) + 4;
    for (int row = 0; row < 3; row++) {
      int flags = first + row * 40 + 8;
      assertEquals(row == 2 ? 1 : 3, data.getInt(flags));
      byte[] damaged = artifact.clone();
      damaged[flags] ^= (byte) (row == 0 ? 1 : 2);
      assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, damaged)::run);
    }

    // Redirect just the inverse call to a reversible, noncoherent method.
    int inverse = instructionOffset(artifact, 0x0201);
    assertEquals(1, data.getLong(inverse + 8));
    artifact[inverse + 8] = 2;
    assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, artifact)::run);
  }

  @Test
  void checksVariantElementIdsInBothSequenceTables() throws Exception {
    var verifier = verifierProgram();
    byte[] artifact = new WheelerCompiler().compileToBytecode("""
        classical class Sequences {
          variant Item { case Missing(); case Found(long n); }
          void accept(Item[1] items, Item[] part) {}
          entry void main() {}
        }
        """);
    var accepted = VirtualMachine.withBinaryInput(verifier, artifact);
    accepted.run();
    assertEquals(1, accepted.global("verification"));

    // No operation reads these arguments. Only the descriptor pass can
    // catch an unknown element ID or an array with no elements.
    var data = ByteBuffer.wrap(artifact).order(ByteOrder.LITTLE_ENDIAN);
    int types = Math.toIntExact(data.getLong(40 + 2 * 32 + 8));
    int arrayElement = types + 16;
    int sliceElement = arrayElement + 16;
    for (int offset : new int[] {arrayElement, sliceElement}) {
      assertEquals(0x20000000, data.getInt(offset));
      byte[] damaged = artifact.clone();
      damaged[offset] = 1;
      assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, damaged)::run);
    }

    assertEquals(1, data.getInt(arrayElement + 4));
    artifact[arrayElement + 4] = 0;
    assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, artifact)::run);
  }

  private static Program verifierProgram() throws Exception {
    Path root = Path.of("../wheeler-conformance/src/main/wheeler/compiler");
    var modules = new LinkedHashMap<>(
        CompilerSources.moduleClosure("wheeler.compiler.verifier"));
    CoreSources.addBinaryClosure(modules);
    modules.put("NativeVerifier.w", Files.readString(root.resolve("NativeVerifier.w")));
    return new WheelerCompiler().compileModuleFiles(
        modules, "wheeler.conformance.compiler.native_verifier");
  }

  @Test
  void wheelerVerifiesACanonicalBinaryArtifactAndRewinds() throws Exception {
    var verifier = verifierProgram();
    WheelerCompiler compiler = new WheelerCompiler();
    byte[] artifact = compiler.compileToBytecode(
        "classical class NativeSubject { state long value = 4; "
            + "entry void main() { value += 3; assert(value == 7); } }");
    VirtualMachine machine = VirtualMachine.withBinaryInput(verifier, artifact);
    var initial = machine.snapshot();

    machine.run();

    assertEquals(artifact.length, machine.global("artifactLength"));
    assertEquals(1, machine.global("verification"));
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());

    // The verifier must catch a barrier in either direction without
    // depending on an inverse theorem. Both opcodes have an empty payload.
    byte[] history = compiler.compileToBytecode(
        "classical class History { rev void mark() { checkpoint(); } "
            + "entry void main() { mark(); commit(); } }");
    var checked = VirtualMachine.withBinaryInput(verifier, history);
    checked.run();
    assertEquals(1, checked.global("verification"));

    int checkpoint = instructionOffset(history, 0x0301);
    for (int offset : new int[] {checkpoint, checkpoint + 16}) {
      byte[] damaged = history.clone();
      assertEquals(0x0301, ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN).getShort(offset));
      damaged[offset] = 2;
      assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, damaged)::run);
    }

    byte[] extraOperand = history.clone();
    extraOperand[checkpoint + 2] = 1;
    assertThrows(VmTrap.class, VirtualMachine.withBinaryInput(verifier, extraOperand)::run);

    byte[] binaryInputArtifact = compiler.compileToBytecode(
        "classical class BinarySubject { state long length = 0; "
            + "entry void main(borrow byteview source) { length = bufferLength(source); } }");
    VirtualMachine binaryInputVerification = VirtualMachine.withBinaryInput(
        verifier, binaryInputArtifact);
    binaryInputVerification.run();
    assertEquals(1, binaryInputVerification.global("verification"));

    byte[] logicalNegationArtifact = compiler.compileToBytecode(
        "classical class NegationSubject { state long selected = 0; "
            + "entry void main() { boolean enabled = !false; "
            + "if (enabled) { selected = 1; } } }");
    VirtualMachine logicalNegationVerification = VirtualMachine.withBinaryInput(
        verifier, logicalNegationArtifact);
    logicalNegationVerification.run();
    assertEquals(1, logicalNegationVerification.global("verification"));

    byte[] doneArtifact = compiler.compileToBytecode(
        "classical class DoneSubject { record Receipt(Done completion) {} "
            + "Done complete() { return done; } entry void main() { "
            + "Receipt receipt = new Receipt(complete()); } }");
    VirtualMachine doneVerification = VirtualMachine.withBinaryInput(verifier, doneArtifact);
    doneVerification.run();
    assertEquals(1, doneVerification.global("verification"));

    byte[] slotArtifact = compiler.compileToBytecode(
        "classical class SlotSubject { Slot<Slot<long>> nested() { "
            + "return new Slot<Slot<long>>.Holding(new Slot<long>.Vacant()); } "
            + "Slot<long[2]> pair() { return new Slot<long[2]>.Holding("
            + "new long[2](2, 3)); } entry void main() { "
            + "Slot<Slot<long>> value = nested(); Slot<long[2]> values = pair(); } }");
    VirtualMachine slotVerification = VirtualMachine.withBinaryInput(verifier, slotArtifact);
    slotVerification.run();
    assertEquals(1, slotVerification.global("verification"));

    byte[] resultSlotArtifact = compiler.compileToBytecode(
        "classical class ReversibleResultSubject { rev long minusOne() { return -1; } "
            + "theorem minusOneInverse proves inverse(minusOne); entry void main() { "
            + "long value = minusOne(); assert(value == -1); } }");
    VirtualMachine resultSlotVerification = VirtualMachine.withBinaryInput(
        verifier, resultSlotArtifact);
    resultSlotVerification.run();
    assertEquals(1, resultSlotVerification.global("verification"));

    byte[] malformedResultSlot = resultSlotArtifact.clone();
    int resultTransition = instructionOffset(malformedResultSlot, 0x0207);
    malformedResultSlot[resultTransition] = 0;
    malformedResultSlot[resultTransition + 1] = 4;
    VirtualMachine rejectedResultSlot = VirtualMachine.withBinaryInput(
        verifier, malformedResultSlot);
    assertThrows(VmTrap.class, rejectedResultSlot::run);

    byte[] preservedResultArtifact = compiler.compileToBytecode(
        "classical class PreservedResultSubject { rev long identity(long source) { "
            + "return source; } entry void main() { long value = identity(42); } }");
    VirtualMachine preservedResultVerification = VirtualMachine.withBinaryInput(
        verifier, preservedResultArtifact);
    preservedResultVerification.run();
    assertEquals(1, preservedResultVerification.global("verification"));

    byte[] malformedPreservedResult = preservedResultArtifact.clone();
    int preservedTransition = instructionOffset(malformedPreservedResult, 0x0209);
    malformedPreservedResult[preservedTransition + 16] = 1;
    VirtualMachine rejectedPreservedResult = VirtualMachine.withBinaryInput(
        verifier, malformedPreservedResult);
    assertThrows(VmTrap.class, rejectedPreservedResult::run);

    byte[] computedResultArtifact = compiler.compileToBytecode(
        "classical class ComputedResultSubject { rev long add(long source) { "
            + "return source + 8; } entry void main() { long value = add(34); "
            + "assert(value == 42); } }");
    VirtualMachine computedResultVerification = VirtualMachine.withBinaryInput(
        verifier, computedResultArtifact);
    computedResultVerification.run();
    assertEquals(1, computedResultVerification.global("verification"));

    byte[] malformedComputedResult = computedResultArtifact.clone();
    int computedTransition = instructionOffset(malformedComputedResult, 0x020a);
    ByteBuffer.wrap(malformedComputedResult)
        .order(ByteOrder.LITTLE_ENDIAN)
        .putLong(computedTransition + 24, 0x0420);
    VirtualMachine rejectedComputedResult = VirtualMachine.withBinaryInput(
        verifier, malformedComputedResult);
    assertThrows(VmTrap.class, rejectedComputedResult::run);

    byte[] computedSourcesArtifact = compiler.compileToBytecode(
        "classical class ComputedSourcesSubject { "
            + "rev long add(long left, long right) { return left + right; } "
            + "entry void main() { long value = add(34, 8); assert(value == 42); } }");
    VirtualMachine computedSourcesVerification = VirtualMachine.withBinaryInput(
        verifier, computedSourcesArtifact);
    computedSourcesVerification.run();
    assertEquals(1, computedSourcesVerification.global("verification"));

    byte[] malformedComputedSources = computedSourcesArtifact.clone();
    int computedSourcesTransition = instructionOffset(malformedComputedSources, 0x020b);
    ByteBuffer.wrap(malformedComputedSources)
        .order(ByteOrder.LITTLE_ENDIAN)
        .putLong(computedSourcesTransition + 32, 2);
    VirtualMachine rejectedComputedSources = VirtualMachine.withBinaryInput(
        verifier, malformedComputedSources);
    assertThrows(VmTrap.class, rejectedComputedSources::run);

    byte[] invalidDone = doneArtifact.clone();
    int doneConstant = instructionOffset(invalidDone, 0x0400);
    invalidDone[doneConstant + 16] = 1;
    VirtualMachine rejectedDone = VirtualMachine.withBinaryInput(verifier, invalidDone);
    assertThrows(VmTrap.class, rejectedDone::run);

    byte[] malformed = artifact.clone();
    malformed[0] = 0;
    VirtualMachine rejected = VirtualMachine.withBinaryInput(verifier, malformed);
    assertThrows(VmTrap.class, rejected::run);
  }

  private static int instructionOffset(byte[] artifact, int expectedOpcode) {
    ByteBuffer bytes = ByteBuffer.wrap(artifact).order(ByteOrder.LITTLE_ENDIAN);
    int directory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(directory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(directory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == expectedOpcode) {
        return cursor;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("missing opcode " + expectedOpcode);
  }
}
