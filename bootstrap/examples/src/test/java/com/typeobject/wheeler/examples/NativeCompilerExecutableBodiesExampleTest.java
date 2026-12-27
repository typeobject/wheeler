package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.compile;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableCalls;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableRoot;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.examples.NativeCompilerProductFixtures.Fixture;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Compare the original typed bodies and execute the linked entry. */
final class NativeCompilerExecutableBodiesExampleTest {
  @Test
  void carriesARecordThroughAnImportedResultAndAnArgument() throws Exception {
    check(executableCalls("""
        public record Pair(long first, long second) {}
        public Pair swap(Pair pair) { return new Pair(pair.second, pair.first); }
        public long read(Pair pair) { return pair.first; }
        """, """
        private record Pair(boolean ok) {}
        private calls.leaf::Pair copy(calls.leaf::Pair input) { return input; }
        entry void main() {
          calls.leaf::Pair pair = new calls.leaf::Pair(7, 42);
          outcome = read(calls.leaf::swap(copy(pair)));
        }
        """));
  }

  @Test
  void usesTheDeclaringOwnerForAChainOfFieldReads() throws Exception {
    check(executableCalls("""
        public record Leaf(long value) {}
        public record Node(Leaf child) {}
        public Node node(long value) { return new Node(new Leaf(value)); }
        """, """
        private record Leaf(boolean value) {}
        entry void main() { outcome = node(42).child.value; }
        """));
  }

  @Test
  void bindsTheVariantArmBeforeEvaluatingItsFields() throws Exception {
    check(executableRoot("", """
        record Pair(long first, long second) {}
        variant Read { case Empty(); case Value(Pair pair); }
        private Read read(Pair pair) { return new Read.Value(pair); }
        private Read pass(Read result) { return result; }
        entry void main() {
          Pair pair = new Pair(30, 12);
          Read result = pass(read(pair));
          match (result) {
            case Read.Value(Pair value) { outcome = value.first + value.second; }
            case Read.Empty() { outcome = 1; }
          }
        }
        """));
  }

  @Test
  void joinsNestedMatchesOnlyWhenAnArmFallsThrough() throws Exception {
    check(executableCalls("""
        public variant Read { case Empty(); case Value(long number); case Failed(); }
        public Read read(long value) { return new Read.Value(value); }
        """, """
        private long choose(Read input) {
          long result = 1;
          match (input) {
            case Read.Failed() { return 0; }
            case Read.Value(long first) {
              match (read(2)) {
                case Read.Empty() { return 3; }
                case Read.Failed() { return 4; }
                case Read.Value(long second) { result = first + second; }
              }
            }
            case Read.Empty() { result = 5; }
          }
          return result;
        }
        entry void main() { outcome = choose(read(40)); }
        """));
  }

  @Test
  void numbersBodyOnlyArraysBeforeLaterSignaturesAndFields() throws Exception {
    check(executableRoot("", """
        private long early() { return new long[1](40)[0]; }
        record Flags(boolean[2] bits) {}
        private long[3] numbers() { return new long[3](1, 2, 3); }
        entry void main() {
          Flags flags = new Flags(new boolean[2](false, true));
          long[3] values = numbers();
          if (flags.bits[1]) { outcome = early() + values[1]; }
        }
        """));
  }

  @Test
  void bindsArraysAndSlicesWithoutNominalsOrCompoundSignatures() throws Exception {
    check(executableRoot("", """
        entry void main() {
          long[3] values = new long[3](7, 42, 8);
          long[] view = slice(values, 1, 2);
          outcome = view[0];
        }
        """));
  }

  @Test
  void bindsImportedArrayPayloadsAndPassesTheSliceToAHelper() throws Exception {
    check(executableCalls("""
        public variant Read { case Some(long[2] pair); case Empty(); }
        public long read(long[] values) { return values[0]; }
        """, """
        entry void main() {
          Read result = new Read.Some(new long[2](1, 42));
          match (result) {
            case Read.Some(long[2] pair) { outcome = read(slice(pair, 1, 1)); }
            case Read.Empty() { outcome = 0; }
          }
        }
        """));
  }

  @Test
  void rejectsWrongArrayExtentsAndSliceTypesBeforePublication() throws Exception {
    var compiler = serializedCompiler();
    for (String body : List.of("long[0] a = new long[0]();",
        "long[2] a = new long[2](1);", "long[1] a = new long[1](true);",
        "long[2] a = new long[1](42);", "long[] a = slice(42, 0, 1);",
        "long[] a = slice(new long[1](1), false, 1);",
        "boolean[] a = slice(new long[1](1), 0, 1);",
        "outcome = new long[1](42)[false];")) {
      var fixture = executableRoot("", "entry void main() { outcome = 7; " + body + " }");
      assertThrows(CompilerException.class, fixture::referenceArtifact, body);
      assertRejected(compiler, frame(fixture), 4096);
    }
  }

