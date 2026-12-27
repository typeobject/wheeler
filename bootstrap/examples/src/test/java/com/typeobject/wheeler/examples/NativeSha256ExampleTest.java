package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Conformance tests for the provider-free Wheeler SHA-256 implementation. */
class NativeSha256ExampleTest {
  private static final long PHYSICAL_MANIFEST_BASE_TRANSITIONS = 1_000_000;
  private static final long MAX_TRANSITIONS_PER_INPUT_BYTE = 200;

  @Test
  void hashesThePhysicalBoundedCompilerManifest() throws Exception {
    byte[] input = CompilerSources.bootstrapModuleManifest().canonicalBytes();
    VirtualMachine machine = VirtualMachine.withBinaryInput(program(), input, 32);
    long transitionBudget = Math.addExact(
        PHYSICAL_MANIFEST_BASE_TRANSITIONS,
        Math.multiplyExact(MAX_TRANSITIONS_PER_INPUT_BYTE, input.length));
    long transitions = 0;
    while (machine.status() != MachineStatus.HALTED
        && transitions < transitionBudget) {
      machine.stepWithoutRewindHistory();
      transitions += 1;
    }

    assertEquals(47_584_468, transitions);
    assertEquals(MachineStatus.HALTED, machine.status());
    assertArrayEquals(MessageDigest.getInstance("SHA-256").digest(input), machine.hostOutput());
  }

  @Test
  void everyDigestFunctionFitsTheNativeFrame() throws Exception {
    var functions = program().functions().stream()
        .filter(function -> function.name().startsWith("wheeler.crypto.sha256::"))
        .toList();
    assertTrue(functions.stream().anyMatch(function -> function.name().endsWith("::hashSha256Range")));
    for (var function : functions) {
      assertTrue(function.localCount() <= 256,
          () -> function.name() + " needs " + function.localCount() + " locals");
    }
  }

  @Test
  void wheelerHashesTextBinaryAndPaddingBoundaries() throws Exception {
    Program program = program();
    assertDigest(program, new byte[0], true);
    assertDigest(program, "abc".getBytes(StandardCharsets.US_ASCII), false);
    assertDigest(program, sequence(55), false);
    assertDigest(program, sequence(56), false);
    assertDigest(program, sequence(64), false);
    assertDigest(program, sequence(100), false);
    assertDigest(program, sequence(120), true);
    assertDigest(program, sequence(129), false);
  }

  private static Program program() throws Exception {
    Path root = Path.of("../wheeler-conformance/src/main/wheeler/crypto");
    return new WheelerCompiler().compileModuleFiles(
        Map.of(
            "NativeSha256.w", Files.readString(root.resolve("NativeSha256.w")),
            "Sha256.w", CoreSources.read("crypto/Sha256.w")),
        "wheeler.conformance.crypto.sha256_main");
  }

  private static void assertDigest(
      Program program, byte[] input, boolean verifyRewind) throws Exception {
    VirtualMachine machine = VirtualMachine.withBinaryInput(program, input, 32);
    var initial = machine.snapshot();

    machine.run();

    assertEquals(input.length, machine.global("inputLength"));
    assertEquals(32, machine.global("digestLength"));
    assertArrayEquals(
        MessageDigest.getInstance("SHA-256").digest(input),
        machine.hostOutput());
    if (verifyRewind) {
      while (machine.historySize() > 0) {
        machine.rewindOne();
      }
      assertEquals(initial, machine.snapshot());
    }
  }

  private static byte[] sequence(int length) {
    byte[] result = new byte[length];
    for (int index = 0; index < length; index++) {
      result[index] = (byte) (index * 37 + 11);
    }
    return result;
  }
}
