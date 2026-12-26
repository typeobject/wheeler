package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for generated inverse relocation coordinates. */
final class NativeCompilerGeneratedInverseRelocationsExampleTest {
  @Test
  void ordersInverseCallsAndRetainsSharedTargetIdentities() throws Exception {
    VirtualMachine machine = new VirtualMachine(program("", 1, 2));

    CompilerMachineRunner.runWithoutRewindHistory(machine);

    assertEquals(1, machine.global("published"));
    assertEquals(0, machine.global("firstInstruction"));
    assertEquals(3, machine.global("secondInstruction"));
    assertEquals(9, machine.global("firstTarget"));
    assertEquals(9, machine.global("secondTarget"));
    assertEquals(1, machine.global("firstIdentity"));
    assertEquals(2, machine.global("secondIdentity"));
  }

  @Test
  void rejectsDuplicateTerminalAndExcessiveCoordinatesAtomically() throws Exception {
    for (String change : List.of("set(relocationRows, 1, 4);", "set(relocationRows, 1, 5);",
        "set(relocationRows, 513, 1);", "set(relocationOwners, 1, -1);",
        "set(callableRows, 64, 32769);", "set(callableRows, 64, -9223372036854775808);")) {
      VirtualMachine machine = new VirtualMachine(program(change, 1, 2));
      CompilerMachineRunner.runWithoutRewindHistory(machine);

      assertEquals(0, machine.global("published"), change);
      assertEquals(77, machine.global("firstInstruction"), change);
      assertEquals(88, machine.global("firstOwner"), change);
      assertEquals(99, machine.global("firstIdentity"), change);
      assertEquals(123, machine.global("lastIdentity"), change);
    }
  }

  @Test
  void sortsTheOwnerBeforeTheInverseInstructionAndRewinds() throws Exception {
    var machine = new VirtualMachine(program("""
        set(callableRows, 127, 6);
        set(relocationOwners, 0, 63);
        set(relocationRows, 512, 63);
        """, 64, 2));
    var initial = machine.snapshot();
    machine.run();

    assertEquals(1, machine.global("published"));
    assertEquals(0, machine.global("firstOwner"));
    assertEquals(3, machine.global("firstInstruction"));
    assertEquals(0, machine.global("secondInstruction"));
    assertEquals(2, machine.global("firstIdentity"));
    assertEquals(1, machine.global("secondIdentity"));
    assertEquals(123, machine.global("lastIdentity"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
  }

  @Test
  void reversesEveryRowAtTheLastOwnerAndInstructionLimit() throws Exception {
    var machine = new VirtualMachine(program("""
        set(callableRows, 127, 32768);
        long row = 0;
        while (row < 256) limit 256 {
          set(relocationRows, row, row);
          set(relocationRows, 256 + row, row + 8);
          set(relocationRows, 512 + row, 63);
          set(relocationOwners, row, 63);
          setByte(relocationIdentities, 32 * row, row);
          setByte(relocationIdentities, 32 * row + 31, 255 - row);
          row += 1;
        }
        """, 64, 256));
    CompilerMachineRunner.runWithoutRewindHistory(machine);

    assertEquals(1, machine.global("published"));
    assertEquals(63, machine.global("firstOwner"));
    assertEquals(32_511, machine.global("firstInstruction"));
    assertEquals(32_512, machine.global("secondInstruction"));
    assertEquals(263, machine.global("firstTarget"));
    assertEquals(255, machine.global("firstIdentity"));
    assertEquals(254, machine.global("secondIdentity"));
    assertEquals(255, machine.global("lastIdentity"));
  }

  private static Program program(String change, int owners, int count) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.generated_inverse_relocations"));
    sources.put("GeneratedInverseRelocationsExample.w", """
        module example.generated_inverse_relocations;

        import wheeler.compiler.closure.generated_inverse_relocations;

        classical class GeneratedInverseRelocationsExample {
          state long published = 0;
          state long firstInstruction = 0;
          state long secondInstruction = 0;
          state long firstTarget = 0;
          state long secondTarget = 0;
          state long firstOwner = 0;
          state long firstIdentity = 0;
          state long secondIdentity = 0;
          state long lastIdentity = 0;

          entry void main() {
            region inputs = new region(/* bytes= */ 18944, /* allocations= */ 4);
            words callableRows = allocate(inputs, /* length= */ 320);
            words relocationRows = allocate(inputs, /* length= */ 768);
            words relocationOwners = allocate(inputs, /* length= */ 256);
            bytes relocationIdentities = allocateBytes(inputs, /* length= */ 8192);
            set(callableRows, 64, 6);
            set(relocationRows, 0, 4);
            set(relocationRows, 1, 1);
            set(relocationRows, 256, 9);
            set(relocationRows, 257, 9);
            setByte(relocationIdentities, 0, 1);
            setByte(relocationIdentities, 32, 2);
            region outputs = new region(/* bytes= */ 16384, /* allocations= */ 3);
            words inverseRows = allocate(outputs, /* length= */ 768);
            words inverseOwners = allocate(outputs, /* length= */ 256);
            bytes inverseIdentities = allocateBytes(outputs, /* length= */ 8192);
            set(inverseRows, 0, 77);
            set(inverseOwners, 0, 88);
            setByte(inverseIdentities, 0, 99);
            setByte(inverseIdentities, 8191, 123);

            %s
            GeneratedInverseRelocationPlan plan = materializeGeneratedInverseRelocations(
              /* callableCount= */ %d,
              callableRows,
              /* relocationCount= */ %d,
              relocationRows,
              relocationOwners,
              relocationIdentities,
              inverseRows,
              inverseOwners,
              inverseIdentities
            );
            if (plan.valid) {
              published = 1;
            }
            firstInstruction = inverseRows[0];
            secondInstruction = inverseRows[1];
            firstTarget = inverseRows[256];
            secondTarget = inverseRows[257];
            firstOwner = inverseOwners[0];
            firstIdentity = inverseIdentities[0];
            secondIdentity = inverseIdentities[32];
            lastIdentity = inverseIdentities[8191];
            drop(inverseIdentities);
            drop(inverseOwners);
            drop(inverseRows);
            drop(outputs);
            drop(relocationIdentities);
            drop(relocationOwners);
            drop(relocationRows);
            drop(callableRows);
            drop(inputs);
          }
        }
        """.formatted(change, owners, count));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.generated_inverse_relocations");
  }
}
