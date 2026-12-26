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
  void qualifiesDependencyClaimsAndRebasesSubjectsThroughTheCompilerEntry() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableProofs("theorem Limit proves steps(local, 8);");
    var linked = new BytecodeReader().read(fixture.referenceArtifact());
    assertEquals(List.of("calls.leaf::Limit", "calls.leaf::Leaf", "calls.middle::Limit", "Limit"),
        linked.proofCertificates().stream().map(proof -> proof.name()).toList());
    assertCompiles(fixture, 42);
  }

  @Test
  void insertsResultSlotsOnlyForReversibleBodiesInSourceOrder() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls("""
        private long first() { return 42; }
        private rev long next(long token) { return token + 1; }
        public long answer() { return first(); }
        private rev boolean copy(boolean value) { return value; }
        theorem Next proves inverse(next);
        theorem Again proves inverse(next);
        theorem First proves steps(first, 8);
        """, """
        private rev void empty() {}
        entry void main() { outcome = answer(); }
        theorem Empty proves inverse(empty);
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void linksMixedBorrowedAndReversibleHelpersWithoutAnEntryGlobal() throws Exception {
    var executable = compile(NativeCompilerProductFixtures.callableChain());
    var run = new VirtualMachine(executable);
    var initial = run.snapshot();
    run.run();
    while (run.historySize() > 0) {
      run.rewindOne();
    }

    assertEquals(initial, run.snapshot());
    run.run();
  }

  @Test
  void rejectsClaimsBeforePublishingAnyLinkedProgram() throws Exception {
    var compiler = serializedCompiler();
    for (var fixture : List.of(
        NativeCompilerProductFixtures.executableProofs("theorem Limit proves steps(local, 1);"),
        NativeCompilerProductFixtures.executableProofs("theorem Bad proves inverse(local);"),
        NativeCompilerProductFixtures.executableCalls(
            "public long answer() { return 42; } theorem Bad proves steps(answer, 1);",
            "entry void main() { outcome = answer(); }"))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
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
  void rejectsInvalidFramesAndUnresolvedConstantsWithoutPublishing() throws Exception {
    var compiler = serializedCompiler();
    var qualified = NativeCompilerProductFixtures.executableQualifiedValues();
    byte[] damaged = qualified.archive().clone();
    damaged[damaged.length - 1] ^= 1;
    byte[] graph = qualified.manifest().canonicalBytes();
    var unresolved = NativeCompilerProductFixtures.executableRoot("import product.values;",
        "private const long BAD = MISSING; entry void main() { outcome += VALUE; }");

    for (byte[] input : List.of(
        new byte[3], new byte[4], new byte[] {0, 0, 0, 0, (byte) 0xff},
        new byte[] {-1, -1, -1, -1, 0},
        CompilerMachineRunner.frame(qualified.archive(), new byte[0]),
        CompilerMachineRunner.frame(damaged, graph),
        CompilerMachineRunner.frame(unresolved.archive(), unresolved.manifest().canonicalBytes()))) {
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

  private static Program compile(Fixture fixture) throws Exception {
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
    return executable;
  }

  private static void assertCompiles(Fixture fixture, long outcome) throws Exception {
    var run = new VirtualMachine(compile(fixture));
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