  @Test
  void rejectsTwoMutableReborrowsOfTheSameParameter() throws Exception {
    var compiler = serializedCompiler();
    for (String type : List.of("words", "bytes", "longmap", "region")) {
      var fixture = executableRoot("", """
          private void take(borrow mut TYPE first, long middle, borrow mut TYPE last) {}
          private void forward(borrow mut TYPE value) { take(value, 0, value); }
          entry void main() { outcome = 42; }
          """.replace("TYPE", type));

      assertRejected(compiler, frame(fixture), 4096);
      assertThrows(CompilerException.class, fixture::referenceArtifact, type);
    }
  }

  @Test
  void checksEachMatchArmBeforePublishing() throws Exception {
    var compiler = serializedCompiler();
    for (String arms : List.of("", "case Read.Empty() {}",
        "case Read.Empty() {} case Read.Empty() {}",
        "case Read.Value(long n) {} case Other.Empty() {}",
        "case Read.Value(boolean n) {} case Read.Empty() {}",
        "case Read.Value() {} case Read.Empty() {}",
        "case Read.Value(long n) {} case Read.Empty(long extra) {}")) {
      var fixture = executableRoot("", """
          variant Read { case Value(long n); case Empty(); }
          variant Other { case Empty(); }
          entry void main() {
            outcome = 42;
            match (new Read.Value(3)) { %s }
          }
          """.formatted(arms));
      assertThrows(CompilerException.class, fixture::referenceArtifact, arms);
      assertRejected(compiler, frame(fixture), 4096);
    }
  }

  @Test
  void reversesCallsAndImmediateStateChangesInOrder() throws Exception {
    check(executableRoot("import product.values;", """
        private rev void add() { outcome += product.values::VALUE; }
        private rev void flip() { outcome ^= -1; }
        private rev void both() {
          add();
          assert(outcome == 13);
          flip();
          outcome -= -56;
        }
        theorem Undo proves inverse(both);
        entry void main() {
          both();
          assert(outcome == 42);
          reverse both();
          assert(outcome == 0);
          add();
          flip();
          reverse { add(); flip(); }
          assert(outcome == 0);
          both();
        }
        """));
  }

  @Test
  void distinguishesImmediateStateAssertionsFromComputedConditions() throws Exception {
    check(executableRoot("import product.values;", """
        entry void main() {
          outcome = -9223372036854775808;
          assert(outcome == -9223372036854775808);
          outcome = product.values::VALUE;
          assert(outcome == product.values::VALUE);
          long copy = outcome;
          assert(copy == 13);
          assert(outcome == copy + 0);
          outcome += 29;
        }
        """));
  }

  @Test
  void rejectsInvalidInverseSourcesBeforePublication() throws Exception {
    var compiler = serializedCompiler();
    for (String body : List.of("outcome = 1;", "outcome += true;", "outcome += 1 + 2;",
        "reverse ordinary();", "ordinary();", "reverse { outcome += 1; }",
        "assert(outcome == false);", "assert(outcome < 1);", "reverse read();")) {
      var fixture = executableRoot("", """
          private void ordinary() {}
          private rev long read() { return 1; }
          private rev void invalid() { %s }
          entry void main() { outcome = 7; }
          """.formatted(body));
      assertThrows(CompilerException.class, fixture::referenceArtifact, body);
      assertRejected(compiler, frame(fixture), 4096);
    }
  }

  @Test
  void writesRawAsciiAfterEvaluatingTheOffsetOnce() throws Exception {
    check(executableRoot("", """
        private long offset() { outcome += 1; return 1; }
        entry void main() {
          region arena = new region(/* bytes= */ 8, /* allocations= */ 1);
          bytes data = allocateBytes(arena, 8);
          writeAscii(data, 0, "");
          writeAscii(data, offset(), " ]})!");
          outcome += data[4];
          drop(data);
          drop(arena);
        }
        """));
  }

  @Test
  void rejectsForeignPrivateAndMistypedFieldsWithoutPublishing() throws Exception {
    var compiler = serializedCompiler();
    for (String body : List.of("outcome = read(new Item(42));",
        "outcome = read(new calls.leaf::Item(true));",
        "outcome = read(new calls.leaf::Item(1, 2));",
        "outcome = make().missing;", "outcome = make().value.extra;",
        "calls.leaf::Secret value = new calls.leaf::Secret(42);",
        "Item wrong = make();")) {
      var fixture = executableCalls("""
          public record Item(long value) {}
          private record Secret(long value) {}
          public Item make() { return new Item(42); }
          public long read(Item input) { return input.value; }
          """, "record Item(long value) {} entry void main() { " + body + " }");
      assertThrows(CompilerException.class, fixture::referenceArtifact, body);
      assertRejected(compiler, frame(fixture), 4096);
    }
  }

  private static byte[] frame(Fixture fixture) {
    return CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
  }

  private static void check(Fixture fixture) throws Exception {
    var expected = fixture.referenceArtifact();
    var program = compile(expected, frame(fixture), fixture.manifest().root());
    var machine = new VirtualMachine(program);
    var initial = machine.snapshot();
    machine.run();
    assertEquals(42, machine.global("outcome"));
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
    machine.run();
    assertEquals(42, machine.global("outcome"));
  }
}
