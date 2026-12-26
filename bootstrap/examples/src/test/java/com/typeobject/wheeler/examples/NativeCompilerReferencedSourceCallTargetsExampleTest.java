package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Calls share imported descriptors after the complete local signature prefix. */
final class NativeCompilerReferencedSourceCallTargetsExampleTest {
  @Test
  void compactsInTargetOrderAndSharesTheLastImportBetweenTwoCalls() throws Exception {
    var machine = run(program(), 0);
    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("targets"));
    assertEquals(2, machine.global("imports"));
    assertEquals(1, machine.global("parameters"));
    assertEquals(2, machine.global("firstCall"));
    assertEquals(1, machine.global("secondCall"));
    assertEquals(2, machine.global("thirdCall"));
    assertEquals(1, machine.global("localResult"));
    assertEquals(2, machine.global("lastType"));
    assertEquals(77, machine.global("lastByte"));
  }

  @Test
  void rejectsLateBadCallsAndSignaturesWithoutWritingTheLocalPrefix() throws Exception {
    Program program = program();
    for (int fault = 1; fault <= 7; fault++) {
      var machine = run(program, fault);
      assertEquals(0, machine.global("valid"), "fault " + fault);
      assertEquals(0, machine.global("targets"));
      assertEquals(91, machine.global("firstCall"));
      assertEquals(92, machine.global("localResult"));
      assertEquals(93, machine.global("lastType"));
      assertEquals(94, machine.global("lastByte"));
    }
  }

  private static VirtualMachine run(Program program, int fault) {
    var machine = new VirtualMachine(program, new byte[] {(byte) fault});
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    return machine;
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.referenced_source_call_targets"));
    sources.put("References.w", """
        module example.references;
        import wheeler.compiler.closure.referenced_source_call_targets;

        classical class References {
          state long valid = 0;
          state long targets = 0;
          state long imports = 0;
          state long parameters = 0;
          state long firstCall = 0;
          state long secondCall = 0;
          state long thirdCall = 0;
          state long localResult = 0;
          state long lastType = 0;
          state long lastByte = 0;

          entry void main(borrow utf8 input) {
            region arena = new region(/* bytes= */ 802816, /* allocations= */ 14);
            words calls = allocate(arena, 1024);
            words first = allocate(arena, 4096);
            words counts = allocate(arena, 4096);
            words types = allocate(arena, 16384);
            words results = allocate(arena, 4096);
            words effects = allocate(arena, 4096);
            bytes identities = allocateBytes(arena, 131072);
            words mapped = allocate(arena, 1024);
            words starts = allocate(arena, 4096);
            words arities = allocate(arena, 4096);
            words copied = allocate(arena, 16384);
            words returns = allocate(arena, 4096);
            words directions = allocate(arena, 4096);
            bytes keys = allocateBytes(arena, 131072);

            // One uncalled local, an unused hole and two called imports.
            set(results, 0, 1);
            set(first, 1, -1);
            set(first, 4095, 16383);
            set(counts, 4095, 1);
            set(types, 16383, 2);
            setByte(identities, 131071, 77);
            set(calls, 256, 1);
            set(calls, 257, 1);
            set(calls, 258, 1);
            set(calls, 512, 1);
            set(calls, 514, 1);
            set(calls, 768, 4095);
            set(calls, 769, 4);
            set(calls, 770, 4095);

            long fault = utf8Scalar(input, 0);
            if (fault == 1) { set(calls, 770, 4096); }
            if (fault == 2) { set(calls, 514, 2); }
            if (fault == 3) { set(calls, 2, 32768); }
            if (fault == 4) { set(first, 4095, 16384); }
            if (fault == 5) { set(types, 16383, 0); }
            if (fault == 6) { set(results, 4095, 3); }
            if (fault == 7) { set(effects, 4095, 1); }

            set(mapped, 768, 91);
            set(returns, 0, 92);
            set(copied, 0, 93);
            setByte(keys, 95, 94);
            set(mapped, 771, 95);
            set(copied, 1, 96);
            setByte(keys, 96, 97);
            ReferencedSourceCallTargetPlan plan = materializeReferencedSourceCallTargets(
              /* localCount= */ 1, /* importedCount= */ 4095, /* callCount= */ 3,
              calls, first, counts, types, results, effects, identities,
              mapped, starts, arities, copied, returns, directions, keys
            );
            if (plan.valid) { valid = 1; }
            targets = plan.targetCount;
            imports = plan.importedCount;
            parameters = plan.parameterCount;
            firstCall = mapped[768];
            secondCall = mapped[769];
            thirdCall = mapped[770];
            localResult = returns[0];
            lastType = copied[0];
            lastByte = keys[95];

            assert(mapped[771] == 95);
            assert(copied[1] == 96);
            assert(keys[96] == 97);
            assert(calls[768] == 4095);
            assert(identities[131071] == 77);

            drop(keys);
            drop(directions);
            drop(returns);
            drop(copied);
            drop(arities);
            drop(starts);
            drop(mapped);
            drop(identities);
            drop(effects);
            drop(results);
            drop(types);
            drop(counts);
            drop(first);
            drop(calls);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.references");
  }
}
