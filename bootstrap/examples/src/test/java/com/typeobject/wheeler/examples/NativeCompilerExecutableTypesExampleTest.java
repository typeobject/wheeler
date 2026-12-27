package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableCalls;
import static com.typeobject.wheeler.examples.NativeCompilerProductFixtures.executableFields;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.examples.NativeCompilerProductFixtures.Fixture;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Compare the executable compiler's signature index before lowering any function body. */
final class NativeCompilerExecutableTypesExampleTest {
  @Test
  void resolvesResultsAndParametersInTheDeclaringModulesScope() throws Exception {
    compare(executableFields("""
        private Choice local(fields.left::Choice other, Choice value) { return value; }
        private fields /* owner */ . right :: Choice right(fields.right::Choice value) { return value; }
        private fields.root::Choice self(Choice value) { return value; }
        record Choice(long field) {}
        public Item item(Color color, Item value) { return value; }
        """));
  }

  @Test
  void bindsAnImportedTypeInAModuleWithoutLocalTypes() throws Exception {
    compare(executableCalls("""
        public record Pair(long value) {}
        public Pair identity(Pair input) { return input; }
        """, """
        private Pair copy(calls.leaf::Pair input) { return input; }
        entry void main() {}
        """));
  }

  @Test
  void sharesEncounterOrderedArraysAcrossSignaturesAndFields() throws Exception {
    compare(executableCalls("""
        public long[64] copy(long [ 64 ] input) { return input; }
        public record Flags(boolean[4] values) {}
        public boolean[4] flags(boolean[4] input) { return input; }
        """, """
        private long[2] small(long[2] input, boolean[4] other) { return input; }
        private long[64] large(long[64] input) { return input; }
        private long first(long[] view) { return view[0]; }
        entry void main() {}
        """));
  }

  @Test
  void sharesSequencesOnlyWhenTheirElementsResolveToTheSameDeclaration() throws Exception {
    compare(executableCalls("""
        public record Pair(long n) {}
        public Pair[64] copy(Pair[64] input) { return input; }
        public long read(Pair[] input) { return input[0].n; }
        """, """
        record Pair(long n) {}
        private Pair[64] local(Pair[64] input) { return input; }
        private calls.leaf::Pair[64] other(calls /* owner */ . leaf :: Pair[64] input) { return input; }
        private long readBoth(Pair[] local, calls.leaf::Pair[] other) { return local[0].n + other[0].n; }
        entry void main() {}
        """));
  }

  @Test
  void rejectsAnUnresolvedFinalTypeBeforeMakingTheFirstCallableAvailable() throws Exception {
    var index = program();
    var compiler = serializedCompiler();
    for (String members : List.of(
        "private Choice bad(Choice value) { return value; }",
        "private void bad(fields.left::Hidden value) {}",
        "private void bad(fields.base::Seed value) {}",
        "private void bad(fields.none::Item value) {}",
        "private void bad(fields.root::Item value) {}",
        "record Private(long n) {} public Private bad(Private value) { return value; }",
        "record Private(long n) {} public void bad(Private value) {}",
        "record Private(long n) {} public void bad(Private[2] input) {}",
        "record Private(long n) {} public void bad(Private[] input) {}",
        "public Slot<long> bad() { return new Slot<long>.Vacant(); }",
        "public void bad(Slot<Done> input) {}",
        "public record Box(Slot<boolean> item) {}",
        "private void bad(Choice[2] input) {}",
        "private void bad(fields.left::Hidden[] input) {}",
        "private void bad(fields.base::Seed[2] input) {}",
        "private void bad(fields.none::Item[] input) {}",
        "private void bad(Item[65] input) {}",
        "private void bad(long[65] input) {}",
        "private long[] bad(long[] input) { return input; }",
        "private byteview bad(borrow byteview input) { return input; }")) {
      var fixture = executableFields("private long ok() { return 1; } " + members);
      byte[] input = frame(fixture);
      var machine = VirtualMachine.withBinaryInput(index, input, 256);
      assertThrows(VmTrap.class,
          () -> CompilerMachineRunner.runWithoutRewindHistory(machine), members);
      assertEquals(0, machine.global("count"));
      assertArrayEquals(new byte[256], machine.hostOutput());
      assertRejected(compiler, input, 8192);
    }
  }

  private static byte[] frame(Fixture fixture) {
    return CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
  }

  private static void compare(Fixture fixture) throws Exception {
    var reference = new BytecodeReader().read(fixture.referenceArtifact());
    var expected = ByteBuffer.allocate(256).order(ByteOrder.LITTLE_ENDIAN);
    for (var function : reference.functions()) {
      expected.putInt(function.returnsValue() ? function.resultType().code() : 0);
      expected.putInt(function.parameterCount());
      for (int i = 0; i < function.parameterCount(); i++) {
        expected.putInt(function.localType(i).code());
      }
    }

    var machine = VirtualMachine.withBinaryInput(program(), frame(fixture), expected.capacity());
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertEquals(reference.functions().size(), machine.global("count"));
    assertArrayEquals(expected.array(), machine.hostOutput());
  }

