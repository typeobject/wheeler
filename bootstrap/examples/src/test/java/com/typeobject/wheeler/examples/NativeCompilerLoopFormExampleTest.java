package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Exercises the scalar and UTF-8 loop forms against scanner coordinates. */
final class NativeCompilerLoopFormExampleTest {
  private static final String COPY = "while (i < length) limit N { "
      + "setByte(output, i, utf8Scalar(input, i)); i += 1; }";

  @Test
  void rejectsATrailingSignInTheLastScannerCell() throws Exception {
    var machine = new VirtualMachine(driver(), new byte[] {'-'});
    machine.run();
    assertEquals(-1, machine.global("width"));
  }

  @Test
  void checksTheCursorAtEveryUseAndKeepsTheUnitStep() throws Exception {
    Program program = driver();
    check(program, COPY, 29);
    check(program, "while (i < -1) limit N { i += 1; }", 16);
    check(program, "while (0 < i) limit 10 { i -= 1; }", 15);
    check(program, "while (i < length) limit N { i ^= 1; }", 15);

    for (String invalid : List.of(
        COPY.replace("output, i,", "output, j,"),
        COPY.replace("input, i", "input, j"),
        COPY.replace("i +=", "j +="),
        COPY.replace("i +=", "i -="),
        COPY.replace("1;", "10;"),
        COPY.replace("));", ");"),
        COPY.replace("utf8Scalar", "utf8Width"),
        "while (i < -) limit N { i += 1; }",
        "while (i < 1) limit 9223372036854775808 { i += 1; }")) {
      check(program, invalid, -1);
    }
  }

  private static void check(Program program, String source, int width) {
    var machine = new VirtualMachine(program, source.getBytes(StandardCharsets.UTF_8));
    var before = machine.snapshot();
    machine.run();
    assertEquals(width, machine.global("width"), source);

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(before, machine.snapshot(), source);
  }

  private static Program driver() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.module_linker"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.loop_forms"));
    sources.put("LoopForms.w", """
        module example.loop_form;
        import wheeler.compiler.loop_forms;
        import wheeler.compiler.module_linker;
        import wheeler.compiler.tokens;
        classical class LoopForm {
          state long width = 0;

          entry void main(borrow utf8 source) {
            region arena = new region(776, 4);
            words kinds = allocate(arena, 32);
            words starts = allocate(arena, 32);
            words lengths = allocate(arena, 32);
            long count = scanSemanticTokens(source, kinds, starts, lengths);
            if (count == 1) {
              words exact = allocate(arena, 1);
              set(exact, 0, kinds[0]);
              width = signedNumberWidth(source, exact, starts, 0);
              drop(exact);
            } else {
              width = whileStatementWidth(source, kinds, starts, lengths, 0);
            }

            drop(lengths);
            drop(starts);
            drop(kinds);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.loop_form");
  }
}
