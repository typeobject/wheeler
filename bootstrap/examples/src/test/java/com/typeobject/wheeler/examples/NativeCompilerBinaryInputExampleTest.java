package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.examples.NativeCompilerProductFixtures.Fixture;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Runs the serialized compiler executable on framed package and source inputs. */
final class NativeCompilerBinaryInputExampleTest {
  @Test
  void compilesAnArchiveWithOnlyTheExecutableRoot() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("",
        "private long read() { return 19; } entry void main() { outcome = read(); }");
    assertCompiles(fixture, 19);
  }

  @Test
  void keepsLocalNamesSeparateFromQualifiedImports() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;",
        "private const long product = 7; private const long VALUE = 2; "
            + "entry void main() { outcome += product.values::VALUE; outcome += VALUE; }");
    assertCompiles(fixture, 15);
  }

  @Test
  void compilesTheQualifiedRootThroughTheCompilerEntry() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableQualifiedValues(), -42);
  }

  @Test
  void compilesAChainBeyondTheFixedSourceFramesThroughTheCompilerEntry() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableForwardingChain(256), 41);
  }

  @Test
  void linksAnImportedCallToFunctionZeroThroughTheCompilerEntry() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "public long answer() { return 42; }", "entry void main() { outcome = answer(); }");
    assertCompiles(fixture, 42);
  }

  @Test
  void relocatesLocalAndImportedCallsWithTheSameSourceOrdinal() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "private long value() { return 42; } public long answer() { return value(); }",
        "private long read() { return calls.leaf::answer(); } "
            + "entry void main() { outcome = read(); }");
    assertCompiles(fixture, 42);
  }

  @Test
  void compilesAnExecutableBeyondTheInterpreterFunctionTable() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableCallChain(25), 42);
  }

  @Test
  void rejectsIncompleteCallableProductsBeforePublication() throws Exception {
    String entry = "entry void main() { outcome = answer(); }";
    String helper = "public long answer() { return 42; }";
    var compiler = serializedCompiler();
    for (var fixture : List.of(
        NativeCompilerProductFixtures.executableCalls("private long answer() { return 42; }", entry),
        NativeCompilerProductFixtures.executableCalls("record Peer(long value) {} " + helper, entry),
        NativeCompilerProductFixtures.executableCalls("state long extra = 0; " + helper, entry),
        NativeCompilerProductFixtures.executableCalls(helper, "private void run() {}"),
        NativeCompilerProductFixtures.executableCalls(helper, "entry void main() { outcome = missing(); }"))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsInvalidFramesAndUnsupportedClosuresWithoutPublishing() throws Exception {
    var compiler = serializedCompiler();
    var qualified = NativeCompilerProductFixtures.executableQualifiedValues();
    byte[] damaged = qualified.archive().clone();
    damaged[damaged.length - 1] ^= 1;
    byte[] graph = qualified.manifest().canonicalBytes();
    var callable = NativeCompilerProductFixtures.callableChain();
    var unresolved = NativeCompilerProductFixtures.executableRoot("import product.values;",
        "private const long BAD = MISSING; entry void main() { outcome += VALUE; }");

    for (byte[] input : List.of(
        new byte[3], new byte[4], new byte[] {0, 0, 0, 0, (byte) 0xff},
        new byte[] {-1, -1, -1, -1, 0},
        CompilerMachineRunner.frame(qualified.archive(), new byte[0]),
        CompilerMachineRunner.frame(damaged, graph),
        CompilerMachineRunner.frame(unresolved.archive(), unresolved.manifest().canonicalBytes()),
        CompilerMachineRunner.frame(callable.archive(), callable.manifest().canonicalBytes()))) {
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsAnArtifactOneByteOverCapacityBeforeWriting() throws Exception {
    var compiler = serializedCompiler();
    for (var fixture : List.of(NativeCompilerProductFixtures.executableQualifiedValues(),
        NativeCompilerProductFixtures.executableCallChain(2))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, fixture.referenceArtifact().length - 1);
    }
  }

  private static void assertRejected(Program compiler, byte[] input, int capacity) {
    var machine = VirtualMachine.withBinaryInput(compiler, input, capacity);
    assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
    assertEquals(0, machine.global("verification"));
    assertEquals(0, machine.global("finalCursor"));
    assertEquals(0, machine.global("codeStart"));
    assertArrayEquals(new byte[capacity], machine.hostOutput());
  }

  private static Program serializedCompiler() throws Exception {
    var bytes = new BytecodeWriter().write(CompilerSources.minimalCompilerProgram());
    return new BytecodeReader().read(bytes);
  }

  private static void assertCompiles(Fixture fixture, long outcome) throws Exception {
    byte[] expected = fixture.referenceArtifact();
    byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
    var machine = VirtualMachine.withBinaryInput(serializedCompiler(), input, expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);

    assertEquals(1, machine.global("verification"));
    assertEquals(expected.length, machine.global("finalCursor"));
    // Section six carries the code. Read its offset from the reference file.
    long codeStart = ByteBuffer.wrap(expected).order(ByteOrder.LITTLE_ENDIAN).getLong(40 + 5 * 32 + 8);
    assertEquals(codeStart, machine.global("codeStart"));
    assertArrayEquals(expected, machine.hostOutput());

    var executable = new BytecodeReader().read(machine.hostOutput());
    assertEquals(fixture.manifest().root() + "::main",
        executable.function(executable.entryFunctionId()).name());
    var run = new VirtualMachine(executable);
    var initial = run.snapshot();
    run.run();
    assertEquals(outcome, run.global("outcome"));
    while (run.historySize() > 0) {
      run.rewindOne();
    }

    assertEquals(initial, run.snapshot());
    run.run();
    assertEquals(outcome, run.global("outcome"));
  }
}