  private static Program program() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_inputs"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.closure.package_frames"));
    CoreSources.addBinaryClosure(sources);
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    sources.put("Index.w", """
        module example.index;
        import wheeler.compiler.closure.callable_inputs;
        import wheeler.compiler.closure.compiler_inputs;
        import wheeler.compiler.closure.package_frames;
        import wheeler.compiler.encoding;

        classical class Index {
          state long count = 0;

          entry void main(borrow byteview input, borrow mut bytes output) {
            region arena = new region(/* bytes= */ 4461600, /* allocations= */ 40);
            words modules = allocate(arena, INPUT_NAME_ROWS);
            words widths = allocate(arena, INPUT_NAME_ROWS);
            words digests = allocate(arena, 512);
            words targets = allocate(arena, 3072);
            words starts = allocate(arena, 512);
            words lengths = allocate(arena, 512);
            words imports = allocate(arena, 512);
            words direct = allocate(arena, 512);
            words ranks = allocate(arena, 3072);
            words order = allocate(arena, 512);
            words executable = allocate(arena, 512);
            bytes packages = allocateBytes(arena, 32);
            CompilerPackages frame = compilerPackages(input);
            CompilerInputPlan tool = openFramedPackage(
              input, frame.tool, modules, widths, digests, targets, starts, lengths,
              imports, direct, ranks, order, executable
            );
            packageIdentities(input, frame, packages);

            words first = allocate(arena, 512);
            words counts = allocate(arena, 512);
            words nominals = allocate(arena, 512);
            words owners = allocate(arena, 4096);
            words visibility = allocate(arena, 4096);
            words nameStarts = allocate(arena, 4096);
            words nameLengths = allocate(arena, 4096);
            words bodyStarts = allocate(arena, 4096);
            words bodyLengths = allocate(arena, 4096);
            words parameters = allocate(arena, 4096);
            words arities = allocate(arena, 4096);
            words effects = allocate(arena, 4096);
            words results = allocate(arena, 4096);
            words types = allocate(arena, 16384);
            words modes = allocate(arena, 16384);
            words available = allocate(arena, 4096);
            bytes names = allocateBytes(arena, 1048576);
            bytes identities = allocateBytes(arena, 131072);
            words slots = allocate(arena, 8192);
            words functions = allocate(arena, 8192);

            words stringStarts = allocate(arena, 16384);
            words stringLengths = allocate(arena, 16384);
            bytes strings = allocateBytes(arena, 1048576);
            words bases = allocate(arena, 512);
            words aggregates = allocate(arena, 36864);
            words cases = allocate(arena, 32768);
            words members = allocate(arena, 65536);
            words ids = allocate(arena, 4096);
            CallableInputsPlan plan = indexExecutableCallables(
              input, packages, tool.closure.moduleCount, tool.closure, digests, targets,
              imports, direct, order, starts, lengths, first, counts, nominals, owners,
              visibility, nameStarts, nameLengths, bodyStarts, bodyLengths, parameters,
              arities, effects, results, types, modes, available, names, identities,
              slots, functions, modules, widths, stringStarts, stringLengths, strings,
              bases, aggregates, cases, members, ids
            );

            count = plan.count;
            long row = 0;
            long cursor = 0;
            while (row < count) limit 4096 {
              assert(available[row] == 1);
              cursor = writeUnsignedLittleEndian(output, cursor, results[row], 4);
              cursor = writeUnsignedLittleEndian(output, cursor, arities[row], 4);
              long i = 0;
              while (i < arities[row]) limit 64 {
                cursor = writeUnsignedLittleEndian(output, cursor, types[parameters[row] + i], 4);
                i += 1;
              }

              row += 1;
            }

            drop(ids);
            drop(members);
            drop(cases);
            drop(aggregates);
            drop(bases);
            drop(strings);
            drop(stringLengths);
            drop(stringStarts);

            drop(functions);
            drop(slots);
            drop(identities);
            drop(names);
            drop(available);
            drop(modes);
            drop(types);
            drop(results);
            drop(effects);
            drop(arities);
            drop(parameters);
            drop(bodyLengths);
            drop(bodyStarts);
            drop(nameLengths);
            drop(nameStarts);
            drop(visibility);
            drop(owners);
            drop(nominals);
            drop(counts);
            drop(first);

            drop(packages);
            drop(executable);
            drop(order);
            drop(ranks);
            drop(direct);
            drop(imports);
            drop(lengths);
            drop(starts);
            drop(targets);
            drop(digests);
            drop(widths);
            drop(modules);
            drop(arena);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.index");
  }
}
