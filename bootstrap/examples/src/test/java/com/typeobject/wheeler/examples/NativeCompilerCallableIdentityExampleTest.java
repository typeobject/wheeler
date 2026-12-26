package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerArchiveClosureExampleTest.callableIdentity;
import static java.nio.charset.StandardCharsets.US_ASCII;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Keep the same signature and source bytes in both packages to isolate the owner digest. */
final class NativeCompilerCallableIdentityExampleTest {
  private static final byte[] TOOL = "compiler".getBytes(US_ASCII);
  private static final byte[] LIBRARY = "dependency".getBytes(US_ASCII);
  private static final String SOURCE_ID = "01abfe23".repeat(8);

  @Test
  void bindsEachRowToItsPackageEvenWhenTheLibraryFunctionComesFirst() throws Exception {
    var machine = run(program(), 0);
    assertEquals(1, machine.global("valid"));
    byte[] expected = new byte[131072];
    var rows = ByteBuffer.wrap(expected);
    for (byte[] archive : List.of(LIBRARY, TOOL)) {
      rows.put(callableIdentity(archive, SOURCE_ID, "read", 1, 0, "long", List.of("long"), List.of(0)));
    }

    rows.put((byte) 93);
    assertArrayEquals(expected, machine.hostOutput());
  }

  @Test
  void rejectsBadSecondRowsWithoutPublishingTheFirstDigest() throws Exception {
    var program = program();
    byte[] expected = new byte[131072];
    expected[0] = 91;
    expected[63] = 92;
    expected[64] = 93;
    for (int fault = 1; fault <= 6; fault++) {
      var machine = run(program, fault);
      assertEquals(0, machine.global("valid"), "fault " + fault);
      assertArrayEquals(expected, machine.hostOutput(), "fault " + fault);
    }
  }

  private static VirtualMachine run(Program program, int fault) throws Exception {
    var sha = MessageDigest.getInstance("SHA-256");
    var input = ByteBuffer.allocate(137).put(sha.digest(TOOL)).put(sha.digest(LIBRARY))
        .put(SOURCE_ID.getBytes(US_ASCII)).put("readlong".getBytes(US_ASCII)).put((byte) fault);
    var machine = VirtualMachine.withBinaryInput(program, input.array(), 131072);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    return machine;
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_identities"));
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    sources.put("Keys.w", """
        module example.keys;
        import wheeler.compiler.closure.callable_identities;

        classical class Keys {
          state long valid = 0;

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(/* bytes= */ 393440, /* allocations= */ 14);
            bytes packages = allocateBytes(arena, 64);
            words digests = allocate(arena, 2);
            words owners = allocate(arena, 2);
            words visibility = allocate(arena, 2);
            words names = allocate(arena, 2);
            words sizes = allocate(arena, 2);
            words results = allocate(arena, 2);
            words widths = allocate(arena, 2);
            words effects = allocate(arena, 2);
            words first = allocate(arena, 2);
            words counts = allocate(arena, 2);
            words types = allocate(arena, 16384);
            words lengths = allocate(arena, 16384);
            words modes = allocate(arena, 16384);

            long i = 0;
            while (i < 64) limit 64 {
              setByte(packages, i, input[i]);
              i += 1;
            }

            long row = 0;
            while (row < 2) limit 2 {
              set(digests, row, 64);
              set(owners, row, 1 - row);
              set(visibility, row, 1);
              set(names, row, 128);
              set(sizes, row, 4);
              set(results, row, 132);
              set(widths, row, 4);
              set(first, row, 16382 + row);
              set(counts, row, 1);
              set(types, 16382 + row, 132);
              set(lengths, 16382 + row, 4);
              row += 1;
            }

            long fault = input[136];
            if (fault == 1) { set(digests, 0, 74); }
            if (fault == 2) { set(owners, 1, 2); }
            if (fault == 3) { set(first, 1, 16384); }
            if (fault == 4) { set(modes, 16383, 3); }
            if (fault == 5) { set(sizes, 1, 9223372036854775807); }
            if (fault == 6) { set(types, 16383, -1); }

            setByte(output, 0, 91);
            setByte(output, 63, 92);
            setByte(output, 64, 93);
            if (publishCallableIdentities(
              input, input, /* moduleCount= */ 2, /* localModules= */ 1, /* callableCount= */ 2,
              digests, owners, visibility, names, sizes, results, widths, effects, first, counts,
              types, lengths, modes, packages, output
            )) {
              valid = 1;
            }

            drop(modes);
            drop(lengths);
            drop(types);
            drop(counts);
            drop(first);
            drop(effects);
            drop(widths);
            drop(results);
            drop(sizes);
            drop(names);
            drop(visibility);
            drop(owners);
            drop(digests);
            drop(packages);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.keys");
  }
}
