package com.typeobject.wheeler.compiler;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.core.vm.VirtualMachine;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** A temporary for a parameter read still names the caller's loan. */
final class SourceReborrowTest {
  @ParameterizedTest
  @ValueSource(strings = {"words", "bytes", "longmap", "region"})
  void rejectsTwoExclusiveReborrowsOfOneParameter(String type) {
    String source = """
        classical class Reborrow {
          void take(borrow mut TYPE first, long index, borrow mut TYPE last) {}
          void forward(borrow mut TYPE data) { take(data, 0, data); }
          entry void main() {}
        }
        """.replace("TYPE", type);

    CompilerException error = assertThrows(
        CompilerException.class, () -> new WheelerCompiler().compile(source));

    assertTrue(error.getMessage().contains("cannot alias multiple mutable parameters"));
  }

  @Test
  void separatesCallWindowsAndAllowsRepeatedSharedReads() {
    var program = new WheelerCompiler().compile("""
        classical class Reborrow {
          state long answer = 0;
          long sum(borrow bytes first, borrow byteview last) {
            return first[0] + last[0];
          }
          void write(borrow mut bytes first, borrow mut bytes last) {
            setByte(first, 0, 21);
            setByte(last, 0, 1);
          }
          void forward(borrow mut bytes left, borrow mut bytes right) {
            write(left, right);
            write(right, left);
            answer = sum(right, right);
          }
          entry void main() {
            region arena = new region(2, 2);
            bytes left = allocateBytes(arena, 1);
            bytes right = allocateBytes(arena, 1);
            forward(left, right);
            drop(right);
            drop(left);
            drop(arena);
          }
        }
        """);
    var machine = new VirtualMachine(program);
    var start = machine.snapshot();

    machine.run();
    assertEquals(42, machine.global("answer"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(start, machine.snapshot());
  }
}
