package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Repeating a modifier sets the same flag once. Conflicting effects invalidate the method. */
final class NativeCompilerMemberModifiersExampleTest {
  private record Prefix(String source, long next, long effects, boolean exported, boolean valid) {}

  @Test
  void consumesVisibilityAndEffectsWithoutAdmittingTheFollowingTypeAndRewinds() throws Exception {
    Program program = program();

    for (Prefix prefix : List.of(
        new Prefix("long name", 0, 0, false, true),
        new Prefix("private protected public static long name", 4, 0, true, true),
        new Prefix("entry entry void name", 2, 1, false, true),
        new Prefix("public static coherent rev rev void name", 5, 6, true, true),
        new Prefix("test test void name", 2, 8, false, true),
        new Prefix("protected unitary void name", 2, 16, false, true),
        new Prefix("dynamic dynamic void name", 2, 32, false, true),
        new Prefix("coherent void name", 1, 4, false, false),
        new Prefix("rev test void name", 2, 10, false, false),
        new Prefix("entry dynamic void name", 2, 33, false, false),
        new Prefix("publjD static long name", 0, 0, false, true))) {
      var machine = new VirtualMachine(program, prefix.source().getBytes(StandardCharsets.UTF_8));
      var initial = machine.snapshot();

      machine.run();
      assertEquals(prefix.next(), machine.global("next"), prefix.source());
      assertEquals(prefix.effects(), machine.global("effects"), prefix.source());
      assertEquals(prefix.exported() ? 1 : 0, machine.global("exported"), prefix.source());
      assertEquals(prefix.valid() ? 1 : 0, machine.global("valid"), prefix.source());
      assertEquals(prefix.valid() ? 1 : 0, machine.global("headerValid"), prefix.source());
      assertEquals(prefix.valid() && prefix.exported() ? 1 : 0,
          machine.global("headerExported"), prefix.source());

      while (machine.historySize() > 0) {
        machine.rewindOne();
      }

      assertEquals(initial, machine.snapshot());
    }
  }

  @Test
  void agreesWithStageZeroOnDuplicateAndConflictingMethodKinds() {
    var compiler = new WheelerCompiler();
    for (String member : List.of(
        "private protected public static long value() { return 1; }",
        "entry entry void main() {}",
        "rev rev void step() {}",
        "coherent rev rev void step() {}")) {
      Map<String, String> source = Map.of("Member.w",
          "module example.member; classical class Member { " + member + " }");
      if (member.contains("entry")) {
        compiler.compileModuleFiles(source, "example.member");
      } else {
        compiler.compileLibraryModuleFiles(source, "example.member");
      }
    }

    for (String modifiers : List.of("coherent", "rev test", "entry dynamic")) {
      assertThrows(CompilerException.class, () -> compiler.compileLibraryModuleFiles(
          Map.of("Member.w", "module example.member; classical class Member { "
              + modifiers + " void main() {} }"), "example.member"));
    }
  }

  private static Program program() throws Exception {
    Map<String, String> sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_signature_products"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.module_linker"));
    sources.put("ModifierProbe.w", """
        module example.modifier_probe;
        import wheeler.compiler.closure.callable_signature_products;
        import wheeler.compiler.module_linker;
        import wheeler.compiler.source_member_modifiers;
        classical class ModifierProbe {
          state long next = 0;
          state long effects = 0;
          state long exported = 0;
          state long valid = 0;
          state long headerValid = 0;
          state long headerExported = 0;
          entry void main(borrow utf8 source) {
            region arena = new region(/* bytes= */ 2560, /* allocations= */ 5);
            words kinds = allocate(arena, 64);
            words starts = allocate(arena, 64);
            words lengths = allocate(arena, 64);
            words oldStarts = allocate(arena, 64);
            words oldLengths = allocate(arena, 64);

            long count = scanSemanticTokens(source, kinds, starts, lengths);
            long row = 0;
            while (row < 64) limit 64 {
              set(oldStarts, row, starts[row]);
              set(oldLengths, row, lengths[row]);
              row += 1;
            }

            MemberModifiers modifiers = sourceCallableModifiers(source, starts, lengths, 0, count);
            next = modifiers.nextToken;
            effects = modifiers.effects;
            if (modifiers.exported) { exported = 1; }
            if (modifiers.valid) { valid = 1; }

            CallableHeader header = callableHeader(source, starts, lengths, 0, count - 1);
            if (header.valid) { headerValid = 1; }
            if (header.exported) { headerExported = 1; }

            row = 0;
            while (row < 64) limit 64 {
              assert(starts[row] == oldStarts[row]);
              assert(lengths[row] == oldLengths[row]);
              row += 1;
            }

            drop(oldLengths);
            drop(oldStarts);
            drop(lengths);
            drop(starts);
            drop(kinds);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.modifier_probe");
  }
}
