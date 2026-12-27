package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Feeds forged producer rows to the identity boundary, after decoding would normally finish. */
final class NativeCompilerIdentityWindowsExampleTest {
  private static final byte[] INPUT = {1, 2, 3, 4, 5, 6, 7, 8};

  @Test
  void rejectsDetachedCaseAndMemberWindowsBeforeHashing() throws Exception {
    // The variant has one empty arm and one payload. All three forgeries still
    // fit the enclosing tables, so checking the table lengths alone misses them.
    for (String change : new String[] {
        "set(cases, 257, 0); set(cases, 384, 1);",
        "set(members, 256, 0);",
        "set(aggregates, 448, 0);"}) {
      reject("aggregate_identities", """
          words aggregates = allocate(arena, 576);
          words cases = allocate(arena, 512);
          words members = allocate(arena, 1024);
          bytes dependencies = allocateBytes(arena, 2048);
          bytes packageId = allocateBytes(arena, 32);
          bytes moduleId = allocateBytes(arena, 32);
          set(aggregates, 0, 4);
          set(aggregates, 64, 511);
          set(aggregates, 320, 2);
          set(aggregates, 448, 1);
          set(cases, 385, 1);
          set(members, 256, 1);
          set(members, 768, 1);
          %s
          publishAggregateModuleIdentity(input, 8, packageId, moduleId, 0, dependencies,
            511, 1, 2, 1, aggregates, cases, members, output);
          drop(moduleId);
          drop(packageId);
          drop(dependencies);
          drop(members);
          drop(cases);
          drop(aggregates);
          """.formatted(change));
    }
  }

  @Test
  void checksTypeWidthBeforeMultiplyingAndRequiresTheAdjacentInverse() throws Exception {
    for (String change : new String[] {
        "set(rows, 639, 9223372036854775807);",
        "set(rows, 639, 1);",
        "set(rows, 127, 1); set(rows, 319, 0); set(rows, 383, 8);"}) {
      reject("function_product_identities", """
          words rows = allocate(arena, 640);
          bytes dependencies = allocateBytes(arena, 2048);
          bytes id = allocateBytes(arena, 32);
          set(rows, 63, 63);
          set(rows, 255, 8);
          set(rows, 319, -1);
          %s
          publishFunctionProductIdentity(input, 8, rows, 63, id, 0, dependencies, id, id, id, output);
          drop(id);
          drop(dependencies);
          drop(rows);
          """.formatted(change));
    }
  }

  @Test
  void checksUnselectedOwnershipEventsAndAllowsTheTerminalRelease() throws Exception {
    String events = """
        words events = allocate(arena, 40960);
        set(events, 0, 3);
        set(events, 8192, 4096);
        set(events, 16384, 63);
        set(events, 24576, 255);
        set(events, 32768, 0);
        %s
        publishOwnershipProductIdentity(63, 1, events, output);
        drop(events);
        """;
    for (String change : new String[] {"set(events, 8192, 9223372036854775807);",
        "set(events, 0, 2);", "set(events, 16384, 62); set(events, 24576, 256);"}) {
      reject("ownership_product_identities", events.formatted(change));
    }

    var machine = machine("ownership_product_identities", events.formatted(""));
    var before = machine.snapshot();
    machine.run();
    var expected = new ByteArrayOutputStream();
    expected.writeBytes("wheeler-callable-ownership-product-1".getBytes(StandardCharsets.US_ASCII));
    for (long word : new long[] {1, 3, 4096, 255, 0}) {
      expected.writeBytes(ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putLong(word).array());
    }
    assertArrayEquals(MessageDigest.getInstance("SHA-256").digest(expected.toByteArray()), machine.hostOutput());

    var after = machine.snapshot();
    while (machine.historySize() > 0) machine.rewindOne();
    assertEquals(before, machine.snapshot());
    machine.run();
    assertEquals(after, machine.snapshot());
  }

  @Test
  void rejectsForgedCallDirectionAndImportedIdentityBeforePublication() throws Exception {
    for (String change : new String[] {"set(instructions, 4096, 2);", "set(imported, 8192, 512);",
        "setByte(externalIds, 31, 1);", "set(local, 4096, 64); set(imported, 4096, 64);"}) {
      reject("relocation_identities", """
          words instructions = allocate(arena, 24576);
          words local = allocate(arena, 8192);
          words imported = allocate(arena, 12288);
          bytes localIds = allocateBytes(arena, 131072);
          bytes externalIds = allocateBytes(arena, 131072);
          set(instructions, 12288, 0x0200);
          set(imported, 8192, 511);
          %s
          publishRelocationIdentity(0, 1, instructions, 1, local, localIds, 1, imported, externalIds, output);
          drop(externalIds);
          drop(localIds);
          drop(imported);
          drop(local);
          drop(instructions);
          """.formatted(change));
    }
  }

