package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import com.typeobject.wheeler.runtime.SemanticCoverage;
import com.typeobject.wheeler.runtime.WheelerRuntime;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Selecting one test must leave the other class members and the selected body intact. */
final class NativeTestEntryProjectionExampleTest {
  private static final String PEER =
      "protected static test void peer() tags(slow) { /* café 𝄞 */ assert(false); }";
  private static final String ENTRY = "private static entry void main() { assert(false); }";

  @Test
  void projectsMixedMembersAndScalarRowsWithoutRediscoveringBodyWords() throws Exception {
    Program projector = program();

    for (Row row : List.of(
        new Row("", "", 1, 0, ""),
        new Row("long input", "cases(-9223372036854775808)", 2, Long.MIN_VALUE,
            "long input = -9223372036854775808;"),
        new Row("boolean input", "cases(true)", 3, 1, "boolean input = true;"),
        new Row("boolean input", "cases(false)", 3, 0, "boolean input = false;"))) {
      String header = "public private static test void selected(" + row.parameters() + ") "
          + row.metadata() + " tags(fast) {";
      String source = source(header);
      new WheelerCompiler().compileModuleFiles(Map.of("Test.w", source), "pkg.test");

      // Compile the expected text independently. A byte-for-byte comparison
      // alone would also pass if the fixture erased its own helper call.
      String expected = source.replace(PEER, spaces(PEER)).replace(ENTRY, spaces(ENTRY))
          .replace(header, "entry void main() {" + row.initializer());
      var selected = new WheelerCompiler().compileModuleFiles(Map.of("Test.w", expected), "pkg.test");

      var execution = new VirtualMachine(selected);
      execution.run();
      assertEquals(7, execution.global("observed"));
      assertProjected(projector, source, "selected", row.kind(), row.value(), expected);
    }
  }

  @Test
  void executesASelectedMixedMemberTestThroughTheNativeRunner() throws Exception {
    String header = "public static test void selected() tags(fast) {";
    String source = source(header);
    var compiler = new WheelerCompiler();
    var cases = compiler.compilePackageTests(Map.of("src/Test.w", source), Map.of(), "pkg.test");
    assertEquals(2, cases.size());

    String manifest = NativeTestSourceFixtures.MANIFEST;
    var sources = List.of(new NativeTestSourcePlan.Source("src/Test.w", source));
    byte[] input = NativeTestRunnerInput.discoveredDescriptors(manifest, sources, List.of("fast"));
    byte[] report = NativeTestRunnerInput.execute(NativeTestRunnerProgram.program(), input);

    // Compare the entire report. A pass count alone cannot detect a lost
    // helper, proof, unused nominal declaration or variant transition.
    String expected = source.replace(PEER, spaces(PEER)).replace(ENTRY, spaces(ENTRY))
        .replace(header, "entry void main() {");
    Program reference = compiler.compileModuleFiles(Map.of("src/Test.w", expected), "pkg.test");
    byte[] expectedBytes = new BytecodeWriter().write(reference);
    checkSelectedArtifact(source, expectedBytes);

    var coverage = new SemanticCoverage();
    var execution = new WheelerRuntime().executeObserved(reference, coverage);
    assertEquals(7L, execution.globals().get("observed"));
    assertEquals(1, coverage.successfulAssertions());

    String name = "test::selected";
    String sourceId = sha256(NativeTestSourcePlan.write(sources));
    String manifestId = new PackageManifestParser().parse(manifest).identity();
    String caseId = NativeTestReportOracle.caseIdentity(manifestId, sourceId, name);
    var selected = new NativeTestReportOracle.ReportCase("pkg", "1.0.0", name, caseId, sourceId,
        sha256(expectedBytes), 0, "", "", coverage.successfulAssertions(),
        execution.workflowSteps(), NativeTestReportOracle.executionIdentity(execution), coverage.identity());
    assertArrayEquals(NativeTestReportOracle.summary("%064x".formatted(1), List.of(selected)), report);
    assertEquals(1, report[32]);
    assertEquals(1, report[34]);
  }

