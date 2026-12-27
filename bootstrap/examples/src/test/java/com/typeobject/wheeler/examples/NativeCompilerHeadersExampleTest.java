package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/** Recovery has only the compiled seed to read module names and imports. */
final class NativeCompilerHeadersExampleTest {
  private static final String LEAF = "module p.a; classical class A {}";
  private static Program compiler;

  @BeforeAll
  static void loadCompiler() throws Exception {
    compiler = serializedCompiler();
  }

  @Test
  void reportsByteWindowsWithinEachOriginalSource() {
    String root = "//! π\nmodule p.b /* x */; import p.a; import q.z; classical class B {}";
    byte[] request = BootstrapCompilerInput.headers(List.of(root.getBytes(UTF_8), LEAF.getBytes(UTF_8)));

    int first = root.substring(0, root.indexOf("p.b")).getBytes(UTF_8).length;
    byte[] expected = {2, (byte) first, 0, 3, 0, (byte) (first + 20), 0, 3, 0,
        (byte) (first + 32), 0, 3, 0, 0, 7, 0, 3, 0};
    assertArrayEquals(expected, inspect(request, expected.length));
    assertRejected(compiler, request, expected.length - 1);
  }

  @Test
  void scansEveryWindowAndTheLastLegalByteOffset() {
    String[] sources = new String[512];
    Arrays.fill(sources, LEAF);
    sources[511] = " ".repeat(32_768 - LEAF.length()) + LEAF;
    byte[] ranges = inspect(frame(sources), 5 * 512);
    assertEquals(5 * 512, ranges.length);
    var rows = ByteBuffer.wrap(ranges).order(ByteOrder.LITTLE_ENDIAN);
    for (int index = 0; index < sources.length; index++) {
      assertEquals(0, rows.get());
      assertEquals(sources[index].indexOf("p.a"), rows.getShort());
      assertEquals(3, rows.getShort());
    }
  }

  @Test
  void fitsTheLastImportAndRejectsOverflowBeforePublication() {
    StringBuilder module = new StringBuilder("module m;");
    for (int n = 100; n < 164; n++) {
      module.append(" import i").append(n).append(';');
    }

    String[] sources = new String[512];
    Arrays.fill(sources, LEAF);
    Arrays.fill(sources, 0, 48, module + " classical class M {}");
    int capacity = 5 * sources.length + 4 * 3072;
    byte[] rows = inspect(frame(sources), capacity);
    assertEquals(capacity, rows.length);
    assertEquals(64, rows[47 * (5 + 4 * 64)]);
    assertEquals(3, rows[capacity - 2]);

    sources[511] = "module last; import m; classical class Last {}";
    assertRejected(compiler, frame(sources), capacity + 4);
    assertRejected(compiler, frame(module + " import z; classical class M {}"), capacity);
  }

  @Test
  void keepsBothBytesOfTheLongestModuleName() {
    String name = "a".repeat(256);
    assertArrayEquals(new byte[] {0, 7, 0, 0, 1},
        inspect(frame("module " + name + "; classical class A {}"), 32));
    assertRejected(compiler, frame("module " + name + "b; classical class A {}"), 32);
  }

  @Test
  void rejectsInvalidLastHeadersAndExtentsBeforeWritingAnyRow() {
    byte[] request = frame(LEAF, LEAF);
    byte[] invalid = request.clone();
    invalid[invalid.length - 1] = (byte) 0xff;
    for (byte[] input : new byte[][] {invalid, frame(), frame(LEAF, ""),
        frame(LEAF, "classical class NoModule {}"),
        frame(LEAF, "module x; import b; import a; classical class X {}"),
        frame(LEAF, "module x; import b; import b; classical class X {}"),
        frame(LEAF, " ".repeat(32_769 - LEAF.length()) + LEAF),
        Arrays.copyOf(request, request.length - 1), Arrays.copyOf(request, request.length + 1),
        new byte[] {-4, -1, -1, -1, 1, 2}}) {
      assertRejected(compiler, input, 32);
    }
  }

  private static byte[] inspect(byte[] input, int capacity) {
    var machine = VirtualMachine.withBinaryInput(compiler, input, capacity);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertEquals(0, machine.global("verification"));
    assertEquals(0, machine.global("codeStart"));
    byte[] rows = machine.hostOutput();
    assertEquals(rows.length, machine.global("finalCursor"));
    return rows;
  }

  // Invalid counts and lengths must reach the Wheeler reader too.
  private static byte[] frame(String... sources) {
    int bytes = Arrays.stream(sources).mapToInt(source -> source.getBytes(UTF_8).length).sum();
    var request = ByteBuffer.allocate(6 + 2 * sources.length + bytes).order(ByteOrder.LITTLE_ENDIAN);
    request.putInt(-4).putShort((short) sources.length);
    for (String source : sources) {
      byte[] data = source.getBytes(UTF_8);
      request.putShort((short) data.length).put(data);
    }
    return request.array();
  }
}