  @Test
  void checksTheLastSymbolAndRejectsBadRangesWithoutPublishingTheFirstModule() throws Exception {
    // Both modules use the same source digest. Only the root imports a module
    // and contributes a symbol, so a late failure can expose a partial prefix.
    var sources = sources("wheeler.compiler.closure.scalar_module_identities");
    sources.put("ScalarWindows.w", """
        module example.scalar_windows;
        import wheeler.compiler.closure.plan;
        import wheeler.compiler.closure.scalar_module_identities;
        classical class ScalarWindows {
          state long count = 0;
          state long first = 0;
          state long tail = 0;
          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(900000, 15);
            words order = allocate(arena, 512);
            words digests = allocate(arena, 512);
            words names = allocate(arena, 512);
            words sizes = allocate(arena, 512);
            words edges = allocate(arena, 512);
            words imports = allocate(arena, 512);
            words targets = allocate(arena, 3072);
            words starts = allocate(arena, 512);
            words widths = allocate(arena, 512);
            bytes packageId = allocateBytes(arena, 32);
            bytes symbols = allocateBytes(arena, 524288);
            words values = allocate(arena, 16384);
            words resolved = allocate(arena, 16384);
            bytes ids = allocateBytes(arena, 16384);
            set(order, 1, 1);
            set(digests, 0, 1);
            set(digests, 1, 1);
            set(names, 0, 65);
            set(names, 1, 66);
            set(sizes, 0, 1);
            set(sizes, 1, 1);
            set(imports, 1, 1);
            set(starts, 1, 16383);
            set(widths, 1, 1);
            set(values, 16383, -9223372036854775808);
            set(resolved, 16383, 1);
            setByte(symbols, 524287, 71);
            setByte(ids, 0, 91);
            setByte(ids, 32, 92);
            setByte(ids, 64, 93);

            if (input[0] == 1) { set(digests, 1, 9223372036854775807); }
            if (input[0] == 2) { set(names, 1, 67); }
            if (input[0] == 3) { set(edges, 1, 1); }
            if (input[0] == 4) { set(imports, 1, -1); }
            if (input[0] == 5) { set(starts, 1, 9223372036854775807); }
            if (input[0] == 6) { set(widths, 1, -1); }
            if (input[0] == 7) { set(resolved, 16383, 0); }
            if (input[0] == 8) { set(targets, 0, -1); }

            CountedClosurePlan plan = new CountedClosurePlan(2, 0, 1, 1);
            ScalarModuleIdentityPlan result = publishScalarModuleIdentities(
              input, input, plan, order, digests, names, sizes, edges, imports, targets,
              starts, widths, packageId, symbols, values, resolved, ids);
            count = result.moduleCount;
            assert(result.valid == (count == 2));
            first = ids[0];
            tail = ids[64];
            long i = 0;
            while (i < 32) limit 32 {
              setByte(output, i, ids[32 + i]);
              i += 1;
            }
            setOutputLength(output, 32);
            drop(ids);
            drop(resolved);
            drop(values);
            drop(symbols);
            drop(packageId);
            drop(widths);
            drop(starts);
            drop(targets);
            drop(imports);
            drop(edges);
            drop(sizes);
            drop(names);
            drop(digests);
            drop(order);
            drop(arena);
          }
        }
        """);
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.scalar_windows");
    byte[] input = (" " + "0".repeat(64) + "AB").getBytes(StandardCharsets.US_ASCII);
    byte[] unchanged = new byte[32];
    unchanged[0] = 92;
    for (int mode = 0; mode <= 9; mode++) {
      input[0] = (byte) mode;
      if (mode == 9) input[64] = 'G';
      var machine = VirtualMachine.withBinaryInput(program, input, 32);
      var before = machine.snapshot();
      machine.run();
      assertEquals(93, machine.global("tail"));
      if (mode == 0) {
        byte[] leaf = scalarDigest('A', null);
        assertEquals(2, machine.global("count"));
        assertEquals(Byte.toUnsignedInt(leaf[0]), machine.global("first"));
        assertArrayEquals(scalarDigest('B', leaf), machine.hostOutput());
      } else {
        assertEquals(0, machine.global("count"), "mode " + mode);
        assertEquals(91, machine.global("first"));
        assertArrayEquals(unchanged, machine.hostOutput());
      }

      while (machine.historySize() > 0) machine.rewindOne();
      assertEquals(before, machine.snapshot());
    }
  }

  private static byte[] scalarDigest(char name, byte[] dependency) throws Exception {
    var input = ByteBuffer.allocate(256).order(ByteOrder.LITTLE_ENDIAN);
    input.put("wheeler-scalar-module-product-1".getBytes(StandardCharsets.US_ASCII));
    input.put(new byte[64]).putShort((short) 1).put((byte) name);
    if (dependency == null) {
      input.putShort((short) 0).putShort((short) 0);
    } else {
      input.putShort((short) 1).put(dependency).putShort((short) 1);
      input.put(new byte[31]).put((byte) 71).put((byte) 1).putLong(Long.MIN_VALUE);
    }

    var hash = MessageDigest.getInstance("SHA-256");
    hash.update(input.flip());
    return hash.digest();
  }

  private static void reject(String owner, String code) throws Exception {
    var machine = machine(owner, code);
    var before = machine.snapshot();
    var failure = assertThrows(VmTrap.class, machine::run, code);
    assertEquals(VmTrap.Code.ASSERTION, failure.code(), code);
    assertArrayEquals(new byte[32], machine.hostOutput());
    while (machine.historySize() > 0) machine.rewindOne();
    assertEquals(before, machine.snapshot());
  }

  private static LinkedHashMap<String, String> sources(String module) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(module));
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    if (sources.values().stream().anyMatch(text -> text.contains("import wheeler.core.encoding.binary;"))) {
      CoreSources.addBinaryClosure(sources);
    }

    return sources;
  }

  private static VirtualMachine machine(String owner, String code) throws Exception {
    String module = "wheeler.compiler.closure." + owner;
    var sources = sources(module);
    sources.put("IdentityWindows.w", """
        module example.identity_windows;
        import %s;
        classical class IdentityWindows {
          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(700000, 6);
            %s
            setOutputLength(output, 32);
            drop(arena);
          }
        }
        """.formatted(module, code));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.identity_windows");
    return VirtualMachine.withBinaryInput(program, INPUT, 32);
  }
}