  // The runner publishes an identity. Capture the same compilation before
  // report reduction so the verifier and replay see the native bytes.
  private static void checkSelectedArtifact(String source, byte[] expected) throws Exception {
    String driver = """
        module example.selected;
        import wheeler.runtime.testing.runners.test_source_compilation;
        classical class Selected {
          entry void main(borrow byteview input, borrow mut bytes output) {
            long length = bufferLength(input) - 8;
            long size = compileValidatedTest(input, 20, length - 20, 0, input, length, 8, 1, 0, output);
            setOutputLength(output, size);
          }
        }
        """;
    var compiler = new WheelerCompiler().compilePackageModuleFiles(
        Map.of("Selected.w", driver), NativeTestRunnerProgram.modules(), "example.selected");
    var writer = VirtualMachine.withBinaryInput(compiler, input(source, "selected", 1, 0), 32768);
    CompilerMachineRunner.runWithoutRewindHistory(writer);
    assertArrayEquals(expected, writer.hostOutput());

    var machine = new VirtualMachine(new BytecodeReader().read(writer.hostOutput()));
    var initial = machine.snapshot();
    machine.run();
    assertEquals(7, machine.global("observed"));
    var completed = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
    machine.run();
    assertEquals(completed, machine.snapshot());

    String invalid = source.replace("steps(entry, 8)", "steps(entry, 1)");
    var rejected = VirtualMachine.withBinaryInput(compiler, input(invalid, "selected", 1, 0), 32768);
    assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(rejected));
    assertArrayEquals(new byte[32768], rejected.hostOutput());
  }

  private static String sha256(byte[] value) throws Exception {
    return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value));
  }

  @Test
  void executesThePrimitiveMixedMemberSubsetWithoutRemovingItsHelpers() throws Exception {
    String source = """
        module pkg.test;
        classical class MixedScalars {
          state long observed = 0;
          const long BASE = 7;
          long helper() { return BASE; }
          test void peer() tags(slow) { assert(false); }
          public static test void selected() tags(fast) {
            observed = helper();
            assert(observed == BASE);
          }
          private entry void main() { assert(false); }
        }
        """;

    var cases = new WheelerCompiler().compilePackageTests(Map.of("src/Test.w", source), Map.of(), "pkg.test");
    assertEquals(2, cases.size());

    byte[] input = NativeTestRunnerInput.discoveredDescriptors(NativeTestSourceFixtures.MANIFEST,
        List.of(new NativeTestSourcePlan.Source("src/Test.w", source)), List.of("fast"));
    byte[] report = NativeTestRunnerInput.execute(NativeTestRunnerProgram.program(), input);

    assertEquals(1, report[32]);
    assertEquals(1, report[34]);
  }

  @Test
  void preservesEveryOutputByteOnSelectionKindValueCapacityAndFrontFailures() throws Exception {
    Program projector = program();
    String header = "test void selected(boolean input) cases(true) {";
    String source = source(header);
    int length = source.replace(PEER, spaces(PEER)).replace(ENTRY, spaces(ENTRY))
        .replace(header, "entry void main() {boolean input = true;").getBytes(StandardCharsets.UTF_8).length;

    assertRejected(projector, source, "absent", 3, 1, length);
    assertRejected(projector, source, "selected", 1, 0, length);
    assertRejected(projector, source, "selected", 2, 1, length);
    assertRejected(projector, source, "selected", 3, 2, length);
    assertRejected(projector, source, "selected", 3, 1, length - 1);
    assertRejected(projector, source, "selected", 3, 1, length + 1);

    assertRejected(projector, source.replace(header, "tetU void selected(boolean input) cases(true) {"),
        "selected", 3, 1, length);
    assertRejected(projector, source.replace(PEER, "test vojE peer() {}"), "selected", 3, 1, length);
    assertRejected(projector, source.replace(ENTRY, "vojE helper() {} " + ENTRY), "selected", 3, 1, length);
    assertRejected(projector, source.replace(PEER, ENTRY), "selected", 3, 1, length);
    assertRejected(projector, source + " trailing", "selected", 3, 1, length);
    assertRejected(projector, source.replace(PEER, "test void selected(boolean input) cases(true) {}"),
        "selected", 3, 1, length);
  }

  @Test
  void projectsTheLastAdmittedCaseAndRejectsTheFirstExcessCase() throws Exception {
    Program projector = program();
    String prefix = "module pkg.test;\nclassical class Cases {\n";
    var source = new StringBuilder(prefix);
    var expected = new StringBuilder(prefix);
    for (int index = 0; index < 255; index++) {
      String member = "test void case" + index + "() {}";
      source.append(member).append('\n');
      expected.append(index == 254 ? "entry void main() {}" : spaces(member)).append('\n');
    }
    source.append(ENTRY).append("\n}\n");
    expected.append(spaces(ENTRY)).append("\n}\n");

    byte[] expectedBytes = expected.toString().getBytes(StandardCharsets.UTF_8);
    var accepted = VirtualMachine.withBinaryInput(projector,
        input(source.toString(), "case254", 1, 0), expectedBytes.length);
    CompilerMachineRunner.runWithoutRewindHistory(accepted);
    assertArrayEquals(expectedBytes, accepted.hostOutput());

    String excess = source.toString().replace(ENTRY, "test void excess() {}\n" + ENTRY);
    var rejected = VirtualMachine.withBinaryInput(projector,
        input(excess, "case254", 1, 0), expectedBytes.length);
    assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(rejected));
    byte[] untouched = new byte[expectedBytes.length];
    untouched[0] = 17;
    untouched[untouched.length - 1] = 19;
    assertArrayEquals(untouched, rejected.hostOutput());
  }

  private static void assertProjected(
      Program program, String source, String selected, int kind, long value, String expected) {
    byte[] bytes = expected.getBytes(StandardCharsets.UTF_8);
    var machine = VirtualMachine.withBinaryInput(program, input(source, selected, kind, value), bytes.length);
    var initial = machine.snapshot();

    machine.run();
    assertArrayEquals(bytes, machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  private static void assertRejected(
      Program program, String source, String selected, int kind, long value, int outputLength) {
    var machine = VirtualMachine.withBinaryInput(program, input(source, selected, kind, value), outputLength);
    var initial = machine.snapshot();

    assertThrows(VmTrap.class, machine::run, source);
    byte[] expected = new byte[outputLength];
    expected[0] = 17;
    expected[outputLength - 1] = 19;
    assertArrayEquals(expected, machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  private static String source(String selectedHeader) {
    return """
        // café 𝄞
        module pkg.test;
        classical class Mixed {
          state long observed = 0;
          const long BASE = 7;
          record Pair(long value) {}
          variant test { case Value(); }
          enum flag { case Ready; }
          long entry() { return BASE; }
          theorem Bound proves steps(entry, 8);
          %s
          %s
            test void = new test.Value();
            observed = entry();
            assert(observed == BASE);
          }
          %s
        }
        """.formatted(PEER, selectedHeader, ENTRY);
  }

  private static String spaces(String source) {
    return " ".repeat(source.getBytes(StandardCharsets.UTF_8).length);
  }

  private static byte[] input(String source, String selected, int kind, long value) {
    byte[] plan = NativeTestSourcePlan.write(List.of(new NativeTestSourcePlan.Source("src/Test.w", source)));
    byte[] name = selected.getBytes(StandardCharsets.UTF_8);

    var bytes = new ByteArrayOutputStream();
    bytes.writeBytes(ByteBuffer.allocate(20).putInt(plan.length).putInt(kind)
        .order(ByteOrder.LITTLE_ENDIAN).putLong(value).order(ByteOrder.BIG_ENDIAN).putInt(name.length).array());
    bytes.writeBytes(plan);
    bytes.writeBytes(name);
    return bytes.toByteArray();
  }

  private static Program program() throws Exception {
    String source = """
        module example.entry_projection;
        import wheeler.core.encoding.binary;
        import wheeler.runtime.testing.runners.test_entry_projection;
        import wheeler.runtime.testing.runners.test_source_lowering;
        import wheeler.runtime.testing.runners.test_source_plan;
        classical class EntryProjectionProbe {
          private long unsigned32(borrow byteview input, long start) {
            return input[start] * 16777216 + input[start + 1] * 65536
              + input[start + 2] * 256 + input[start + 3];
          }

          entry void main(borrow byteview input, borrow mut bytes output) {
            long planLength = unsigned32(input, 0);
            long kind = unsigned32(input, 4);
            long value = readSigned(input, 8);
            long nameLength = unsigned32(input, 16);

            setByte(output, 0, 17);
            setByte(output, bufferLength(output) - 1, 19);

            region arena = new region(/* bytes= */ 4096, /* allocations= */ 1);
            words ranges = allocate(arena, ENTRY_PROJECTION_ROWS);
            EntryProjection projection = materializeTestEntryProjection(
              input, 20, planLength, 0, input, 20 + planLength, nameLength, ranges);

            long start = validatedSourceStart(input, 20, planLength, 0);
            long length = validatedSourceLength(input, 20, planLength, 0);
            copySelectedEntrySource(input, start, length, projection, ranges, kind, value, output);
            assert(selectedEntrySourceLength(length, projection, kind, value) == bufferLength(output));

            drop(ranges);
            drop(arena);
          }
        }
        """;

    return new WheelerCompiler().compilePackageModuleFiles(
        Map.of("Probe.w", source), NativeTestRunnerProgram.modules(), "example.entry_projection");
  }

  private record Row(String parameters, String metadata, int kind, long value, String initializer) {}
}
