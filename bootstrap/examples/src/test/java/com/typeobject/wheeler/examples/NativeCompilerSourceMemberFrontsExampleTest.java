package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** The parser must find each member's end before it can look up names in its body. */
final class NativeCompilerSourceMemberFrontsExampleTest {
  private record Member(String source, long kind) {}

  @Test
  void dispatchesMixedMembersWithoutConfusingNamesWithDeclarationWords() throws Exception {
    Program program = program();

    for (Member member : List.of(
        new Member("private protected public const long VALUE = (1 + 2);", 1),
        new Member("const boolean VALUE = true;", 1),
        new Member("state long total = VALUE + 1;", 2),
        new Member("qreg q = new qreg(2);", 3),
        new Member("theorem nil proves inverse(step);", 4),
        new Member("theorem bound proves steps(step, VALUE + 1);", 4),
        new Member("theorem Adj proves adjoint(gate);", 4),
        new Member("theorem Equiv proves equivalent(left, right);", 4),
        new Member("public record Pair(long left, boolean right) {}", 5),
        new Member("record Wrapper(Pair child) {}", 5),
        new Member("record ScalarArray(long[65535] values) {}", 5),
        new Member("variant box { case Empty(); case Value(long done); }", 6),
        new Member("enum test { case None; case Some; }", 7),
        new Member("void test() { long test = 1; }", 0))) {
      NativeSourceFrontFixture.check(program, "// café 𝄞\n" + member.source(), machine -> {
        assertEquals(1, machine.global("accepted"), member.source());
        assertEquals(member.kind(), machine.global("kind"), member.source());
      });
    }
  }

  @Test
  void rejectsMalformedScalarNominalAndProofFrontsWithoutPublishingCoordinates() throws Exception {
    Program program = program();

    for (String member : List.of(
        "const long VALUE = ;", "const long 1 = 1;", "const boolean VALUE 1;",
        "const long VALUE = { };", "state boolean value = true;", "state long none = 1;",
        "qreg q = new qreg();", "qreg q = new qreg(1)", "qreg q = qreg(1);",
        "theorem P proves bogus(step);", "theorem P bogus inverse(step);",
        "theorem P proves inverse(step, other);", "theorem P proves equivalent(step);",
        "theorem P proves steps(step,);", "theorem P proves steps(step, 10)",
        "record lower(long value) {}", "record Empty() {}", "record Done(long value) {}",
        "record Slot(long value) {}", "record Pair(long x, boolean x) {}",
        "record Pair(long x,) {}", "record Pair(long[] value) {}",
        "record Pair(Pair[2] value) {}", "record Pair(Slot<long[2]> value) {}",
        "record Pair(long value) { long field; }", "variant Empty {}", "enum Empty {}",
        "variant V { case Empty; }", "variant V { case Value(long x, long x); }",
        "variant V { case Empty(); case Empty(); }", "enum E { case Empty(); }",
        "enum E { case Empty; case Empty; }", "tetU void alpha() {}", "test vojE alpha() {}")) {
      NativeSourceFrontFixture.check(program, member, machine ->
          assertEquals(0, machine.global("accepted"), member));
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compileLibraryModuleFiles(
          Map.of("Member.w", "module example.member; classical class Member { " + member + " }"),
          "example.member"), member);
    }
  }

  private static Program program() throws Exception {
    return NativeSourceFrontFixture.program(List.of(
        "wheeler.compiler.keyword_tokens", "wheeler.compiler.source_member_fronts"), 64, """
        state long accepted = 0;
        state long kind = 0;
        """, """
        SourceMemberFront front = sourceMemberFront(source, kinds, starts, lengths, count, 0);
        if (front.valid) {
          assert(front.nameToken < front.nextToken);
          assert(front.nextToken == count);
          accepted = 1;
          if (front.kind == TOKEN_CONST) { kind = 1; }
          if (front.kind == TOKEN_STATE) { kind = 2; }
          if (front.kind == TOKEN_QREG) { kind = 3; }
          if (front.kind == TOKEN_THEOREM) { kind = 4; }
          if (front.kind == TOKEN_RECORD) { kind = 5; }
          if (front.kind == TOKEN_VARIANT) { kind = 6; }
          if (front.kind == TOKEN_ENUM) { kind = 7; }
        } else {
          assert(front.kind == -1);
          assert(front.nameToken == 0);
          assert(front.parameterClose == 0);
          assert(front.bodyOpen == 0);
          assert(front.nextToken == 0);
          assert(front.effects == 0);
        }

        long minimum = -9223372036854775807 - 1;
        long maximum = 9223372036854775807;
        SourceMemberFront negative = sourceMemberFront(source, kinds, starts, lengths, count, minimum);
        assert(negative.valid == false);
        SourceMemberFront excess = sourceMemberFront(source, kinds, starts, lengths, count, maximum);
        assert(excess.valid == false);
        SourceMemberFront badCount = sourceMemberFront(source, kinds, starts, lengths, minimum, 0);
        assert(badCount.valid == false);
        SourceMemberFront shortColumns = sourceMemberFront(source, kinds, starts, lengths, 65, 0);
        assert(shortColumns.valid == false);
        """);
  }
}
