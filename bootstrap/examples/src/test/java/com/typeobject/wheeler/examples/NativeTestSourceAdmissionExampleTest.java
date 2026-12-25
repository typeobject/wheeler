package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeTestSourceFixtures.MANIFEST;
import static com.typeobject.wheeler.examples.NativeTestSourceFixtures.TAGGED_TESTS;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** A misspelled declaration once made the runner report a successful empty suite. */
final class NativeTestSourceAdmissionExampleTest {
  @ParameterizedTest(name = "{0}")
  @ValueSource(strings = {"test", "void"})
  void rejectsMalformedTaggedFrontsBeforeAutomaticPublicationAndRewinds(String word)
      throws Exception {
    // Offset the next-to-last letter by one and the last by minus 31.
    // Java's string hash stays the same, which used to fool the scanner.
    char[] spelling = word.toCharArray();
    spelling[spelling.length - 2]++;
    spelling[spelling.length - 1] -= 31;
    String alias = new String(spelling);
    assertEquals(word.hashCode(), alias.hashCode());

    String front = word.equals("test") ? alias + " void " : "test " + alias + " ";
    assertAutomaticRejection(TAGGED_TESTS.replace("test void ", front));
  }

  @ParameterizedTest
  @ValueSource(strings = {
      "void helper(void value) {}",
      "record Box(void value) {}",
      "variant Box { case Value(void value); }",
      "void helper(void[] values) {}"
  })
  void rejectsVoidValuePositionsBeforeEmptyDiscovery(String member) throws Exception {
    assertAutomaticRejection("module pkg.test; classical class VoidValues { " + member
        + " entry void main() {} }");
  }

  @Test
  void rejectsAnUnboundNonTestReturnTypeBeforeEmptyDiscovery() throws Exception {
    assertAutomaticRejection("""
        module pkg.test;
        classical class Unbound {
          vojE helper() {}
          entry void main() {}
        }
        """);
  }

  @Test
  void preservesADeclaredNominalNameWhichIsNotAVocabularyWord() throws Exception {
    String source = """
        module pkg.test;
        classical class Bound {
          variant vojE { case Value(); }
          vojE helper() { return new vojE.Value(); }
          entry void main() {}
        }
        """;

    new WheelerCompiler().compileModuleFiles(Map.of("src/Test.w", source), "pkg.test");
    var sources = List.of(new NativeTestSourcePlan.Source("src/Test.w", source));
    byte[] input = NativeTestRunnerInput.discoveredDescriptors(MANIFEST, sources, List.of());
    var runner = NativeTestRunnerProgram.program();
    byte[] report = NativeTestRunnerInput.execute(runner, input);
    byte[] empty = NativeTestRunnerInput.execute(
        runner, NativeTestRunnerInput.descriptors(MANIFEST, sources, List.of()));

    assertArrayEquals(empty, report);
    assertEquals(39, report.length);
    assertArrayEquals(new byte[] {0, 0, 0, 0, 0, 0, 1}, Arrays.copyOfRange(report, 32, 39));
  }

  private static void assertAutomaticRejection(String source) throws Exception {
    assertThrows(CompilerException.class, () -> new WheelerCompiler().compilePackageTests(
        Map.of("src/Test.w", source), Map.of(), "pkg.test"));

    byte[] input = NativeTestRunnerInput.discoveredDescriptors(
        MANIFEST, List.of(new NativeTestSourcePlan.Source("src/Test.w", source)), List.of());
    var machine = VirtualMachine.withBinaryInput(NativeTestRunnerProgram.program(), input, 39);
    var initial = machine.snapshot();

    assertThrows(VmTrap.class, machine::run);
    assertArrayEquals(new byte[39], machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }
}
