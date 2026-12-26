package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Checks the shared slot map at the boundary between frame planning and loop emission. */
final class NativeCompilerPhysicalLoopBodyExampleTest {
  @Test
  void mapsOnlyLocalBytesAndUsesThePlannedGuardBase() throws Exception {
    var machine = run(program(), 0);
    assertEquals(1, machine.global("valid"));
    assertEquals(20, machine.global("bodyBase"));
    assertEquals(0x0308090a0b0cL, machine.global("copy"));
    assertEquals(0x1ffff_0809L, machine.global("offset"));
    assertEquals(16_128 + 8, machine.global("update"));
    assertEquals(Long.MIN_VALUE, machine.global("literal"));
    assertEquals(253, machine.global("guardBase"));
    assertEquals(9, machine.global("left"));
    assertEquals(12, machine.global("right"));
    assertEquals(91, machine.global("bodyTail"));
    assertEquals(92, machine.global("guardTail"));
  }

  @Test
  void rejectsMissingAndOutOfFrameSlotsBeforePublishingEitherTable() throws Exception {
    Program program = program();
    for (int change = 1; change <= 10; change++) {
      var machine = run(program, change);
      assertEquals(0, machine.global("valid"), "change " + change);
      assertEquals(77, machine.global("bodyBase"));
      assertEquals(0x030102030405L, machine.global("copy"));
      assertEquals(16_128 + 1, machine.global("update"));
      assertEquals(78, machine.global("guardBase"));
      assertEquals(2, machine.global("left"));
      assertEquals(91, machine.global("bodyTail"));
      assertEquals(92, machine.global("guardTail"));
    }
  }

  private static VirtualMachine run(Program program, int change) {
    var machine = VirtualMachine.withBinaryInput(program, new byte[] {(byte) change});
    var initial = machine.snapshot();
    machine.run();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
    machine.run();
    return machine;
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.physical_loop_body_products"));
    sources.put("Physical.w", """
        module example.physical;

        import wheeler.compiler.closure.physical_loop_body_products;
        import wheeler.compiler.loop_body_opcodes;
        import wheeler.compiler.resolved_statements;

        classical class Physical {
          state long valid = 0;
          state long bodyBase = 0;
          state long copy = 0;
          state long offset = 0;
          state long update = 0;
          state long literal = 0;
          state long guardBase = 0;
          state long left = 0;
          state long right = 0;
          state long bodyTail = 0;
          state long guardTail = 0;

          entry void main(borrow byteview input) {
            region scratch = new region(/* bytes= */ 655360, /* allocations= */ 6);
            words statements = allocate(scratch, 28672);
            words values = allocate(scratch, 7168);
            words positions = allocate(scratch, 1024);
            words starts = allocate(scratch, 4096);
            words bodies = allocate(scratch, 20480);
            words guards = allocate(scratch, 20480);

            // Logical slot one also belongs to another callable.
            set(values, 3072, 1);
            long row = 1;
            while (row < 6) limit 5 {
              set(values, row, 63);
              set(values, 3072 + row, row);
              set(positions, row, row + 7);
              row += 1;
            }

            row = 0;
            while (row < 4) limit 4 {
              set(statements, row, 63);
              set(starts, row, 20 + row * 8);
              row += 1;
            }

            set(bodies, 4096, 77);
            set(bodies, 8192, BODY_BYTEVIEW_TO_BYTES_COPY_SUM);
            set(bodies, 16384, 0x030102030405);
            set(bodies, 1, 1);
            set(bodies, 8193, BODY_WORDS_GET_OFFSET);
            set(bodies, 16385, 0x1ffff0102);
            set(bodies, 2, 2);
            set(bodies, 8194, STATEMENT_LOCAL_UPDATE_ADD_LITERAL_BASE + 1);
            set(bodies, 16386, -9223372036854775808);
            set(bodies, 16387, 91);

            // The final comparison fills slots 253 through 255.
            set(starts, 3, 253);
            set(guards, 0, 3);
            set(guards, 4096, 5);
            set(guards, 8192, 2);
            set(guards, 12288, 5);
            set(guards, 16384, 78);
            set(guards, 16385, 92);

            long change = input[0];
            if (change == 1) { set(guards, 12288, 6); }
            if (change == 2) { set(starts, 3, 254); }
            if (change == 3) { set(bodies, 2, 9223372036854775807); }
            if (change == 4) { set(values, 3077, 4); }
            if (change == 5) { set(positions, 4, 256); }
            if (change == 6) { set(positions, 4, 20); }
            if (change == 7) { set(bodies, 16385, 0x200000102); }
            if (change == 8) { set(guards, 0, -1); }
            if (change == 9) { set(values, 4, 0); }
            if (change == 10) {
              set(guards, 4096, 4);
              set(guards, 12288, 2);
            }

            PhysicalLoopBodyPlan plan = materializePhysicalLoopBodyProducts(
              4, statements, 6, values, positions, starts, 3, bodies, 1, guards
            );
            if (plan.valid) { valid = 1; }
            bodyBase = bodies[4096];
            copy = bodies[16384];
            offset = bodies[16385];
            update = bodies[8194];
            literal = bodies[16386];
            guardBase = guards[16384];
            left = guards[8192];
            right = guards[12288];
            bodyTail = bodies[16387];
            guardTail = guards[16385];
            drop(guards);
            drop(bodies);
            drop(starts);
            drop(positions);
            drop(values);
            drop(statements);
            drop(scratch);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.physical");
  }
}
