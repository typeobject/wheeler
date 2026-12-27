package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Check the token consumed after each operand independently of emission. */
final class NativeCompilerStatementWidthsExampleTest {
  @Test
  void rejectsAnUnknownDeclarationKindEvenWhenTheValueIsTrue() throws Exception {
    check(driver(), "boolean ready = true;", "unknown", -1);
  }

  @Test
  void requiresTheNegationTokenForANegatedReturn() throws Exception {
    Program program = driver();
    check(program, "return !ready;", "negated", 4);
    check(program, "return +ready;", "negated", -1);
  }

  @Test
  void sizesTheSelectedStatementUpToItsOwnSemicolon() throws Exception {
    Program program = driver();
    check(program, "boolean ok = value == -9223372036854775808;", 9);
    check(program, "boolean ok = value != other;", 8);
    check(program, "boolean ok = value < -1;", 8);
    check(program, "boolean ok = !flag;", 6);
    check(program, "long value = other / -2;", 8);
    check(program, "value ^= -1;", 6);
    check(program, "value = other;", 4);
    check(program, "assert(!false);", 6);
    check(program, "assert(value == other);", 8);
    check(program, "assert(-1 == -2);", 10);
    check(program, "long a = getValue();", 7);
    check(program, "long b = getValue(-1);", 9);
    check(program, "boolean c = compare(-1, -2);", 12);
    check(program, "boolean d = either(flag, true);", 10);
    check(program, "return value % -2;", 6);
    check(program, "return value & mask;", 5);
    check(program, "return value != -1;", 7);
    check(program, "if (valid(value)) { return next(value); }", 15);
    check(program, "if (valid(value)) { return -1; }", 13);
    check(program, "if (value < -1) { return value - -2; }", 15);
    check(program, "if (value == -1) { return true; }", 13);
  }

  @Test
  void rejectsMalformedSeparatorsOperandsAndGuardBodies() throws Exception {
    Program program = driver();
    for (String source : List.of(
        "boolean ok = a != -9223372036854775809;",
        "boolean ok = a ! 2;", "boolean ok = a < -;", "boolean ok = !1;",
        "long b = value / -;", "value + -1;", "assert(!flag);", "assert(x = -2);",
        "assert(-1 == -2];", "long a = getValue(,);", "long b = getValue(1 2);",
        "boolean c = compare(-1, -);", "return value % 9223372036854775808;",
        "if (valid(value]) { return next(value); }", "if (valid(value)) { return next(); }",
        "if (value < -1) { return other + 1; }", "if (value == -1) { return true; ]")) {
      check(program, source, -1);
    }
  }

  private static void check(Program program, String source, int expected) {
    check(program, source + " return false;", "width", expected);
  }

  private static void check(Program program, String source, String field, int expected) {
    var machine = new VirtualMachine(program, source.getBytes(StandardCharsets.UTF_8));
    var before = machine.snapshot();
    machine.run();
    assertEquals(expected, machine.global(field), source);

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(before, machine.snapshot(), source);
  }

  private static Program driver() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure("wheeler.compiler.statements"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.module_linker"));
    sources.put("StatementDriver.w", """
        module example.statement_driver;
        import wheeler.compiler.boolean_declaration_widths;
        import wheeler.compiler.module_linker;
        import wheeler.compiler.statement_kinds;
        import wheeler.compiler.statements;
        import wheeler.compiler.structure;
        classical class StatementDriver {
          state long width = 0;
          state long unknown = 0;
          state long negated = 0;

          entry void main(borrow utf8 source) {
            region arena = new region(98304, 3);
            words kinds = allocate(arena, 4096);
            words starts = allocate(arena, 4096);
            words lengths = allocate(arena, 4096);
            long count = scanSemanticTokens(source, kinds, starts, lengths);
            assert(0 < count);

            width = statementWidth(source, kinds, starts, lengths, 0);
            unknown = booleanDeclarationWidth(source, kinds, starts, lengths, 0, -1);
            negated = helperValueStatementWidth(
              source, kinds, starts, lengths, 0, STATEMENT_RETURN_BOOLEAN_NOT_NAMED
            );

            drop(lengths);
            drop(starts);
            drop(kinds);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.statement_driver");
  }
}
