package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeTestSourceFixtures.MANIFEST;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.junit.jupiter.api.Test;

/** Empty selections still require bound callable and nominal-field type names. */
final class NativeTestNominalBindingExampleTest {
  @Test
  void bindsLocalQualifiedAndDirectPublicNamesWithLocalPrecedence() throws Exception {
    Program runner = NativeTestRunnerProgram.program();

    assertAccepted(runner, Map.of("src/Test.w", root("", """
        leaf forward(leaf value) { return value; }
        enum leaf { case First; }
        variant recursive { case End(); case Next(recursive value); }
        record Box(leaf value) {}
        variant Choice { case Wrapped(Box box); case Empty(); }
        leaf echo(leaf value) { return value; }
        pkg . test :: leaf qualified(pkg.test::leaf value) { return value; }
        void slices(Box[] values) {}
        Done complete(Done value) { return value; }
        variant void { case Value(); }
        pkg.test::void namedVoid(pkg.test::void value) { return value; }
        """)));

    assertAccepted(runner, Map.of(
        "src/Test.w", root("import types.parts;", """
            record Box(types . parts :: Pair value) {}
            variant Choice { case Wrapped(Pair value); }
            types.parts::Pair echo(types . parts :: Pair value) { return value; }
            types.parts::vojE alias(types.parts::vojE value) { return value; }
            vojE unqualified(vojE value) { return value; }
            """),
        "src/Types.w", """
            module types.parts;
            classical class Types {
              public record Pair(long value) {}
              public enum vojE { case First; }
            }
            """));

    // Both imports export Pair. The local type wins for a bare reference,
    // and qualification still lets the caller name either imported type.
    assertAccepted(runner, Map.of(
        "src/Test.w", root("import types.a; import types.b;", """
            private variant Pair { case Local(); }
            Pair echo(Pair value) { return value; }
            pkg.test::Pair local(pkg.test::Pair value) { return value; }
            types.a::Pair external(types.a::Pair value) { return value; }
            """),
        "src/A.w", typeModule("types.a", "public record Pair(long value) {}"),
        "src/B.w", typeModule("types.b", "public variant Pair { case Remote(); }")));
  }

  @Test
  void rejectsUnboundAmbiguousPrivateAndTransitiveNamesInBothDescriptorModes() throws Exception {
    Program runner = NativeTestRunnerProgram.program();
    for (String member : List.of(
        "vojE helper() {}",
        "void helper(vojE value) {}",
        "vojE[] helper() {}",
        "record Bad(vojE value) {}",
        "variant Bad { case Missing(vojE value); }",
        "variant vojE { case Value(); } vojF helper() {}",
        "pkg.test::Missing helper() {}",
        "variant Duplicate { case Value(); } record Duplicate(long value) {}",
        "enum vojE { case First; } variant vojE { case Second(); }")) {
      assertRejected(runner, Map.of("src/Test.w", root("", member)));
    }

    for (String result : List.of("Pair", "types.a::Pair")) {
      assertRejected(runner, Map.of(
          "src/Test.w", root("import types.a;", result + " helper() {}"),
          "src/A.w", typeModule("types.a", "private record Pair(long value) {}")));
    }

    assertRejected(runner, Map.of(
        "src/Test.w", root("import types.a; import types.b;", "Pair helper() {}"),
        "src/A.w", typeModule("types.a", "public record Pair(long value) {}"),
        "src/B.w", typeModule("types.b", "public variant Pair { case Value(); }")));

    for (String result : List.of("Pair", "types.b::Pair")) {
      assertRejected(runner, Map.of(
          "src/Test.w", root("import types.a;", result + " helper() {}"),
          "src/A.w", "module types.a;\nimport types.b;\nclassical class Types {}",
          "src/B.w", typeModule("types.b", "public record Pair(long value) {}")));
    }
  }

  @Test
  void rejectsPrivateTypeExposureBeforeEitherDescriptorMode() throws Exception {
    Program runner = NativeTestRunnerProgram.program();
    for (String members : List.of(
        "private record Hidden(long value) {} public Hidden echo(Hidden value) { return value; }",
        "private record Hidden(long value) {} public record Visible(Hidden value) {}",
        "private variant leaf { case Value(); } public variant Visible { case Value(leaf value); }",
        "private record Hidden(long value) {} public void helper(Hidden[] values) {}",
        "private record Hidden(long value) {} public pkg.test::Hidden echo(pkg.test::Hidden value) { return value; }",
        "private record Hidden(long value) {} public record Visible(pkg.test::Hidden value) {}")) {
      assertRejected(runner, Map.of("src/Test.w", root("", members)));
    }
  }

  private static void assertAccepted(Program runner, Map<String, String> modules) {
    new WheelerCompiler().compileModuleFiles(modules, "pkg.test");
    byte[] previous = null;
    for (byte[] input : inputs(modules)) {
      var machine = VirtualMachine.withBinaryInput(runner, input, 39);
      var initial = machine.snapshot();

      machine.run();
      byte[] report = machine.hostOutput();
      assertArrayEquals(new byte[] {0, 0, 0, 0, 0, 0, 1}, Arrays.copyOfRange(report, 32, 39));
      if (previous != null) {
        assertArrayEquals(previous, report);
      }
      previous = report;

      while (machine.historySize() > 0) {
        machine.rewindOne();
      }
      assertEquals(initial, machine.snapshot());
    }
  }

  private static void assertRejected(Program runner, Map<String, String> modules) {
    assertThrows(CompilerException.class,
        () -> new WheelerCompiler().compileModuleFiles(modules, "pkg.test"), modules::toString);
    assertThrows(CompilerException.class,
        () -> new WheelerCompiler().compilePackageTests(modules, Map.of(), "pkg.test"), modules::toString);

    for (byte[] input : inputs(modules)) {
      var machine = VirtualMachine.withBinaryInput(runner, input, 39);
      var initial = machine.snapshot();

      assertThrows(VmTrap.class, machine::run, modules::toString);
      assertArrayEquals(new byte[39], machine.hostOutput());

      while (machine.historySize() > 0) {
        machine.rewindOne();
      }
      assertEquals(initial, machine.snapshot());
    }
  }

  private static List<byte[]> inputs(Map<String, String> modules) {
    var sources = new TreeMap<>(modules).entrySet().stream()
        .map(entry -> new NativeTestSourcePlan.Source(entry.getKey(), entry.getValue())).toList();
    String manifest = MANIFEST.replace("      - \"src/Test.w\"",
        String.join("\n", sources.stream().map(source -> "      - \"" + source.path() + "\"").toList()));
    return List.of(
        NativeTestRunnerInput.discoveredDescriptors(manifest, sources, List.of()),
        NativeTestRunnerInput.descriptors(manifest, sources, List.of()));
  }

  private static String root(String imports, String members) {
    return "// café 𝄞\nmodule pkg.test;\n" + imports.replace("; ", ";\n")
        + "\nclassical class Tests {\n" + members + "\nentry void main() {}\n}\n";
  }

  private static String typeModule(String name, String member) {
    return "module " + name + ";\nclassical class Types { " + member + " }\n";
  }
}
