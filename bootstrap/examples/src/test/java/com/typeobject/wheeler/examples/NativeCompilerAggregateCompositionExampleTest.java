package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Exercises ordered splices across empty functions and both directions. */
final class NativeCompilerAggregateCompositionExampleTest {
  @Test
  void keepsEqualOrdinalsInOrderAndRestartsAtTheLastInverse() throws Exception {
    var machine = run(program(), 0);
    assertEquals(6, machine.global("count"));
    assertEquals(24, machine.global("forward"));
    assertEquals(16, machine.global("inverse"));
    assertEquals(8, machine.global("empty"));
  }

  @Test
  void rejectsMalformedRowsWithoutPublishingAnEarlierSplice() throws Exception {
    var program = program();
    for (int fault = 1; fault <= 8; fault++) {
      var machine = run(program, fault);
      assertEquals(0, machine.global("count"), "fault " + fault);
      assertEquals(71, machine.global("forward"));
      assertEquals(72, machine.global("inverse"));
      assertEquals(73, machine.global("empty"));
    }
  }

  private static VirtualMachine run(Program program, int fault) {
    var machine = VirtualMachine.withBinaryInput(program, new byte[] {(byte) fault});
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    return machine;
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<String, String>();
    CoreSources.addBinaryClosure(sources);
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.aggregate_instruction_composition"));
    sources.put("Composition.w", """
        module example.composition;

        import wheeler.compiler.closure.aggregate_instruction_composition;

        classical class Composition {
          state long count = 0;
          state long forward = 0;
          state long inverse = 0;
          state long empty = 0;

          entry void main(borrow byteview input) {
            region arena = new region(/* bytes= */ 442400, /* allocations= */ 7);
            words owners = allocate(arena, /* length= */ 640);
            words original = allocate(arena, /* length= */ 24576);
            words positions = allocate(arena, /* length= */ 768);
            bytes code = allocateBytes(arena, /* length= */ 32);
            words functions = allocate(arena, /* length= */ 640);
            words instructions = allocate(arena, /* length= */ 24576);
            words selectors = allocate(arena, /* length= */ 4096);

            long row = 0;
            while (row < 64) limit 64 {
              set(owners, row, row);
              row += 1;
            }

            // Two primitive returns surround 62 functions with no primitive code.
            set(original, 1, 63);
            set(original, 4097, 1);
            set(original, 8193, 8);
            set(original, 12288, 2);
            set(original, 12289, 2);
            set(original, 20480, 8);
            set(original, 20481, 8);
            set(positions, 2, 31);
            set(positions, 3, 63);
            set(positions, 259, 1);
            set(positions, 515, 1);
            row = 0;
            while (row < 4) limit 4 {
              setByte(code, row * 8, 1);
              setByte(code, row * 8 + 4, 8);
              row += 1;
            }

            long fault = input[0];
            if (fault == 1) { set(positions, 515, 2); }
            if (fault == 2) { set(positions, 3, 30); }
            if (fault == 3) { set(positions, 259, 2); }
            if (fault == 4) { setByte(code, 28, 16); }
            if (fault == 5) { set(original, 1, 9223372036854775807); }
            if (fault == 6) { set(original, 16385, 9223372036854775807); }
            if (fault == 7) { set(owners, 63, 62); }
            if (fault == 8) {
              set(original, 12289, 9999);
              set(original, 16385, -1);
              set(original, 20481, 0);
            }

            set(functions, 192, 71);
            set(functions, 383, 72);
            set(functions, 223, 73);
            set(instructions, 8192, 74);
            set(selectors, 0, 75);
            set(instructions, 8198, 76);
            set(selectors, 6, 77);
            AggregateCompositionPlan plan = composeAggregateInstructionProducts(
              64, owners, 2, original, 4, code, 32, positions, functions, instructions, selectors
            );
            forward = functions[192];
            inverse = functions[383];
            empty = functions[223];
            if (plan.valid) {
              count = plan.instructionCount;
              assert(instructions[8192] == 0);
              assert(instructions[8193] == 8);
              assert(instructions[8195] == 16);
              assert(instructions[8197] == 24);
              assert(selectors[0] == 1);
              assert(selectors[1] == 1);
              assert(selectors[2] == 0);
              assert(selectors[3] == 1);
              assert(selectors[4] == 0);
              assert(selectors[5] == 1);
            } else {
              assert(instructions[8192] == 74);
              assert(selectors[0] == 75);
            }

            assert(instructions[8198] == 76);
            assert(selectors[6] == 77);
            drop(selectors);
            drop(instructions);
            drop(functions);
            drop(code);
            drop(positions);
            drop(original);
            drop(owners);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.composition");
  }
}
