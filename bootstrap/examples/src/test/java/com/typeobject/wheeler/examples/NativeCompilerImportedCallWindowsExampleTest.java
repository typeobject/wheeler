package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.stream.Collectors;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;

/** Checks the private source writer without sending its output through a second parser. */
final class NativeCompilerImportedCallWindowsExampleTest {
  private static final String SOURCE = "classical class Root { last(); first(); last(); }";

  @Test
  void rewritesRepeatedCallsOncePerTargetAndUsesTheLastParameterRow() throws Exception {
    var machine = writer("");
    var initial = machine.snapshot();
    machine.run();

    // Selection follows the call sites. The generated signatures follow
    // target order and the recursive call repeats the declaration order.
    String parameters = IntStream.range(0, 64)
        .mapToObj(i -> (i == 63 ? "borrow bytes" : "long") + " p" + i)
        .collect(Collectors.joining(", "));
    String arguments = IntStream.range(0, 64)
        .mapToObj(i -> "p" + i).collect(Collectors.joining(", "));
    String expected = SOURCE.substring(0, SOURCE.length() - 1)
        .replace("last", "__wheeler_import_4095").replace("first", "__wheeler_import_0")
        + " private rev void __wheeler_import_0() { __wheeler_import_0(); }"
        + " private long __wheeler_import_4095(" + parameters + ") { return __wheeler_import_4095("
        + arguments + "); } } ";
    assertEquals(2, machine.global("count"));
    assertArrayEquals(expected.getBytes(StandardCharsets.US_ASCII), machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  @Test
  void rejectsVoidParametersAndMismatchedLoansBeforePublishingAnyStub() throws Exception {
    for (String fault : List.of(
        "set(types, 16383, 0); set(modes, 16383, 0);",
        "set(types, 16383, 1);", "set(types, 16383, 4);",
        "set(types, 16383, 13); set(modes, 16383, 0);",
        "set(types, 16383, 8);", "set(modes, 16383, 3);")) {
      reject(fault);
    }
  }

  @Test
  void rejectsLateOverlapsAndOverflowBeforeComputingAbsoluteOffsets() throws Exception {
    for (String fault : List.of(
        "set(calls, 2, 9223372036854775807);", "set(calls, 258, 9223372036854775807);",
        "set(calls, 2, calls[1] + 1);", "set(calls, 770, 4096);",
        "set(arities, 4095, 65);", "set(starts, 4095, 16321);")) {
      reject(fault);
    }
  }

  private static void reject(String fault) throws Exception {
    var machine = writer(fault);
    while (machine.global("prepared") == 0) {
      machine.stepWithoutRewindHistory();
    }
    byte[] before = machine.hostOutput();
    var initial = machine.snapshot();

    VmTrap trap = assertThrows(VmTrap.class, machine::run, fault);
    assertEquals(VmTrap.Code.ASSERTION, trap.code(), fault);
    assertEquals(0, machine.global("count"), fault);
    assertArrayEquals(before, machine.hostOutput(), fault);

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot(), fault);
  }

  private static VirtualMachine writer(String fault) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.imported_callable_stubs"));
    sources.put("Window.w", """
        module example.window;
        import wheeler.compiler.closure.imported_callable_stubs;

        classical class Window {
          state long prepared = 0;
          state long count = 0;

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(401408, 7);
            words calls = allocate(arena, 1024);
            words effects = allocate(arena, 4096);
            words starts = allocate(arena, 4096);
            words arities = allocate(arena, 4096);
            words results = allocate(arena, 4096);
            words types = allocate(arena, 16384);
            words modes = allocate(arena, 16384);

            set(calls, 0, %d);
            set(calls, 1, %d);
            set(calls, 2, %d);
            set(calls, 256, 4);
            set(calls, 257, 5);
            set(calls, 258, 4);
            set(calls, 768, 4095);
            set(calls, 770, 4095);
            set(effects, 0, 2);
            set(starts, 4095, 16320);
            set(arities, 4095, 64);
            set(results, 4095, 1);
            long row = 16320;
            while (row < 16383) limit 63 {
              set(types, row, 1);
              row += 1;
            }
            set(types, row, 5);
            set(modes, row, 1);
            setByte(output, 0, 73);
            setByte(output, 32767, 79);
            %s
            prepared = 1;
            ImportedCallableStubPlan plan = writeImportedCallableStubs(
              input, 3, %d, 3, calls, effects, starts, arities, results, types, modes, output
            );
            count = plan.stubCount;
            setOutputLength(output, plan.length);
            drop(modes);
            drop(types);
            drop(results);
            drop(arities);
            drop(starts);
            drop(effects);
            drop(calls);
            drop(arena);
          }
        }
        """.formatted(SOURCE.indexOf("last"), SOURCE.indexOf("first"), SOURCE.lastIndexOf("last"),
            fault, SOURCE.length()));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.window");
    byte[] input = ("!!!" + SOURCE + "!!!").getBytes(StandardCharsets.US_ASCII);
    return VirtualMachine.withBinaryInput(program, input, 32768);
  }
}
