package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Exercise name resolution directly so the width pass cannot hide malformed coordinates. */
final class NativeCompilerIntrinsicSlotsExampleTest {
  @Test
  void checksTheOpeningDelimiterOfEachIntrinsicCall() throws Exception {
    Program program = driver();
    check(program, "return bufferLength(a);", "lengthWidth", 6);
    check(program, "return bufferLength[a);", "lengthWidth", -1);
    check(program, "long n = utf8Scalar(b, a);", "scalarWidth", 10);
    check(program, "long n = utf8Scalar[b, a);", "scalarWidth", -1);
  }

  @Test
  void requiresTheClosingParenthesisAfterTheLastForwardedSource() throws Exception {
    Program program = driver();
    check(program, "return f();", "returned", 27904);
    check(program, "return f(b);", "returned", 27649);
    check(program, "return f(c, b);", "returned", 65536 + 2 * 256 + 1);
    check(program, "return f(c, b, a);", "returned", 16777216 + 0x020100);
    check(program, "return f(c, a, b, c);", "returned", 33554432 + 0x02000102);
    check(program, "return f(a, a, a, b, c);", "returned", 29440);
    check(program, "return f(a, a, a, b, c, b);", "returned", 29696);
    check(program, "return f(a, a, a, b, c, b, a);", "returned", 29952);

    for (String call : List.of("f(a]", "f(a b)", "f(a,)", "f(a,b,c,a,b,c,d)",
        "f(a,b,c,a,b,c,a,b)", "f(a,b,c,a,b,c,a]")) {
      check(program, "return " + call + ";", "returned", -1);
    }
  }

  @Test
  void rejectsASourceThatWouldCarryIntoTheNextPackedDigit() throws Exception {
    // Three parameters, fifteen 16-local calls and five two-local
    // declarations use 253 slots. An update uses one more slot.
    var history = new StringBuilder();
    for (int i = 0; i < 15; i++) {
      history.append("long v").append(i).append(" = f(a,b,c,a,b,c,a); ");
    }
    for (int i = 0; i < 5; i++) {
      history.append("long x").append(i).append(" = 1; ");
    }

    Program program = driver();
    String last = history + "x0 += 1; long last = 1; ";
    String beyond = history + "x0 += 1; x0 += 1; long last = 1; ";
    check(program, last + "return f(a, last);", "returned", 65536 + 255);
    check(program, beyond + "return f(a, last);", "returned", -1);
    check(program, last + "set(a, b, last);", "intrinsic", 131077);
    check(program, last + "set(a, b, last);", "secondary", 511);
    check(program, beyond + "set(a, b, last);", "intrinsic", -1);
    check(program, beyond + "return a[last];", "intrinsic", -1);
    check(program, beyond + "return f(a, b, c, a, b, c, last);", "returned", -1);
  }

  @Test
  void keepsWriteIndexAndValueInDistinctDigits() throws Exception {
    Program program = driver();
    check(program, "put(b, c, a);", "primary", 1);
    check(program, "put(b, c, a);", "secondary", 512);
    check(program, "setByte(c, a, b);", "secondary", 1);
    check(program, "return c[a];", "primary", 2);
    check(program, "return utf8Width(a, c);", "secondary", 2);
    check(program, "long n = utf8Scalar(c, b);", "secondary", 1);
    check(program, "return bufferLength(c);", "secondary", 0);
    check(program, "setByte(b, c, missing);", "intrinsic", -1);
  }

  private static void check(Program program, String source, String field, long expected) {
    byte[] input = ("pad a b c " + source).getBytes(StandardCharsets.UTF_8);
    var machine = new VirtualMachine(program, input);
    var before = machine.snapshot();
    machine.run();
    assertEquals(expected, machine.global(field), source);

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(before, machine.snapshot());
  }

  private static Program driver() throws Exception {
    var sources = new LinkedHashMap<String, String>();
    for (String module : List.of("module_linker", "scalar_return_call_resolution",
        "operands", "secondary_operands", "borrowed_intrinsic_syntax")) {
      sources.putAll(CompilerSources.moduleClosure("wheeler.compiler." + module));
    }
    sources.put("SlotDriver.w", """
        module example.slot_driver;
        import wheeler.compiler.borrowed_intrinsic_kinds;
        import wheeler.compiler.borrowed_intrinsic_resolution;
        import wheeler.compiler.borrowed_intrinsic_syntax;
        import wheeler.compiler.module_linker;
        import wheeler.compiler.operands;
        import wheeler.compiler.scalar_return_call_resolution;
        import wheeler.compiler.secondary_operands;
        import wheeler.compiler.source_scalars;
        import wheeler.compiler.statement_opcodes;
        import wheeler.compiler.tokens;
        classical class SlotDriver {
          state long lengthWidth = 0;
          state long scalarWidth = 0;
          state long returned = 0;
          state long intrinsic = 0;
          state long primary = 0;
          state long secondary = 0;

          entry void main(borrow utf8 source) {
            region arena = new region(98832, 4);
            words kinds = allocate(arena, 4096);
            words starts = allocate(arena, 4096);
            words lengths = allocate(arena, 4096);
            words prior = allocate(arena, 66);
            long count = scanSemanticTokens(source, kinds, starts, lengths);
            set(prior, 0, -1);
            set(prior, 1, -2);
            set(prior, 2, -3);

            long size = 3;
            long head = 4;
            long token = head;
            while (token < count - 1) limit 4096 {
              if (punctuationAt(source, kinds, starts, token, PUNCTUATION_SEMICOLON)) {
                set(prior, size, head);
                size += 1;
                head = token + 1;
              }

              token += 1;
            }

            lengthWidth = borrowedIntrinsicStatementWidth(
              source, kinds, starts, head, STATEMENT_RETURN_BUFFER_LENGTH_NAMED
            );
            scalarWidth = borrowedIntrinsicStatementWidth(
              source, kinds, starts, head, STATEMENT_LOCAL_UTF8_SCALAR_NAMED
            );

            long kind = statementOpcode(source, starts, lengths, head);
            ResolvedScalarReturnCall call = resolveScalarReturnCall(
              source, starts, lengths, prior, size, head, kind
            );
            returned = call.opcode;

            ResolvedBorrowedIntrinsic result = resolveBorrowedIntrinsic(
              source, starts, lengths, prior, size, head, kind
            );
            intrinsic = result.opcode;
            if (-1 < intrinsic) {
              primary = sequenceStatementOperand(source, starts, lengths, head, prior, size);
              secondary = sequenceStatementSecondaryOperand(source, starts, lengths, head, prior, size);
            }

            drop(prior);
            drop(lengths);
            drop(starts);
            drop(kinds);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.slot_driver");
  }
}
