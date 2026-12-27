package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.examples.NativeCompilerProductFixtures.Fixture;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Runs the serialized compiler executable on framed package and source inputs. */
final class NativeCompilerBinaryInputExampleTest {
  @Test
  void compilesABinaryEntryThatPublishesItsOwnOutput() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        entry void main(borrow byteview input, borrow mut bytes output) {
          long length = bufferLength(input);
          long first = input[0];
          long last = input[1];
          setByte(output, 0, last);
          setByte(output, 1, first);
          setOutputLength(output, length);
        }
        """);
    var run = VirtualMachine.withBinaryInput(compile(fixture), new byte[] {-1, 37}, 8);
    var initial = run.snapshot();
    run.run();
    assertArrayEquals(new byte[] {37, -1}, run.hostOutput());

    while (run.historySize() > 0) {
      run.rewindOne();
    }

    assertEquals(initial, run.snapshot());
    run.run();
    assertArrayEquals(new byte[] {37, -1}, run.hostOutput());
  }

  @Test
  void forwardsSharedBytesAsAnImmutableView() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long first(borrow bytes data) {
          long value = data[0];
          return value;
        }
        private long read(borrow bytes input) { return first(input); }
        entry void main(borrow byteview input) { outcome = read(input); }
        """);
    var machine = VirtualMachine.withBinaryInput(compile(fixture), new byte[] {42});
    machine.run();
    assertEquals(42, machine.global("outcome"));
  }

  @Test
  void rejectsWritesThroughSharedBytesAndKeepsTheHostInputContract() throws Exception {
    var compiler = serializedCompiler();
    for (String body : List.of(
        "private void write(borrow bytes data) { setByte(data, 0, 1); } entry void main() {}",
        "entry void main(borrow bytes data) {}")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("", body);
      assertThrows(CompilerException.class, fixture::referenceArtifact);

      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void publishesTheWidthOfOneUtf8Scalar() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        entry void main(borrow utf8 input, borrow mut bytes output) {
          long width = utf8Width(input, 0);
          setByte(output, 0, width);
          setOutputLength(output, 1);
        }
        """);
    var run = new VirtualMachine(compile(fixture), new byte[] {(byte) 0xc3, (byte) 0xa9}, 8);
    run.run();
    assertArrayEquals(new byte[] {2}, run.hostOutput());
  }

  @Test
  void checksBothOutputLocalsBeforePublishingTheLastInstruction() throws Exception {
    // Two parameters and 63 four-local reads leave slots 254 and 255
    // for the effect. Keep both inputs at the 64-statement block limit.
    StringBuilder body = new StringBuilder("""
        private long add(long a, long b) { return a + b; }
        entry void main(borrow byteview input, borrow mut bytes output) {
        """);
    for (int i = 0; i < 61; i++) {
      body.append("long v").append(i).append(" = input[0];\n");
    }

    String end = "setOutputLength(output, size); }";
    String lastReads = "long next = input[0]; long size = input[1]; ";
    var program = compile(NativeCompilerProductFixtures.executableRoot("", body + lastReads + end));
    assertEquals(256, program.function(program.entryFunctionId()).localCount());

    // A two-argument call takes six locals and a length takes three.
    String wider = "long next = add(v0, v1); long size = bufferLength(input); ";
    var excess = NativeCompilerProductFixtures.executableRoot("", body + wider + end);
    var input = CompilerMachineRunner.frame(excess.archive(), excess.manifest().canonicalBytes());
    assertRejected(serializedCompiler(), input, 16384);
  }

  @Test
  void rejectsMalformedHostWritesBeforePublishingCode() throws Exception {
    var compiler = serializedCompiler();
    for (String statement : List.of("setOutputLength(input, 1);", "setOutputLength(output, input);",
        "setOutputLength(output, 1, 2);", "setOutputLength(output, 1) extra;",
        "setOutputLength(output, 9223372036854775808);", "setByte(input, 0, 1);",
        "setByte(output, 0, input);", "set(output, 0, 1);")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("",
          "entry void main(borrow byteview input, borrow mut bytes output) { " + statement + " }");
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void compilesAnArchiveWithOnlyTheExecutableRoot() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("",
        "private long read() { return 19; } entry void main() { outcome = read(); }");
    assertCompiles(fixture, 19);
  }

  @Test
  void keepsRoomForTheCompilerInputAndOutputWhileLinkingCalls() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "public long id(long n) { return n; }",
        "entry void main() { outcome = id(42); }");
    var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());

    // Charge the host for ten MiB, close to the compiler's two archives,
    // graphs and output. Even a small root needs the full type window here.
    int capacity = 10 * 1024 * 1024 - input.length;
    var machine = VirtualMachine.withBinaryInput(serializedCompiler(), input, capacity);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(fixture.referenceArtifact(), machine.hostOutput());
  }

  @Test
  void verifiesAFullModuleAndItsLastClaimWithoutLoadingInterpreterFrames() throws Exception {
    StringBuilder helpers = new StringBuilder();
    for (int id = 0; id < 63; id++) {
      helpers.append("private long read").append(id).append("() { return 42; }\n");
    }

    var fixture = NativeCompilerProductFixtures.executableRoot("", helpers + """
        entry void main() { outcome = read62(); }
        theorem Last proves steps(read62, 8);
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void evaluatesLiteralsBesideNamedArgumentsBeforeTheCallTransfer() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long sum(long a, long b) { return a + b; }
        private boolean same(boolean a, boolean b) { return a == b; }
        private long adjust(long value) { return sum(value, -2); }
        entry void main() {
          long top = sum(9223372036854775807, -9223372036854775808);
          boolean ok = same(true, false);
          assert(ok == false);
          long initial = sum(45, top);
          outcome = adjust(initial);
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void readsTheCurrentGlobalAndBindsConstantsInTheCallersScope() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private const long VALUE = 2;
        private const boolean ENABLED = true;
        private long sum(long a, long b) { return a + b; }
        private boolean flag(boolean value) { return value; }
        entry void main() {
          outcome = sum(product.values::VALUE, VALUE);
          boolean ok = flag(ENABLED);
          assert(ok);
          outcome = sum(outcome, 27);
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void rejectsBadLiteralArgumentsBeforePublishingTheEntry() throws Exception {
    var compiler = serializedCompiler();
    for (String actual : List.of("true", "9223372036854775808", "-9223372036854775809",
        "-", "1 2", "7,", "false extra", "product.values::MISSING", "wrong::VALUE",
        "product.values::VALUE extra", "product.values::")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
          private long id(long value) { return value; }
          entry void main() { outcome = id(%s); }
          """.formatted(actual));
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void branchesOverTheCompleteGuardedResult() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private const long productValue = 13;
        private boolean positive(long value) {
          if (0 < value) { return value == productValue; }
          return false;
        }
        private long choose(boolean first, long value) {
          if (first) { return value + 2; }
          if (value == 0) { return product.values::VALUE; }
          return -1;
        }
        entry void main() {
          boolean yes = positive(13);
          outcome = choose(yes, 40);
          long other = choose(false, 0);
          assert(other == 13);
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void bindsGuardedConstantsInTheCallingModule() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private const boolean READY = true;
        private const long VALUE = 9;
        private boolean same(long a, long b) { return a == b; }
        private boolean ready(long value) {
          if (same(value, -1)) { return READY; }
          return false;
        }
        private long choose(long value) {
          if (ready(value)) { return product.values::VALUE; }
          if (same(value, 0)) { return VALUE; }
          return -1;
        }
        entry void main() {
          long first = choose(-1);
          long second = choose(0);
          outcome = first + second;
        }
        """);
    assertCompiles(fixture, 22);
  }

  @Test
  void placesNestedGuardsAfterCallsAndEarlierGuardFrames() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long id(long value) { return value; }
        private long sum(long limitValue) {
          long index = 0;
          long total = 0;
          while (index < limitValue) limit 3 {
            index += 1;
            long next = id(index);
            if (next == 1) { total += 40; }
            if (next == limitValue) { total += next; }
          }
          return total;
        }
        entry void main() { outcome = sum(2); }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void bindsSignedLoopOperandsThroughTheirTerminators() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long sum(long limitValue) {
          long index = 0;
          long total = 44;
          while (index < limitValue) limit 2 {
            long delta = -1;
            boolean ready = delta == -1;
            assert(ready);
            assert(delta == -1);
            if (delta == -1) { total += -1; }
            index += 1;
          }
          return total;
        }
        entry void main() { outcome = sum(2); }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void rejectsLoopOperandPrefixesBeforePublishingAnyBytes() throws Exception {
    var compiler = serializedCompiler();
    for (String statement : List.of("index += 1 + ;", "index + = 1;", "index = 1 false;",
        "index = index 1;", "boolean ok = true false;", "boolean ok = index = = 0;",
        "if (index = = 0) { index += 1; }", "index += -9223372036854775809;")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("", """
          entry void main() {
            long index = 0;
            while (index < 2) limit 2 { %s }
            outcome = index;
          }
          """.formatted(statement));
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void placesGuardTargetsAfterLoopsInTheCurrentFunction() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long choose(long limitValue, boolean early) {
          long index = 0;
          while (index < limitValue) limit 8 { index += 1; }
          if (early) { return index; }
          if (index == 2) { return index + 37; }
          return 0;
        }
        entry void main() {
          long first = choose(3, true);
          long second = choose(2, false);
          long third = choose(1, false);
          assert(third == 0);
          outcome = first + second;
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void countsCallTransfersInOnlyTheCurrentCallablePrefix() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("", """
        private long add(long a, long b) { return a + b; }
        private long choose(long value) {
          long next = add(value, 1);
          if (next == 1) { return next + 1; }
          next += 1;
          if (next == 40) { return next; }
          return 0;
        }
        entry void main() {
          long first = choose(0);
          long second = choose(38);
          outcome = first + second;
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void joinsBothArmsAfterAComputedGuard() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableRoot("", """
        private boolean enabled(long value) { return value == 0; }
        private long choose(long value) {
          if (enabled(value) == false) { return 2; }
          if (value == 0) { return 40; } else { return 1; }
          return 0;
        }
        entry void main() { outcome = choose(0) + choose(1); }
        """), 42);
  }

  @Test
  void rejectsInvalidGuardsBeforePublishingTheEntry() throws Exception {
    var compiler = serializedCompiler();
    for (String guard : List.of("if (id(value)) { return 1; }",
        "if (enabled(value) == 0) { return 1; }",
        "if (enabled(value)) { return false; }",
        "if (value == 0) { return 1; } else { return true; }",
        "if (value < 2) { return value == 0; }")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("", """
          private long id(long value) { return value; }
          private boolean enabled(long value) { return value == 0; }
          private long choose(long value) { %s return 0; }
          entry void main() { outcome = choose(1); }
          """.formatted(guard));
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsTheCallDestinationAndFutureBindingsAsArguments() throws Exception {
    var compiler = serializedCompiler();
    for (String statements : List.of("long next = id(next); outcome = next;",
        "outcome = id(next); long next = 2;")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("",
          "private long id(long x) { return x; } entry void main() { " + statements + " }");
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void bindsTypedConstantsForDeclarationsAndReturns() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private const boolean READY = true;
        private boolean ready() { return READY; }
        entry void main() {
          long first = product.values::VALUE;
          boolean ok = READY;
          boolean read = ready();
          assert(read == ok);
          outcome = first;
        }
        """);
    assertCompiles(fixture, 13);
  }

  @Test
  void fillsReversibleSlotsFromLiteralsAndQualifiedProducts() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private rev long first() { return product.values::VALUE; }
        private rev boolean second() { return false; }
        private rev long minimum() { return -9223372036854775808; }
        entry void main() { outcome += product.values::VALUE; }
        theorem First proves inverse(first);
        theorem Second proves inverse(second);
        theorem Minimum proves inverse(minimum);
        """);
    assertCompiles(fixture, 13);
  }

  @Test
  void updatesEarlierFrameValuesAfterEvaluatingTheRightSide() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        private long adjust(long value) {
          long total = value;
          total += total + 1;
          total -= value;
          value = total;
          value ^= 2;
          return value;
        }
        entry void main() {
          long n = adjust(30);
          boolean ok = false;
          ok = n == 29;
          ok ^= false;
          assert(ok);
          n += product.values::VALUE;
          outcome = n;
        }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void rejectsMistypedOrUnboundFrameUpdatesWithoutPublishing() throws Exception {
    var compiler = serializedCompiler();
    for (String statement : List.of("ok += true;", "ok -= false;", "ok ^= 1;", "ok = 0;",
        "value += ok;", "value = false;", "missing -= 1;", "value + = 1;", "value *= 2;")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("", """
          entry void main() { boolean ok = true; long value = 0; %s outcome = value; }
          """.formatted(statement));
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void evaluatesUpdatesBeforeLoadingTheDeclaredGlobal() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;", """
        state long other = 5;
        private long value() { return product.values::VALUE; }
        entry void main() {
          outcome = value();
          other += outcome + 2;
          other -= 1;
          other ^= 7;
          outcome += other;
        }
        """);
    assertCompiles(fixture, 33);
  }

  @Test
  void rejectsIncompleteOrMistypedUpdatesBeforePublication() throws Exception {
    var compiler = serializedCompiler();
    for (String statement : List.of("outcome + = 3;", "outcome += true;", "outcome *= 2;",
        "outcome += product.values::MISSING;", "outcome += wrong::VALUE;",
        "outcome += product.values::VALUE extra;", "assert(product.values::VALUE);",
        "boolean wrong = product.values::VALUE;", "long wrong = true;",
        "assert(outcome == true);", "boolean flag = true; assert(flag == 1);",
        "boolean flag = true; assert(flag < false);")) {
      var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;",
          "entry void main() { outcome = 2; " + statement + " }");
      var input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void keepsLocalNamesSeparateFromQualifiedImports() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableRoot("import product.values;",
        "private const long product = 7; private const long VALUE = 2; "
            + "entry void main() { outcome += product.values::VALUE; outcome += VALUE; }");
    assertCompiles(fixture, 15);
  }

  @Test
  void compilesTheQualifiedRootThroughTheCompilerEntry() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableQualifiedValues(), -42);
  }

  @Test
  void compilesAChainBeyondTheFixedSourceFramesThroughTheCompilerEntry() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableForwardingChain(256), 41);
  }

  @Test
  void linksAnImportedCallToFunctionZeroThroughTheCompilerEntry() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "public long answer() { return 42; }", "entry void main() { outcome = answer(); }");
    assertCompiles(fixture, 42);
  }

  @Test
  void relocatesLocalAndImportedCallsWithTheSameSourceOrdinal() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "private long value() { return 42; } public long answer() { return value(); }",
        "private long read() { return calls.leaf::answer(); } "
            + "entry void main() { outcome = read(); }");
    assertCompiles(fixture, 42);
  }

  @Test
  void qualifiesDependencyClaimsAndRebasesSubjectsThroughTheCompilerEntry() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableProofs("theorem Limit proves steps(local, 8);");
    var linked = new BytecodeReader().read(fixture.referenceArtifact());
    assertEquals(List.of("calls.leaf::Limit", "calls.leaf::Leaf", "calls.middle::Limit", "Limit"),
        linked.proofCertificates().stream().map(proof -> proof.name()).toList());
    assertCompiles(fixture, 42);
  }

  @Test
  void insertsResultSlotsOnlyForReversibleBodiesInSourceOrder() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls("""
        private long first() { return 42; }
        private rev long next(long token) { return token + 1; }
        public long answer() { return first(); }
        private rev boolean copy(boolean value) { return value; }
        theorem Next proves inverse(next);
        theorem Again proves inverse(next);
        theorem First proves steps(first, 8);
        """, """
        private rev void empty() {}
        entry void main() { outcome = answer(); }
        theorem Empty proves inverse(empty);
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void linksMixedBorrowedAndReversibleHelpersWithoutAnEntryGlobal() throws Exception {
    var executable = compile(NativeCompilerProductFixtures.callableChain());
    var run = new VirtualMachine(executable);
    var initial = run.snapshot();
    run.run();
    while (run.historySize() > 0) {
      run.rewindOne();
    }

    assertEquals(initial, run.snapshot());
    run.run();
  }

  @Test
  void rejectsClaimsBeforePublishingAnyLinkedProgram() throws Exception {
    var compiler = serializedCompiler();
    for (var fixture : List.of(
        NativeCompilerProductFixtures.executableProofs("theorem Limit proves steps(local, 1);"),
        NativeCompilerProductFixtures.executableProofs("theorem Bad proves inverse(local);"),
        NativeCompilerProductFixtures.executableCalls(
            "public long answer() { return 42; } theorem Bad proves steps(answer, 1);",
            "entry void main() { outcome = answer(); }"))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void compilesAnExecutableBeyondTheInterpreterFunctionTable() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableCallChain(25), 42);
  }

  @Test
  void linksNominalPeersWithTheOriginalGlobalsCallsAndProofs() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls("""
        public record Node(long value, Link next) {}
        public variant Link { case End(); case More(Node node); }
        public long answer() { return 42; }
        theorem Bound proves steps(answer, 8);
        """, """
        private record Node(boolean value, Link next) {}
        private enum Link { case Zebra; case Alpha; }
        entry void main() { outcome = answer(); }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void keepsLayoutsFromModulesWithoutCallables() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls("""
        public record Payload(long[4] values) {}
        enum State { case Empty; case Ready; }
        """, """
        record Packet(boolean ok, long [ 4 ] values, boolean[2] flags) {}
        entry void main() { outcome = 42; }
        """);
    assertCompiles(fixture, 42);
  }

  @Test
  void bindsImportedFieldTypesByDirectOwnerBeforeAssigningDescriptorIds() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableFields("""
        public record Pair(fields.right::Choice right, fields.left::Choice left, Color color) {}
        public variant Result { case Ok(Item item); case Bad(Pair pair); }
        """), 42);
  }

  @Test
  void keepsQualifiedFieldsDistinctWhenALocalTypeShadowsBothImports() throws Exception {
    assertCompiles(NativeCompilerProductFixtures.executableFields("""
        record Pair(Choice local, fields.root::Choice same, fields.left::Choice other) {}
        variant Choice { case Next(Pair pair); case End(fields /* owner */ . right :: Choice tag); }
        """), 42);
  }

  @Test
  void rejectsAmbiguousPrivateAndTransitiveFieldTypesBeforePublication() throws Exception {
    var compiler = serializedCompiler();
    for (String type : List.of("Choice", "Hidden", "fields.left::Hidden", "Seed", "fields.base::Seed",
        "fields.right::Color", "fields.root::Item", "Item[2]", "Color[]")) {
      var fixture = NativeCompilerProductFixtures.executableFields("record Bad(" + type + " value) {}");
      assertThrows(CompilerException.class, fixture::referenceArtifact, type);
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void bindsImportedConstantsAfterNominalDeclarations() throws Exception {
    var fixture = NativeCompilerProductFixtures.executableCalls(
        "record Peer(long value) {} private const long LATE = 42; "
            + "protected public private const long VALUE = LATE;",
        "entry void main() { outcome = VALUE; }");
    byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
    byte[] expected = fixture.referenceArtifact();

    var machine = VirtualMachine.withBinaryInput(serializedCompiler(), input, expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(expected, machine.hostOutput());
  }

  @Test
  void rejectsBrokenLayoutsEvenWhenNoBodyReadsThem() throws Exception {
    var compiler = serializedCompiler();
    for (String declaration : List.of(
        "record Peer(Missing value) {}",
        "record Peer(long value) {} variant Peer { case End(); }",
        "record Peer(long value) {} public record Exposed(Peer peer) {}",
        "variant Choice { case Bad(Missing value); }",
        "record Peer(long[65] values) {}",
        "record Peer(long value) {} private const long LATE = UNKNOWN;",
        "record Peer(long value) {} theorem Bad proves steps(answer, 1);")) {
      var fixture = NativeCompilerProductFixtures.executableCalls(declaration,
          "entry void main() { outcome = 42; }");
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsIncompleteCallableProductsBeforePublication() throws Exception {
    String entry = "entry void main() { outcome = answer(); }";
    String helper = "public long answer() { return 42; }";
    var compiler = serializedCompiler();
    for (var fixture : List.of(
        NativeCompilerProductFixtures.executableCalls("private long answer() { return 42; }", entry),
        NativeCompilerProductFixtures.executableCalls("record Peer(Missing value) {} " + helper, entry),
        NativeCompilerProductFixtures.executableCalls("state long extra = 0; " + helper, entry),
        NativeCompilerProductFixtures.executableCalls(helper, "private void run() {}"),
        NativeCompilerProductFixtures.executableCalls(helper, "entry void main() { outcome = missing(); }"))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsInvalidFramesAndUnresolvedConstantsWithoutPublishing() throws Exception {
    var compiler = serializedCompiler();
    var qualified = NativeCompilerProductFixtures.executableQualifiedValues();
    byte[] damaged = qualified.archive().clone();
    damaged[damaged.length - 1] ^= 1;
    byte[] graph = qualified.manifest().canonicalBytes();
    var unresolved = NativeCompilerProductFixtures.executableRoot("import product.values;",
        "private const long BAD = MISSING; entry void main() { outcome += VALUE; }");

    for (byte[] input : List.of(
        new byte[3], new byte[4], new byte[] {0, 0, 0, 0, (byte) 0xff},
        new byte[] {-1, -1, -1, -1, 0},
        CompilerMachineRunner.frame(qualified.archive(), new byte[0]),
        CompilerMachineRunner.frame(damaged, graph),
        CompilerMachineRunner.frame(unresolved.archive(), unresolved.manifest().canonicalBytes()))) {
      assertRejected(compiler, input, 4096);
    }
  }

  @Test
  void rejectsAnArtifactOneByteOverCapacityBeforeWriting() throws Exception {
    var compiler = serializedCompiler();
    for (var fixture : List.of(NativeCompilerProductFixtures.executableQualifiedValues(),
        NativeCompilerProductFixtures.executableCallChain(2),
        NativeCompilerProductFixtures.executableRoot("",
            "record Pair(long a, long b) {} entry void main() {}"))) {
      byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
      assertRejected(compiler, input, fixture.referenceArtifact().length - 1);
    }
  }

  static void assertRejected(Program compiler, byte[] input, int capacity) {
    var machine = VirtualMachine.withBinaryInput(compiler, input, capacity);
    assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
    assertEquals(0, machine.global("verification"));
    assertEquals(0, machine.global("finalCursor"));
    assertEquals(0, machine.global("codeStart"));
    assertArrayEquals(new byte[capacity], machine.hostOutput());
  }

  static Program serializedCompiler() throws Exception {
    var bytes = new BytecodeWriter().write(CompilerSources.minimalCompilerProgram());
    return new BytecodeReader().read(bytes);
  }

  private static Program compile(Fixture fixture) throws Exception {
    byte[] expected = fixture.referenceArtifact();
    byte[] input = CompilerMachineRunner.frame(fixture.archive(), fixture.manifest().canonicalBytes());
    return compile(expected, input, fixture.manifest().root());
  }

  static Program compile(byte[] expected, byte[] input, String root) throws Exception {
    var machine = VirtualMachine.withBinaryInput(serializedCompiler(), input, expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);

    assertEquals(1, machine.global("verification"));
    assertEquals(expected.length, machine.global("finalCursor"));
    // Section six carries the code. Read its offset from the reference file.
    long codeStart = ByteBuffer.wrap(expected).order(ByteOrder.LITTLE_ENDIAN).getLong(40 + 5 * 32 + 8);
    assertEquals(codeStart, machine.global("codeStart"));
    assertArrayEquals(expected, machine.hostOutput());

    var executable = new BytecodeReader().read(machine.hostOutput());
    assertEquals(root + "::main",
        executable.function(executable.entryFunctionId()).name());
    return executable;
  }

  private static void assertCompiles(Fixture fixture, long outcome) throws Exception {
    var run = new VirtualMachine(compile(fixture));
    var initial = run.snapshot();
    run.run();
    assertEquals(outcome, run.global("outcome"));
    while (run.historySize() > 0) {
      run.rewindOne();
    }

    assertEquals(initial, run.snapshot());
    run.run();
    assertEquals(outcome, run.global("outcome"));
  }
}
