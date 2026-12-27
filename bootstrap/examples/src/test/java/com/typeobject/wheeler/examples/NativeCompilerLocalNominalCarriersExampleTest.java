package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Checks source, local and closure coordinates at the nominal carrier boundary. */
final class NativeCompilerLocalNominalCarriersExampleTest {
  private static final String SOURCE =
      "record Box(long field) {} Box /* λ */ value = new Box(2); Box read() {}";
  private static final String INPUT = "A x = new Foo(y); Longer get()";

  @Test
  void bindsTheNextNameAcrossTriviaAndAppendsTheLastFrameSlot() throws Exception {
    var machine = bindings("", "", "");
    var initial = machine.snapshot();
    machine.run();

    assertEquals(3, machine.global("references"));
    assertEquals(1, machine.global("values"));
    assertEquals(1, machine.global("constructors"));
    assertEquals(1, machine.global("signatures"));
    assertEquals(63, machine.global("function"));
    assertEquals(255, machine.global("slot"));
    assertEquals(4095, machine.global("target"));
    assertEquals(16384, machine.global("count"));
    assertEquals(1, machine.global("linked"));
    assertEquals(84, machine.global("tail"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  @Test
  void rejectsMalformedDeclarationsBeforeLookingUpAnyName() throws Exception {
    for (String fault : new String[] {
        "set(types, 512, 9223372036854775807);", "set(types, 64, -1);",
        "set(types, 768, 7);", "set(types, 128, 0);", "set(types, 0, 5);"}) {
      var machine = bindings(fault, "", "");
      machine.run();
      assertEquals(0, machine.global("references"), fault);
      assertEquals(81, machine.global("reference"), fault);
    }
  }

  @Test
  void rejectsForgedReferencesBeforeProjectingEarlierRows() throws Exception {
    for (String fault : new String[] {
        "set(refs, 2, 64);", "set(refs, 514, 9223372036854775807);",
        "set(refs, 514, refs[513]);", "set(refs, 1026, 2);",
        "set(refs, 512, refs[512] + 1);", "set(names, 3072, 256);"}) {
      var machine = bindings("", fault, "");
      machine.run();
      assertEquals(3, machine.global("references"), fault);
      assertEquals(82, machine.global("projection"), fault);
      assertEquals(83, machine.global("target"), fault);
    }
  }

  @Test
  void rejectsAnInvalidClosureJoinBeforeIndexingOrAppending() throws Exception {
    for (String fault : new String[] {
        "set(rows, 0, -5000);", "set(rows, 0, 9223372036854775807);",
        "set(rows, 1024, 64);", "set(rows, 1536, 256);", "set(rows, 514, 4);",
        "set(closure, 8191, 510);", "set(closure, 4095, 2);",
        "set(carriers, 0, 511); set(carriers, 16384, 63); set(carriers, 32768, 255);",
        "set(rows, 514, 1); set(rows, 1026, 63); set(rows, 1538, 254);"}) {
      var machine = bindings("", "", fault);
      machine.run();
      assertEquals(1, machine.global("values"), fault);
      assertEquals(16383, machine.global("count"), fault);
      assertEquals(0, machine.global("linked"), fault);
      assertEquals(83, machine.global("target"), fault);
      assertEquals(84, machine.global("tail"), fault);
    }
  }

  @Test
  void rewritesOnlyValueAndSignatureRangesAndRewinds() throws Exception {
    var machine = rewrite(INPUT, "");
    var initial = machine.snapshot();
    machine.run();

    String expected = "long x = new Foo(y); long get()";
    assertArrayEquals(expected.getBytes(StandardCharsets.US_ASCII), machine.hostOutput());
    assertEquals(expected.indexOf("Foo"), machine.global("constructor"));
    assertEquals(expected.lastIndexOf("long"), machine.global("signature"));
    assertEquals(93, machine.global("tail"));

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
  }

  @Test
  void fitsExactlyTheLastOutputByteAndRejectsOneMore() throws Exception {
    // The first substitution grows by three bytes and the last shrinks by two.
    String input = INPUT + " ".repeat(32767 - INPUT.length());
    var full = rewrite(input, "");
    CompilerMachineRunner.runWithoutRewindHistory(full);
    assertEquals(32768, full.global("size"));
    assertEquals(' ', full.hostOutput()[32767]);

    var excess = rewrite(input + " ", "");
    excess.run();
    assertEquals(0, excess.global("size"));
    assertEquals(90, excess.global("first"));
    assertEquals(91, excess.global("constructor"));
    assertEquals(92, excess.global("signature"));
  }

  @Test
  void rejectsInvalidRewriteCoordinatesWithoutChangingRowsOrBytes() throws Exception {
    for (String fault : new String[] {
        "reference(refs, rows, 2, 9223372036854775807, 1, 3);",
        "reference(refs, rows, 2, 18, 9223372036854775807, 3);",
        "reference(refs, rows, 2, 12, 1, 3);", "set(rows, 2562, 4);",
        "set(refs, 2, 9223372036854775807); set(rows, 2, refs[2]);",
        "set(rows, 514, 4);", "reference(refs, rows, 2, 18, 7, 3);",
        "reference(refs, rows, 2, 18, 257, 2);"}) {
      var machine = rewrite(INPUT + "x".repeat(256), fault);
      machine.run();
      assertEquals(0, machine.global("size"), fault);
      assertEquals(90, machine.global("first"), fault);
      assertEquals(91, machine.global("constructor"), fault);
      assertEquals(92, machine.global("signature"), fault);
      assertEquals(93, machine.global("tail"), fault);
    }
  }

  private static int offset(String spelling) {
    return SOURCE.substring(0, SOURCE.indexOf(spelling)).getBytes(StandardCharsets.UTF_8).length;
  }

  private static VirtualMachine bindings(String declaration, String projection, String append)
      throws Exception {
    var sources = new LinkedHashMap<String, String>();
    for (String module : new String[] {
        "local_nominal_references", "local_nominal_carrier_projections",
        "counted_local_nominal_carriers"}) {
      sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.closure." + module));
    }
    sources.put("Bind.w", """
        module example.bind;
        import wheeler.compiler.closure.counted_local_nominal_carriers;
        import wheeler.compiler.closure.local_nominal_carrier_projections;
        import wheeler.compiler.closure.local_nominal_references;

        classical class Bind {
          state long references = 0;
          state long reference = 0;
          state long projection = 0;
          state long values = 0;
          state long constructors = 0;
          state long signatures = 0;
          state long function = 0;
          state long slot = 0;
          state long target = 0;
          state long count = 0;
          state long linked = 0;
          state long tail = 0;

          entry void main(borrow utf8 source) {
            region arena = new region(944640, 7);
            words types = allocate(arena, 832);
            words refs = allocate(arena, 1536);
            words names = allocate(arena, 7168);
            words operations = allocate(arena, 2048);
            words rows = allocate(arena, 4096);
            words closure = allocate(arena, 36864);
            words carriers = allocate(arena, 65536);
            set(types, 0, 1);
            set(types, 64, 7);
            set(types, 128, 3);
            set(types, 768, %d);
            set(refs, 0, 81);
            set(rows, 0, 82);
            set(rows, 3, 84);
            set(carriers, 65535, 83);
            %s
            LocalNominalReferencePlan found = materializeLocalNominalReferences(
              source, 1, types, refs
            );
            reference = refs[0];
            if (found.valid) {
              references = found.referenceCount;
              set(names, 0, 63);
              set(names, 1024, %d);
              set(names, 2048, 5);
              set(names, 3072, 255);
              set(operations, 0, 1);
              set(operations, 256, %d);
              set(operations, 512, 3);
              %s
              LocalNominalCarrierProjectionPlan plan = publishLocalNominalCarrierProjections(
                source, references, refs, 1, names, 1, operations, rows
              );
              if (plan.valid) {
                values = plan.valueCount;
                constructors = plan.constructorCount;
                signatures = plan.signatureCount;
                set(closure, 4095, 1);
                set(closure, 8191, 511);
                %s
                CountedLocalNominalCarrierPlan result = appendLocalNominalCarrierProjections(
                  511, references, rows, 4095, 1, 4096, closure, 16383, carriers
                );
                count = result.projectionCount;
                if (result.valid) {
                  linked = 1;
                }
              }
            }
            projection = rows[0];
            tail = rows[3];
            function = carriers[32767];
            slot = carriers[49151];
            target = carriers[65535];
            drop(carriers);
            drop(closure);
            drop(rows);
            drop(operations);
            drop(names);
            drop(refs);
            drop(types);
            drop(arena);
          }
        }
        """.formatted(offset(" Box /*"), declaration, offset("value"), offset("Box(2)"),
            projection, append));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.bind");
    return new VirtualMachine(program, SOURCE.getBytes(StandardCharsets.UTF_8));
  }

  private static VirtualMachine rewrite(String input, String fault) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.local_nominal_carriers"));
    sources.put("Rewrite.w", """
        module example.rewrite;
        import wheeler.compiler.closure.local_nominal_carriers;

        classical class Rewrite {
          state long size = 0;
          state long first = 0;
          state long constructor = 0;
          state long signature = 0;
          state long tail = 0;

          private void reference(borrow mut words refs, borrow mut words rows, long row,
            long start, long width, long role) {
            set(refs, 512 + row, start);
            set(refs, 1024 + row, width);
            set(rows, 512 + row, role);
            set(rows, 2048 + row, start);
            set(rows, 2560 + row, width);
          }

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(61440, 3);
            words refs = allocate(arena, 1536);
            words rows = allocate(arena, 4096);
            words carriers = allocate(arena, 2048);
            reference(refs, rows, 0, 0, 1, 1);
            reference(refs, rows, 1, 10, 3, 2);
            reference(refs, rows, 2, 18, 6, 3);
            setByte(output, 0, 90);
            set(rows, 3073, 91);
            set(carriers, 1538, 92);
            set(carriers, 1539, 93);
            %s
            LocalNominalCarrierPlan plan = writeLocalNominalCarriers(
              input, bufferLength(input), 3, refs, rows, carriers, output
            );
            if (plan.valid) {
              size = plan.length;
            }
            first = output[0];
            constructor = rows[3073];
            signature = carriers[1538];
            tail = carriers[1539];
            setOutputLength(output, size);
            drop(carriers);
            drop(rows);
            drop(refs);
            drop(arena);
          }
        }
        """.formatted(fault));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.rewrite");
    return VirtualMachine.withBinaryInput(program, input.getBytes(StandardCharsets.US_ASCII), 32768);
  }
}
