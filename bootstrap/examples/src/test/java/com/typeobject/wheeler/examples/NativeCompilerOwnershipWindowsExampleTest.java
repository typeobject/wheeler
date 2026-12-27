package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Joins both instruction views to their selected bytes before publishing any ownership event. */
final class NativeCompilerOwnershipWindowsExampleTest {
  private static final String SINGLE = "deriveInstructionOwnershipProducts(input, 3, rows, events)";
  private static final String COMPOSED =
      "deriveComposedInstructionOwnershipProducts(input, input, 3, rows, selectors, events)";

  @Test
  void releasesOnlyTheCurrentFunctionsLoansInReverseOrder() throws Exception {
    for (var call : new String[] {SINGLE, COMPOSED}) {
      var machine = VirtualMachine.withBinaryInput(program(call), input(0));
      var before = machine.snapshot();

      machine.run();
      assertEquals(6, machine.global("count"));
      assertEquals(1, machine.global("valid"));
      var after = machine.snapshot();

      while (machine.historySize() > 0) machine.rewindOne();
      assertEquals(before, machine.snapshot());
      machine.run();
      assertEquals(after, machine.snapshot());
    }
  }

  @Test
  void fillsBothEventHalvesAndReleasesTheFirstLoanLast() throws Exception {
    var input = ByteBuffer.allocate(4096 * 24).order(ByteOrder.LITTLE_ENDIAN);
    for (int row = 0; row < 4096; row++) {
      input.putShort((short) 0x0556).putShort((short) 2).putInt(24);
      input.putLong(row % 256).putLong(255 - row % 256);
    }

    var machine = VirtualMachine.withBinaryInput(compile("""
        region arena = new region(524288, 2);
        words rows = allocate(arena, 24576);
        words events = allocate(arena, 40960);
        long row = 0;
        while (row < 4096) limit 4096 {
          set(rows, row, 63);
          set(rows, 8192 + row, row * 24);
          set(rows, 12288 + row, 0x0556);
          set(rows, 16384 + row, 2);
          set(rows, 20480 + row, 24);
          row += 1;
        }

        count = deriveInstructionOwnershipProducts(input, 4096, rows, events);
        assert(events[4095] == 2);
        assert(events[4096] == 3);
        assert(events[8191] == 3);
        assert(events[16383] == 4096);
        assert(events[24575] == 63);
        assert(events[32767] == 0);
        assert(events[40959] == 255);
        drop(events);
        drop(rows);
        drop(arena);
        """), input.array());

    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertEquals(8192, machine.global("count"));
  }

  @Test
  void checksTheLastOperandBeforeWritingEarlierEvents() throws Exception {
    for (var call : new String[] {SINGLE, COMPOSED}) {
      var program = program(call);
      for (int change = 1; change <= 10; change++) {
        var machine = VirtualMachine.withBinaryInput(program, input(change));
        var before = machine.snapshot();
        var label = call + " case " + change;

        var failure = assertThrows(VmTrap.class, machine::run, label);
        assertEquals(VmTrap.Code.ASSERTION, failure.code(), label);
        var events = machine.snapshot().buffers().stream()
            .filter(buffer -> buffer.length() == 40960)
            .findFirst().orElseThrow().elements();
        assertEquals(91L, events.getFirst(), label);
        assertEquals(92L, events.get(32769), label);
        assertEquals(0, machine.global("count"), label);

        while (machine.historySize() > 0) machine.rewindOne();
        assertEquals(before, machine.snapshot());
      }
    }
  }

  @Test
  void rejectsBadEventSlotsAndKindsBeforeBindingAnyCoordinate() throws Exception {
    var program = program(COMPOSED);
    for (int change = 11; change <= 15; change++) {
      var machine = VirtualMachine.withBinaryInput(program, input(change));
      machine.run();

      assertEquals(6, machine.global("count"));
      assertEquals(0, machine.global("valid"), "change " + change);
      assertEquals(93, machine.global("first"));
    }
  }

