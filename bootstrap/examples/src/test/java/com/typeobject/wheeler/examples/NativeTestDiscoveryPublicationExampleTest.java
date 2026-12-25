package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeTestSourceFixtures.TAGGED_TESTS;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** A late error must leave the caller's tables as they were before the first test. */
final class NativeTestDiscoveryPublicationExampleTest {
  @Test
  void preservesEveryCallerCellOnFirstLaterAndUnselectedRejectionsAndRewinds() throws Exception {
    Program program = program();

    for (String source : rejectedSources()) {
      for (List<String> tags : List.of(List.<String>of(), List.of("absent"))) {
        check(program, source, tags, List.of(), true, false, false);
      }
    }

    check(program, TAGGED_TESTS, List.of("absent"), List.of(), true, true, true);
  }

  @Test
  void preservesCallerDescriptorsOnSourceAndNameErrorsAndRewinds() throws Exception {
    Program program = program();

    for (String source : rejectedSources()) {
      check(program, source, List.of(), List.of("test::alpha", "test::beta"), false, false, false);
      check(program, source, List.of("absent"), List.of(), false, false, false);
    }

    check(program, TAGGED_TESTS, List.of(), List.of("test::alpha", "test::absent"), false, false, true);
    check(program, TAGGED_TESTS, List.of(), List.of("test::alpha"), false, false, true);
    check(program, TAGGED_TESTS, List.of("absent"), List.of(), false, true, true);
  }

  private static List<String> rejectedSources() {
    return List.of(
        TAGGED_TESTS.replace("test void ", "tetU void "),
        TAGGED_TESTS.replace("test void ", "test vojE "),
        TAGGED_TESTS.replace("test void beta", "tetU void beta"),
        TAGGED_TESTS.replace("tags(slow)", "tagt(slow)"),
        TAGGED_TESTS.replace("tags(slow)", "tags(slow) limits(steps=0,history=1)"),
        TAGGED_TESTS.replace("entry void main()", "vojE helper() {} entry void main()"),
        TAGGED_TESTS.replace("entry void main()",
            "private record Hidden(long value) {} public Hidden echo(Hidden value) { return value; } entry void main()"));
  }

  private static void check(
      Program program, String source, List<String> tags, List<String> descriptors,
      boolean construct, boolean matched, boolean admitted) {
    var machine = VirtualMachine.withBinaryInput(program, input(source, tags, descriptors, construct), 32);
    var initial = machine.snapshot();

    machine.run();
    assertEquals(matched ? 1 : 0, machine.global("matched"), source + tags);
    assertEquals(admitted ? 1 : 0, machine.global("admitted"), source + tags);
    assertArrayEquals(new byte[32], machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  private static byte[] input(
      String source, List<String> tags, List<String> descriptors, boolean construct) {
    byte[] plan = NativeTestSourcePlan.write(List.of(new NativeTestSourcePlan.Source("src/Test.w", source)));
    var selections = new ByteArrayOutputStream();
    for (String tag : tags) {
      byte[] bytes = tag.getBytes(StandardCharsets.UTF_8);
      selections.write(bytes.length);
      selections.writeBytes(bytes);
    }

    var input = new ByteArrayOutputStream();
    input.writeBytes(ByteBuffer.allocate(20).putInt(plan.length).putInt(tags.size())
        .putInt(20 + plan.length + selections.size()).putInt(descriptors.size()).putInt(construct ? 1 : 0).array());
    input.writeBytes(plan);
    input.writeBytes(selections.toByteArray());

    byte[] artifact = new BytecodeWriter().write(new WheelerCompiler().compile(
        "classical class Case { entry void main() {} }"));
    for (String descriptor : descriptors) {
      byte[] name = descriptor.getBytes(StandardCharsets.UTF_8);
      input.write(name.length);
      input.writeBytes(name);
      input.writeBytes(ByteBuffer.allocate(4).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(artifact.length).array());
      input.writeBytes(artifact);
    }
    return input.toByteArray();
  }

  private static Program program() throws Exception {
    String source = """
        module example.discovery_publication;
        import wheeler.runtime.testing.runners.test_source_tests;
        classical class DiscoveryPublication {
          state long matched = 0;
          state long admitted = 0;

          private long unsigned32(borrow byteview input, long start) {
            return input[start] * 16777216 + input[start + 1] * 65536
              + input[start + 2] * 256 + input[start + 3];
          }

          private void requireUnchangedColumn(borrow mut words rows, long mark) {
            long row = 0;
            while (row < 255) limit 255 {
              long expected = 0;
              if (row == 0) { expected = mark; }
              assert(rows[row] == expected);
              row += 1;
            }
          }

          entry void main(borrow byteview input, borrow mut bytes output) {
            assert(bufferLength(output) == 32);
            region arena = new region(/* bytes= */ 73189, /* allocations= */ 6);
            bytes names = allocateBytes(arena, 65025);
            words lengths = allocate(arena, 255);
            words kinds = allocate(arena, 255);
            words values = allocate(arena, 255);
            words limits = allocate(arena, 255);
            bytes target = allocateBytes(arena, 4);
            writeAscii(target, 0, "test");

            // Distinct marks catch writes to the first row even when a
            // failed discovery tries to clear the tables before returning.
            setByte(names, 0, 17);
            setByte(names, 65024, 19);
            set(lengths, 0, 91);
            set(kinds, 0, 92);
            set(values, 0, 93);
            set(limits, 0, 94);

            long planLength = unsigned32(input, 0);
            long tagCount = unsigned32(input, 4);
            SourceTestDiscovery discovery = discoverRootTests(
              input, 20, planLength, 0, unsigned32(input, 8), unsigned32(input, 12), target,
              20 + planLength, tagCount, unsigned32(input, 16) == 1, false, true, 0, 0,
              names, lengths, kinds, values, limits
            );
            if (discovery.matched) { matched = 1; }
            if (discovery.admitted) { admitted = 1; }

            requireUnchangedColumn(lengths, 91);
            requireUnchangedColumn(kinds, 92);
            requireUnchangedColumn(values, 93);
            requireUnchangedColumn(limits, 94);

            long offset = 0;
            while (offset < 65025) limit 65025 {
              long expectedByte = 0;
              if (offset == 0) { expectedByte = 17; }
              if (offset == 65024) { expectedByte = 19; }
              assert(names[offset] == expectedByte);
              offset += 1;
            }

            assert(target[0] == 116);
            assert(target[1] == 101);
            assert(target[2] == 115);
            assert(target[3] == 116);

            drop(target);
            drop(limits);
            drop(values);
            drop(kinds);
            drop(lengths);
            drop(names);
            drop(arena);
          }
        }
        """;

    return new WheelerCompiler().compilePackageModuleFiles(
        Map.of("DiscoveryPublication.w", source), NativeTestRunnerProgram.modules(),
        "example.discovery_publication");
  }
}
