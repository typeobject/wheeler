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
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Exercise the compiler boundary without runner admission hiding a bad graph. */
final class NativeCompilerSourceWindowsExampleTest {
  private static final String LIBRARY = """
      module p.lib;
      classical class Library {
        const long BASE = 41;
        public long value() { return BASE; }
      }
      """;
  private static final String MAIN = """
      module p.root;
      import p.lib;
      classical class Main {
        state long result = 0;
        entry void main() { result = value() + 1; }
      }
      """;

  @Test
  void bindsForwardImportsInSeparateUtf8RangesAndChecksTheExactOutputSize() throws Exception {
    Program compiler = compiler();
    String root = "/* café 𝄞 */\n" + MAIN;
    byte[] expected = compile(compiler, root, LIBRARY);
    reject(compiler, input(root, LIBRARY), expected.length - 1);
    reject(compiler, input(root.replace("value() + 1", "BASE"), LIBRARY), 4096);
  }

  @Test
  void excludesCommentsAndSpacesBeforeSemicolonsFromHeaderNames() throws Exception {
    compile(compiler(), MAIN.replace("p.root;", "p.root  ;").replace("p.lib;", "p.lib /* use */;"),
        LIBRARY.replace("p.lib;", "p.lib /* declaration */;"));
  }

  @Test
  void rejectsBadNamesRootsAndEdgesBeforeWritingAnyOutput() throws Exception {
    Program compiler = compiler();
    for (byte[] bad : List.of(
        input(MAIN),
        input(MAIN, LIBRARY, LIBRARY),
        input(MAIN, LIBRARY.replace("classical", "import p.root; classical")),
        input(MAIN.replace("p.lib", "p.root")),
        input(MAIN.replace("import p.lib;", "import p.lib; import p.lib;"), LIBRARY),
        input(MAIN, LIBRARY, "module p.other; classical class Unused {}"),
        input(MAIN, LIBRARY.replace("module p.lib;", "")),
        input(MAIN, LIBRARY, LIBRARY, LIBRARY, LIBRARY, LIBRARY, LIBRARY, LIBRARY, LIBRARY))) {
      reject(compiler, bad, 4096);
    }

    byte[] wrongRoot = input(MAIN, LIBRARY);
    wrongRoot[1] = 2;
    reject(compiler, wrongRoot, 4096);

    for (long invalid : new long[] {Long.MIN_VALUE, -1, 0, 32769, Long.MAX_VALUE}) {
      var frame = ByteBuffer.wrap(input(MAIN, LIBRARY)).order(ByteOrder.LITTLE_ENDIAN);
      frame.putLong(10, invalid);
      reject(compiler, frame.array(), 4096);
      frame.putLong(10, MAIN.getBytes(StandardCharsets.UTF_8).length);
      frame.putLong(2, invalid);
      reject(compiler, frame.array(), 4096);
    }
  }

  private static byte[] compile(Program compiler, String root, String dependency) throws Exception {
    var reference = new WheelerCompiler().compileModuleFiles(
        Map.of("A.w", root, "B.w", dependency), "p.root");
    var expected = new BytecodeWriter().write(reference);
    var machine = VirtualMachine.withBinaryInput(compiler, input(root, dependency), expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(expected, machine.hostOutput());

    var execution = new VirtualMachine(new BytecodeReader().read(machine.hostOutput()));
    execution.run();
    assertEquals(42, execution.global("result"));
    return expected;
  }

  private static void reject(Program compiler, byte[] input, int capacity) {
    var machine = VirtualMachine.withBinaryInput(compiler, input, capacity);
    assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
    byte[] untouched = new byte[capacity];
    untouched[0] = 17;
    untouched[capacity - 1] = 19;
    assertArrayEquals(untouched, machine.hostOutput());
  }

  // The caller can keep unrelated bytes in the same loan. Each source
  // borders a byte that cannot appear in a valid UTF-8 string.
  private static byte[] input(String... sources) {
    int header = 2 + sources.length * 16;
    int length = header + 1;
    for (String source : sources) {
      length += source.getBytes(StandardCharsets.UTF_8).length + 1;
    }

    var input = ByteBuffer.allocate(length).order(ByteOrder.LITTLE_ENDIAN);
    input.put((byte) sources.length).put((byte) 0);
    input.position(header).put((byte) -1);
    for (int row = 0; row < sources.length; row++) {
      byte[] bytes = sources[row].getBytes(StandardCharsets.UTF_8);
      input.putLong(2 + row * 16, input.position()).putLong(10 + row * 16, bytes.length);
      input.put(bytes).put((byte) -1);
    }
    return input.array();
  }

  private static Program compiler() throws Exception {
    String driver = """
        module example.windows;
        import wheeler.compiler.driver;
        import wheeler.core.encoding.binary;
        classical class Windows {
          entry void main(borrow byteview input, borrow mut bytes output) {
            setByte(output, 0, 17);
            setByte(output, bufferLength(output) - 1, 19);
            region arena = new region(144, 2);
            long count = input[0];
            words offsets = allocate(arena, count);
            words lengths = allocate(arena, count);
            long row = 0;
            while (row < count) limit 9 {
              set(offsets, row, readSigned(input, 2 + row * 16));
              set(lengths, row, readSigned(input, 10 + row * 16));
              row += 1;
            }

            Compilation product = compileSourceSet(input, input[1], offsets, lengths, output);
            setOutputLength(output, product.length);
            drop(lengths);
            drop(offsets);
            drop(arena);
          }
        }
        """;
    return new WheelerCompiler().compilePackageModuleFiles(
        Map.of("Driver.w", driver), NativeTestRunnerProgram.modules(), "example.windows");
  }
}
