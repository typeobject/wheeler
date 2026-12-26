package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Instruction;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Checks the join between source order, relative branch operands and private output. */
final class NativeCompilerRootCompositionExampleTest {
  private static final int CAPACITY = 262_144;
  private static final int SENTINEL = 211;

  @Test
  void rebasesBothExitsFromTheLastByteWindowInSourceOrder() throws Exception {
    var program = program();
    check(program, 0, code(5, 5), true);
    check(program, 0, code(6, 5), false);
    check(program, 0, code(5, -1), false);

    // Each malformed header still fits the source buffer. Neither one
    // may redirect the patch to a word inside a constant or a later row.
    var bytes = code(5, 5);
    bytes[24 + 4] = 16;
    check(program, 0, bytes, false);

    bytes = code(5, 5);
    bytes[24 + 24 + 2] = 1;
    check(program, 0, bytes, false);
  }

  @Test
  void rejectsOverlappingOriginsBadOrdinalsAndLateExcessBeforePublication() throws Exception {
    var program = program();
    for (int mutation = 1; mutation <= 8; mutation++) {
      check(program, mutation, code(5, 5), false);
    }
  }

  private static byte[] code(long conditional, long jump) {
    return NativeInstructionBytes.encode(List.of(
        Instruction.of(Opcode.LOCAL_CONST, 0, 42),
        Instruction.of(Opcode.LOCAL_CONST, 1, 1),
        Instruction.of(Opcode.JUMP_IF_ZERO, 1, conditional),
        Instruction.of(Opcode.LOCAL_CONST, 2, 0x0000001800020431L),
        Instruction.of(Opcode.RETURN_VALUE, 2),
        Instruction.of(Opcode.JUMP, jump),
        Instruction.of(Opcode.RETURN_VALUE, 0)));
  }

  private static void check(Program program, int mutation, byte[] code, boolean valid) {
    var input = new byte[CAPACITY];
    input[0] = (byte) mutation;
    System.arraycopy(code, 0, input, CAPACITY - code.length, code.length);
    var machine = VirtualMachine.withBinaryInput(program, input, CAPACITY);
    machine.run();

    assertEquals(valid ? 1 : 0, machine.global("valid"), "mutation " + mutation);
    var expected = valid ? Arrays.copyOf(code(6, 6), CAPACITY) : new byte[CAPACITY];
    if (!valid) {
      expected[0] = (byte) SENTINEL;
    }
    expected[CAPACITY - 1] = (byte) SENTINEL;
    assertArrayEquals(expected, machine.hostOutput(), "mutation " + mutation);
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_source_composition"));
    CoreSources.addBinaryClosure(sources);
    sources.put("RootComposition.w", """
        module example.root_composition;

        import wheeler.compiler.closure.callable_source_composition;

        classical class RootComposition {
          state long valid = 0;
          private const long CAPACITY = 262144;
          private const long FIRST = CAPACITY - 144;

          // Store the last instruction first in the table. Its position
          // in the code stream follows the guarded child at ordinal two.
          private void prepare(borrow mut words statements, borrow mut words direct) {
            set(statements, 8193, 1);
            set(statements, 8194, 3);
            set(statements, 8195, 2);
            set(statements, 4099, 1);
            set(statements, 12289, 10);
            set(statements, 12290, 30);
            set(statements, 12291, 20);
            set(statements, 20481, 1);
            set(statements, 24577, 1);

            set(direct, 0, 2);
            set(direct, 1, 1);
            set(direct, 8192, 1);
            set(direct, 8193, 5);
            set(direct, 8194, 1);
            set(direct, 12288, CAPACITY - 16);
            set(direct, 12289, FIRST + 24);
            set(direct, 12290, FIRST);
            set(direct, 16384, 16);
            set(direct, 16385, 104);
            set(direct, 16386, 24);
          }

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(/* bytes= */ 987648, /* allocations= */ 14);
            words statements = allocate(arena, 28672);
            words direct = allocate(arena, 28672);
            words calls = allocate(arena, 256);
            words callWindows = allocate(arena, 768);
            words loops = allocate(arena, 2304);
            words loopWindows = allocate(arena, 768);
            words signatures = allocate(arena, 12288);
            words directTypes = allocate(arena, 12288);
            words callTypes = allocate(arena, 12288);
            words loopTypes = allocate(arena, 12288);
            words results = allocate(arena, 64);
            words returns = allocate(arena, 192);
            words functions = allocate(arena, 320);
            words types = allocate(arena, 12288);
            prepare(statements, direct);
            set(results, 0, 1);
            set(returns, 64, -1);
            set(returns, 128, -1);

            long mutation = input[0];
            if (mutation == 1) { set(direct, 0, 1); }
            if (mutation == 2) { set(direct, 4096, 1); }
            if (mutation == 3) { set(statements, 8194, 2); }
            if (mutation == 4) { set(statements, 12290, 19); }
            if (mutation == 5) { set(direct, 12288, CAPACITY - 15); }
            if (mutation == 6) { set(direct, 16385, 103); }
            if (mutation == 7) { set(direct, 8192, 9223372036854775807); }
            if (mutation == 8) { set(direct, 0, 3); }

            setByte(output, 0, 211);
            setByte(output, CAPACITY - 1, 211);
            set(functions, 0, -1);
            set(types, 0, -1);
            CallableSourceCompositionPlan plan = composeCallableSourceProducts(
              -1, 1, 4, statements, 3, direct, input,
              0, calls, callWindows, input, 0, loops, loopWindows, input,
              0, signatures, 0, directTypes, 0, callTypes, 0, loopTypes,
              results, returns, functions, types, output
            );
            assert(types[0] == -1);
            if (plan.valid) {
              assert(functions[0] == 0);
              assert(plan.instructionCount == 7);
              assert(plan.length == 144);
              valid = 1;
            } else {
              assert(functions[0] == -1);
              assert(plan.instructionCount == 0);
              assert(plan.length == 0);
            }

            drop(types);
            drop(functions);
            drop(returns);
            drop(results);
            drop(loopTypes);
            drop(callTypes);
            drop(directTypes);
            drop(signatures);
            drop(loopWindows);
            drop(loops);
            drop(callWindows);
            drop(calls);
            drop(direct);
            drop(statements);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.root_composition");
  }
}