  // The first byte chooses a forgery. Three canonical buffer borrows start
  // at byte one, so a decoder must also honor nonzero instruction offsets.
  private static byte[] input(int change) {
    var input = ByteBuffer.allocate(73).order(ByteOrder.LITTLE_ENDIAN);
    input.put((byte) change);
    for (int row = 0; row < 3; row++) {
      input.putShort((short) 0x0556).putShort((short) 2).putInt(24);
      input.putLong(253 + row).putLong(row);
    }

    if (change == 1) input.putLong(65, 256);
    if (change == 2) input.putLong(57, Long.MIN_VALUE);
    if (change == 3) input.putShort(49, (short) 0x0540);
    if (change == 4) input.putInt(53, 16);
    return input.array();
  }

  private static Program compile(String body) throws Exception {
    var sources = new LinkedHashMap<String, String>();
    CoreSources.addBinaryClosure(sources);
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.instruction_ownership_products"));
    sources.put("OwnershipWindows.w", """
        module example.ownership_windows;

        import wheeler.compiler.closure.instruction_ownership_products;

        classical class OwnershipWindows {
          state long count = 0;
          state long valid = 0;
          state long first = 0;

          entry void main(borrow byteview input) {
            %s
          }
        }
        """.formatted(body));
    return new WheelerCompiler().compileModuleFiles(sources, "example.ownership_windows");
  }

  private static Program program(String call) throws Exception {
    return compile("""
            region arena = new region(884736, 6);
            words rows = allocate(arena, 24576);
            words selectors = allocate(arena, 4096);
            words events = allocate(arena, 40960);
            words statements = allocate(arena, 4096);
            words planned = allocate(arena, 4096);
            words coordinates = allocate(arena, 32768);
            long row = 0;
            while (row < 3) limit 3 {
              set(rows, row, 62);
              set(rows, 8192 + row, 1 + 24 * row);
              set(rows, 12288 + row, 0x0556);
              set(rows, 16384 + row, 2);
              set(rows, 20480 + row, 24);
              row += 1;
            }

            set(rows, 2, 63);
            set(selectors, 2, 1);
            set(events, 0, 91);
            set(events, 32769, 92);
            set(events, 6, 94);
            long change = input[0];
            if (change == 5) { set(rows, 8194, 9223372036854775807); }
            if (change == 6) { set(rows, 8194, 50); }
            if (change == 7) { set(rows, 2, 64); }
            if (change == 8) { set(rows, 4098, 2); }
            if (change == 9) { set(rows, 16386, 1); }
            if (change == 10) { set(rows, 20482, 32); }

            count = %s;
            assert(events[2] == 3);
            assert(events[8194] == 2);
            assert(events[16386] == 62);
            assert(events[24578] == 254);
            assert(events[32770] == 1);
            assert(events[24579] == 253);
            assert(events[32771] == 0);
            assert(events[4] == 2);
            assert(events[5] == 3);
            assert(events[8197] == 3);
            assert(events[16389] == 63);
            assert(events[24581] == 255);
            assert(events[32773] == 2);
            assert(events[6] == 94);

            set(coordinates, 0, 93);
            set(coordinates, 6, 95);
            if (change == 11) { set(events, 24581, -1); }
            if (change == 12) { set(events, 32773, -2); }
            if (change == 13) { set(events, 4, 6); }
            if (change == 14) { set(events, 4, 5); }
            if (change == 15) { set(events, 16389, 64); }
            OwnershipCoordinatePlan plan = bindInstructionOwnershipCoordinates(
              count, 3, events, statements, planned, coordinates
            );
            if (plan.valid) {
              valid = 1;
            }
            first = coordinates[0];
            assert(coordinates[6] == 95);
            drop(coordinates);
            drop(planned);
            drop(statements);
            drop(events);
            drop(selectors);
            drop(rows);
            drop(arena);
            """.formatted(call));
  }
}
