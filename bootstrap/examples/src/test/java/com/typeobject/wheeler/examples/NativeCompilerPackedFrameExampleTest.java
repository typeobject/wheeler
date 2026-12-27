package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.compile;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableCalls;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableRoot;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.examples.NativeCompilerProductFixtures.Fixture;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** The two compilers must choose identical slots and branch coordinates. */
final class NativeCompilerPackedFrameExampleTest {
  @Test
  void packsTypedConstantsAtJoinsAndKeepsSnapshotsAcrossLoops() throws Exception {
    check(executableCalls("""
        public long sum(long x, long y) { return x + y; }
        """, """
        entry void main() {
          long n = 0;
          while (n < 4) limit 4 {
            long old = n;
            n += 1;
            if (old == 0) { continue; }
            if (old == 3) { break; }
            if (n == 2) { outcome += sum(20, old); } else { outcome += sum(20, 1); }
          }
        }
        """));
  }

  @Test
  void packsForUpdatesAfterNestedWhileExits() throws Exception {
    check(executableRoot("", """
        entry void main() {
          for (long i = 0; i < 4; i = i + 1) limit 4 {
            if (i == 0) { continue; }
            long j = 0;
            while (j < 5) limit 5 {
              j += 1;
              if (j == 1) { continue; }
              if (j == 4) { break; }
              outcome += 7;
            }
          }
        }
        """));
  }

  @Test
  void distinguishesReverseCallsFromAnOrdinaryName() throws Exception {
    // Both package comparison loops count down with a local named reverse.
    check(executableRoot("", """
        private void reverse() { outcome += 1; }
        private rev void bump() { outcome += 4; }
        entry void main() {
          long reverse = 2;
          while (0 < reverse) limit 2 {
            reverse -= 1;
            reverse();
          }
          reverse = 40;
          bump();
          reverse bump();
          outcome += reverse;
        }
        """));
  }

  @Test
  void separatesResultSlotsParameterRunsAndAggregateWindows() throws Exception {
    check(executableCalls("""
        public record Pair(long a, long b) {}
        public Pair pair(long a, long b) { return new Pair(a, b); }
        """, """
        private rev long next(long n) { return n + 1; }
        theorem Undo proves inverse(next);
        entry void main() {
          long[3] numbers = new long[3](20, 21, 20);
          long[] items = slice(numbers, 0, 2);
          Pair result = pair(next(items[0]), items[1]);
          outcome = result.a + result.b;
        }
        """));
  }

  @Test
  void sharesNominalSequencesAcrossQualifiedConstructorsAndBareParameters() throws Exception {
    check(executableCalls("""
        public variant Choice { case Empty(); case Value(long n); }
        public Choice first(Choice[] items) { return items[0]; }
        public Choice[2] identity(Choice[2] items) { return items; }
        """, """
        entry void main() {
          Choice[2] items = identity(new calls.leaf::Choice[2](new Choice.Value(42), new Choice.Empty()));
          calls.leaf::Choice[] part = slice(items, 0, 1);
          Choice selected = first(part);
          match (selected) {
            case Choice.Value(long n) { outcome = n; }
            case Choice.Empty() { outcome = -1; }
          }
        }
        """));
  }

  @Test
  void keepsSlotVariantsPrivateToTheirDefiningModule() throws Exception {
    check(executableCalls("""
        public long answer() {
          Slot<long> item = new Slot<long>.Holding(21);
          long result = 0;
          match (item) {
            case Slot<long>.Vacant() { result = -1; }
            case Slot<long>.Holding(long n) { result = n; }
          }
          return result;
        }
        public record Box(long value) {}
        """, """
        private Slot<long> first(Slot<long>[] batch) { return batch[0]; }
        entry void main() {
          Box box = new Box(answer());
          Slot<long>[2] items = new Slot<long>[2](new Slot<long>.Holding(box.value),
              new Slot<long>.Vacant());
          Slot<long> item = first(slice(items, 0, 1));
          match (item) {
            case Slot<long>.Vacant() { outcome = -1; }
            case Slot<long>.Holding(long n) { outcome = n + box.value; }
          }
        }
        """));
  }

  @Test
  void packsHistoryStatementsWithoutConsumingLocalOperands() throws Exception {
    check(executableRoot("", """
        entry void main() {
          long commit = 21;
          checkpoint();
          outcome = commit + commit;
        }
        """));
  }

  @Test
  void keepsNamedReversibleResultsOutOfTheLocalWindow() throws Exception {
    check(executableRoot("", """
        private rev long difference(long a, long b) {
          long next = a + 1;
          long result = a - b;
          return result;
        }
        theorem Undo proves inverse(difference);
        entry void main() { outcome = difference(43, 1); }
        """));
  }

  @Test
  void checksTheOriginalProofSubjectBeforeRemovingReads() throws Exception {
    String members = """
        private long read(long value) { return value; }
        theorem Large proves steps(read, 4000000);
        theorem Bound proves steps(read, 2);
        entry void main() { outcome = read(42); }
        """;
    check(executableRoot("", members));

    // The packed return fits one step. The source also reads the parameter.
    var invalid = executableRoot("", members.replace("read, 2", "read, 1"));
    assertThrows(CompilerException.class, invalid::referenceArtifact);
    assertRejected(serializedCompiler(), frame(invalid), 4096);
  }

  @Test
  void preservesReborrowsAndDropsAndRejectsAShortOutput() throws Exception {
    Fixture fixture = executableCalls("""
        public void write(borrow mut bytes target) { setByte(target, 0, 21); }
        public long sum(borrow bytes x, borrow bytes y) { return x[0] + y[0]; }
        """, """
        private void forward(borrow mut bytes target) {
          write(target);
          outcome = sum(target, target);
        }
        entry void main() {
          region arena = new region(1, 1);
          bytes data = allocateBytes(arena, 1);
          forward(data);
          drop(data);
          drop(arena);
        }
        """);

    int size = check(fixture);
    assertRejected(serializedCompiler(), frame(fixture), size - 1);
  }

  private static byte[] frame(Fixture fixture) {
    byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
    input[3] |= (byte) 0x80;
    return input;
  }

  private static int check(Fixture fixture) throws Exception {
    Map<String, String> files = new LinkedHashMap<>();
    fixture.sources().forEach((path, data) -> files.put(path, new String(data, StandardCharsets.UTF_8)));
    String root = fixture.manifest().root();
    var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    var expected = new BytecodeWriter().write(compiler.compileModuleFiles(files, root));
    assertTrue(expected.length < fixture.referenceArtifact().length);

    var machine = new VirtualMachine(compile(expected, frame(fixture), root));
    var start = machine.snapshot();
    machine.run();
    assertEquals(42, machine.global("outcome"));
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(start, machine.snapshot());
    machine.run();
    assertEquals(42, machine.global("outcome"));
    return expected.length;
  }
}
