package com.typeobject.wheeler.compiler;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import org.junit.jupiter.api.Test;

/** Checks execution across both physical layouts and the serialized program boundary. */
final class PackedFrameTest {
  private final WheelerCompiler source = new WheelerCompiler();
  private final WheelerCompiler packed = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);

  @Test
  void sharesTypedLiteralsAcrossBranchesWithoutChangingSnapshots() {
    check("""
        long choose(long input, boolean flag) {
          long saved = input;
          if (flag) { input += 1; } else { input += 2; }
          if (input == 1) { return saved; }
          return input + saved + 1;
        }
        entry void main() { answer = choose(9, false) + choose(10, true); }
        """, 43);
  }

  @Test
  void preservesLoopLimitsAndBranchesAcrossAnInnerUpdate() {
    check("""
        entry void main() {
          long i = 0;
          long upper = 5;
          while (i < upper) limit 5 {
            long previous = i;
            i += 1;
            if (previous == 1) { continue; }
            if (previous == 4) { break; }
            answer += previous;
          }
        }
        """, 5);
  }

  @Test
  void packsNestedWindowsAndPreservesEveryInverseAndResultPair() {
    var program = check("""
        record Pair(long left, long right) {}
        rev long next(long token) { return token + 1; }
        long sum(long x, long y) {
          Pair pair = new Pair(x, y);
          return pair.left + pair.right;
        }
        entry void main() {
          long value = 20;
          value = next(value);
          answer = sum(sum(value, 0), next(20));
        }
        """, 42);

    var inverse = program.functions().stream().filter(f -> f.reversible()).findFirst().orElseThrow();
    assertTrue(inverse.implicitResultSlot());
    assertEquals(Opcode.RETURN_RESULT_SLOT, inverse.inverse().getLast().opcode());
  }

  @Test
  void keepsLoanTransfersAndTheOrderOfStateReads() {
    check("""
        long tick() { answer += 1; return answer; }
        long combine(long x, long y) { return x * 10 + y; }
        void fill(borrow mut words data) { set(data, 0, combine(tick(), tick())); }
        void forward(borrow mut words data) { fill(data); fill(data); }
        entry void main() {
          region arena = new region(8, 1);
          words data = allocate(arena, 1);
          forward(data);
          answer += data[0];
          drop(data);
          drop(arena);
        }
        """, 38);
  }

  @Test
  void rejectsInvalidReborrowsBeforeRemovingTemporaryReads() {
    String text = program("""
        void pair(borrow mut bytes left, borrow mut bytes right) {}
        void forward(borrow mut bytes data) { pair(data, data); }
        entry void main() {}
        """);

    var original = assertThrows(CompilerException.class, () -> source.compile(text));
    var optimized = assertThrows(CompilerException.class, () -> packed.compile(text));
    assertEquals(original.getMessage(), optimized.getMessage());
  }

  @Test
  void checksStepCertificatesAgainstTheOriginalBody() {
    String members = """
        long read(long value) { return value; }
        theorem Bound proves steps(read, 2);
        entry void main() { answer = read(42); }
        """;
    Program result = check(members, 42);
    assertEquals(1, result.function(0).forward().size());

    // Packing removes one read. It cannot make an invalid proof true.
    String invalid = program(members.replace("read, 2", "read, 1"));
    var original = assertThrows(CompilerException.class, () -> source.compile(invalid));
    var optimized = assertThrows(CompilerException.class, () -> packed.compile(invalid));
    assertEquals(original.getMessage(), optimized.getMessage());
  }

  @Test
  void refusesToDropAQuantumWorkflowWhenChangingLayouts() {
    String text = """
        quantum class Probe {
          state long measured = 0;
          qreg q = new qreg(1);
          unitary void invert() { X(q[0]); }
          entry void main() { prepare(q, 0); invert(); measured = measure(q); }
        }
        """;
    source.compile(text);
    var failure = assertThrows(CompilerException.class, () -> packed.compile(text));
    assertTrue(failure.getMessage().contains("packed frames require a classical program"));
  }

  @Test
  void preservesOverflowAfterEarlierEffects() {
    String text = program("""
        entry void main() {
          long high = 9223372036854775807;
          answer = 11;
          high = high + 1;
          answer = high;
        }
        """);

    for (var compiler : new WheelerCompiler[] {source, packed}) {
      var vm = new VirtualMachine(compiler.compile(text));
      var trap = assertThrows(VmTrap.class, vm::run);
      assertTrue(trap.getMessage().contains("overflow"));
      assertEquals(11, vm.global("answer"));
    }
  }

  private static String program(String members) {
    return "classical class Pack { state long answer = 0; " + members + " }";
  }

  private Program check(String members, long expected) {
    String text = program(members);
    Program reference = source.compile(text);
    Program result = packed.compile(text);
    var writer = new BytecodeWriter();
    byte[] artifact = writer.write(result);

    assertTrue(artifact.length < writer.write(reference).length);
    assertArrayEquals(artifact, writer.write(packed.compile(text)));
    assertEquals(reference.proofCertificates(), result.proofCertificates());
    for (var function : reference.functions()) {
      if (function.reversible()) {
        assertEquals(function, result.function(function.id()));
      }
    }

    for (var input : new Program[] {reference, new BytecodeReader().read(artifact)}) {
      var vm = new VirtualMachine(input);
      var start = vm.snapshot();
      vm.run();
      assertEquals(expected, vm.global("answer"));

      while (vm.historySize() > 0) {
        vm.rewindOne();
      }

      assertEquals(start, vm.snapshot());
      vm.run();
      assertEquals(expected, vm.global("answer"));
    }

    return result;
  }
}
