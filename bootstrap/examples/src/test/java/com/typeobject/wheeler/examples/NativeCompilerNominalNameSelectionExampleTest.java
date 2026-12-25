package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** The compiler and the test runner look up the same names under different size limits. */
final class NativeCompilerNominalNameSelectionExampleTest {
  @Test
  void selectsExactNamesAndRejectsAmbiguityAndInvalidWindowsWithoutWritingRows() throws Exception {
    // Only the first two rows name types. Changing the third row to a variant
    // makes Foo ambiguous across kinds. The fourth row lies outside the search.
    var body = new StringBuilder("""
        region arena = new region(/* bytes= */ 192, /* allocations= */ 2);
        words rows = allocate(arena, 12);
        words saved = allocate(arena, 12);
        set(rows, 0, 1); set(rows, 1, 4); set(rows, 2, 2); set(rows, 3, 99);
        set(rows, 4, 0); set(rows, 5, 4); set(rows, 6, 8); set(rows, 7, -9223372036854775808);
        set(rows, 8, 3); set(rows, 9, 3); set(rows, 10, 3); set(rows, 11, 9223372036854775807);

        long index = 0;
        while (index < 12) limit 12 {
          set(saved, index, rows[index]);
          index += 1;
        }
        """);

    var queries = List.of(
        new Query(0, 3, 4, 0, 3, 256, 0, 1),
        new Query(4, 3, 4, 0, 3, 256, 1, 1),
        new Query(8, 3, 4, 0, 3, 32768, 0, 1),
        new Query(12, 3, 4, 0, 3, 256, -1, 0),
        new Query(0, 3, 4, 1, 1, 256, -1, 0),
        new Query(0, 3, 4, 4, 0, 256, -1, 0),
        new Query(-1, 3, 4, 0, 3, 256, -1, -1),
        new Query(Long.MAX_VALUE, 3, 4, 0, 3, 256, -1, -1),
        new Query(0, 0, 4, 0, 3, 256, -1, -1),
        new Query(0, Long.MIN_VALUE, 4, 0, 3, 256, -1, -1),
        new Query(0, Long.MAX_VALUE, 4, 0, 3, 256, -1, -1),
        new Query(14, 3, 4, 0, 3, 256, -1, -1),
        new Query(0, 3, 0, 0, 0, 256, -1, -1),
        new Query(0, 3, 5, 0, 3, 256, -1, -1),
        new Query(0, 3, Long.MAX_VALUE, 0, 0, 256, -1, -1),
        new Query(0, 3, 4, -1, 3, 256, -1, -1),
        new Query(0, 3, 4, Long.MAX_VALUE, 3, 256, -1, -1),
        new Query(0, 3, 4, 0, -1, 256, -1, -1),
        new Query(0, 3, 4, 0, Long.MAX_VALUE, 256, -1, -1),
        new Query(0, 3, 4, 4, 1, 256, -1, -1),
        new Query(0, 3, 4, 0, 3, 0, -1, -1),
        new Query(0, 3, 4, 0, 3, 2, -1, -1),
        new Query(0, 3, 4, 0, 3, 32769, -1, -1));

    for (int index = 0; index < queries.size(); index++) {
      body.append(queries.get(index).source(index));
    }

    body.append("""
        index = 0;
        while (index < 12) limit 12 {
          assert(rows[index] == saved[index]);
          index += 1;
        }

        set(rows, 2, 4);
        """);
    body.append(new Query(0, 3, 4, 0, 3, 256, -1, 2).source(queries.size()));
    body.append("set(rows, 4, -1);\n");
    body.append(new Query(0, 3, 4, 0, 3, 256, -1, -1).source(queries.size() + 1));
    body.append("""
        assert(rows[2] == 4); assert(rows[4] == -1);
        drop(saved); drop(rows); drop(arena);
        """);

    check(program(body.toString()), "Foo Bar Foo Baz".getBytes(StandardCharsets.UTF_8));
  }

  @Test
  void keepsTheCallableNameLimitSeparateFromThePhysicalSourceNameLimit() throws Exception {
    Program program = program("""
        region arena = new region(/* bytes= */ 24, /* allocations= */ 1);
        words rows = allocate(arena, 3);
        long length = bufferLength(input);
        set(rows, 0, 4); set(rows, 1, 0); set(rows, 2, length);
        SourceNominalSelection callable = sourceNominalNameSelection(input, 0, length, rows, 1, 0, 1, 256);
        long callableCount = -1;
        if (length < 257) { callableCount = 1; }
        assert(callable.count == callableCount);
        SourceNominalSelection source = sourceNominalNameSelection(input, 0, length, rows, 1, 0, 1, 32768);
        long sourceCount = -1;
        if (length < 32769) { sourceCount = 1; }
        assert(source.count == sourceCount);
        assert(rows[0] == 4); assert(rows[1] == 0); assert(rows[2] == length);
        drop(rows); drop(arena);
        """);
    for (int length : List.of(256, 257, 32768, 32769)) {
      byte[] input = new byte[length];
      Arrays.fill(input, (byte) 'x');
      check(program, input);
    }
  }

  @Test
  void includesTheLastCandidateAndRejectsTheFirstExcessCount() throws Exception {
    Program program = program("""
        region arena = new region(/* bytes= */ 98304, /* allocations= */ 1);
        words rows = allocate(arena, 12288);
        long row = 0;
        while (row < 4096) limit 4096 { set(rows, row, 2); row += 1; }
        set(rows, 4095, 4); set(rows, 12287, 3);
        SourceNominalSelection last = sourceNominalNameSelection(input, 0, 3, rows, 4096, 0, 4096, 256);
        assert(last.row == 4095); assert(last.count == 1);
        SourceNominalSelection excess = sourceNominalNameSelection(input, 0, 3, rows, 4096, 0, 4097, 256);
        assert(excess.row == -1); assert(excess.count == -1);
        row = 0;
        while (row < 4096) limit 4096 {
          long kind = 2;
          long length = 0;
          if (row == 4095) { kind = 4; length = 3; }
          assert(rows[row] == kind);
          assert(rows[4096 + row] == 0);
          assert(rows[8192 + row] == length);
          row += 1;
        }
        drop(rows); drop(arena);
        """);
    check(program, "Foo".getBytes(StandardCharsets.UTF_8));
  }

  private static Program program(String body) throws Exception {
    String source = """
        module example.nominal_names;
        import wheeler.compiler.closure.source_nominal_names;
        classical class NominalNames {
          entry void main(borrow byteview input) {
        %s
          }
        }
        """.formatted(body);
    return new WheelerCompiler().compilePackageModuleFiles(
        Map.of("Probe.w", source), CompilerSources.compilerDriverModules(), "example.nominal_names");
  }

  private static void check(Program program, byte[] input) {
    var machine = VirtualMachine.withBinaryInput(program, input);
    var initial = machine.snapshot();

    machine.run();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
  }

  private record Query(
      long start, long length, long stride, long first, long count, long limit,
      long expectedRow, long expectedCount) {
    String source(int index) {
      return """
          SourceNominalSelection result%d = sourceNominalNameSelection(input, %d, %d, rows, %d, %d, %d, %d);
          assert(result%d.row == %d); assert(result%d.count == %d);
          """.formatted(index, start, length, stride, first, count, limit,
          index, expectedRow, index, expectedCount);
    }
  }
}
