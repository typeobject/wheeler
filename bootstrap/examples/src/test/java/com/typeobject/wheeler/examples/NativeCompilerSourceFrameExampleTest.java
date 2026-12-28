package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.TransitionObserver;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Exercise the compiler artifact's typed entry without an archive or a test driver. */
final class NativeCompilerSourceFrameExampleTest {
  private static final String MAIN = "classical class Main { entry void main() {} }";

  @Test
  void preservesBareRecordFunctionAndClassNamesAtTheSourceLimit() throws Exception {
    var compiler = serializedCompiler();
    String source = Files.readString(Path.of("src/main/wheeler/classical/data/Records.w"));
    String full = source + " ".repeat(32_768 - source.getBytes(UTF_8).length);
    var reference = new WheelerCompiler().compile(full);
    byte[] input = BootstrapCompilerInput.sources(List.of(full.getBytes(UTF_8)), 0);
    var program = compare(compiler, reference, input);
    assertEquals("main", program.function(program.entryFunctionId()).name());

    var machine = new VirtualMachine(program);
    machine.run();
    assertEquals(5, machine.global("width"));
    assertEquals(1, machine.global("equal"));
    assertRejected(compiler, length(Arrays.copyOf(input, input.length + 1), 32_769), 4096);
  }

  @Test
  void resolvesConstantsAcrossStateMethodsAndNominals() throws Exception {
    var compiler = serializedCompiler();
    String mixed = """
        classical class Mixed {
          const long RESULT = LATER + 2;
          state long result = RESULT;
          record Pair(long value) {}
          long read() { return LATER; }
          private const long LATER = 40;
          entry void main() { assert(read() == 40); assert(result == 42); }
        }
        """;
    for (String source : List.of(mixed,
        Files.readString(Path.of("src/main/wheeler/classical/data/FiniteEnums.w")),
        Files.readString(Path.of("src/main/wheeler/proof/CertifiedInverseBounds.w")))) {
      var reference = new WheelerCompiler().compile(source);
      var input = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
      var machine = new VirtualMachine(compare(compiler, reference, input));
      machine.run();
      assertEquals(MachineStatus.HALTED, machine.status());
    }

    for (String replacement : List.of("const long RESULT = 1;", "const long LATER = RESULT;",
        "const long LATER = missing;", "const long LATER;")) {
      var bad = mixed.replace("private const long LATER = 40;", replacement);
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 4096);
    }
  }

  @Test
  void linksStateBeyondTheInterpreterWindow() throws Exception {
    var compiler = serializedCompiler();
    String delegated = Files.readString(
        Path.of("src/main/wheeler/quantum/algorithms/DelegatedComputation.w"));
    var input = BootstrapCompilerInput.sources(List.of(delegated.getBytes(UTF_8)), 0);
    var program = compare(compiler, new WheelerCompiler().compile(delegated), input);
    var transcript = new VirtualMachine(program);
    transcript.run();
    assertEquals(1, transcript.global("verified"));
    assertEquals(0, transcript.global("generalPrivacyClaim"));

    // The class and main take two of the 256 source name rows. Reverse
    // lexical order so the last state's name ID differs from its ordinal.
    var declarations = new StringBuilder("classical class Globals {");
    for (int index = 253; index >= 0; index--) {
      declarations.append("state long value").append(index).append(" = ").append(index).append(';');
    }

    String entry = "entry void main() { value0 = value253 - 211; assert(value0 == 42); } }";
    String source = declarations + entry;
    var reference = new WheelerCompiler().compile(source);
    var frame = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
    var machine = new VirtualMachine(compare(compiler, reference, frame));
    var initial = machine.snapshot();
    machine.run();
    assertEquals(42, machine.global("value0"));
    assertEquals(253, machine.global("value253"));
    var complete = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
    machine.run();
    assertEquals(complete, machine.snapshot());

    for (String bad : List.of(declarations + "state long extra = 0;" + entry,
        source.replace("state long value0", "state long value253"),
        source.replace("value0 = 0;", "value0 = unknown;"))) {
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 32_768);
    }
  }

  @Test
  void countsHistoryStatementsAndStopsRewindAtCommit() throws Exception {
    var compiler = serializedCompiler();
    String calibration = Files.readString(Path.of("src/main/wheeler/quantum/workflows/CalibrationCompiler.w"));
    byte[] input = BootstrapCompilerInput.sources(List.of(calibration.getBytes(UTF_8)), 0);
    var accepted = new VirtualMachine(compare(compiler, new WheelerCompiler().compile(calibration), input));
    accepted.run();
    assertEquals(1, accepted.global("compiled"));
    assertEquals(1, accepted.historySize());
    accepted.rewindOne();
    assertThrows(VmTrap.class, accepted::rewindOne);

    String source = """
        classical class History {
          state long changes = 0;
          rev void mark() { checkpoint(); changes += 1; }
          theorem Rewind proves inverse(mark);
          void save() { checkpoint(); commit(); }
          theorem Cost proves steps(save, 3);
          entry void main() {
            mark();
            reverse mark();
            assert(changes == 0);
            save();
            changes += 42;
            checkpoint();
          }
        }
        """;
    var frame = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
    var machine = new VirtualMachine(compare(compiler, new WheelerCompiler().compile(source), frame));
    machine.run();
    assertEquals(42, machine.global("changes"));
    var finish = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(0, machine.global("changes"));
    assertThrows(VmTrap.class, machine::rewindOne);
    machine.run();
    assertEquals(finish, machine.snapshot());

    for (String bad : List.of(source.replace("save, 3", "save, 2"),
        source.replace("checkpoint(); changes", "commit(); changes"),
        source.replace("commit();", "commit(1);"), source.replace("checkpoint();", "checkpoint(0);"),
        source.replace("changes += 42;", "changes = commit();"))) {
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(bad));
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 4096);
    }
  }

  @Test
  void preservesCoherentCallsAndTheirInverses() throws Exception {
    var compiler = serializedCompiler();
    String source = """
        classical class Basis {
          state long value = 0;
          coherent rev void step() { add(); value ^= 1; reverse add(); }
          coherent rev void add() { value += 3; }
          theorem Undo proves inverse(step);
          entry void main() {
            step();
            assert(value == -1);
            reverse step();
            assert(value == 0);
          }
        }
        """;
    var frame = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
    var program = compare(compiler, new WheelerCompiler().compile(source), frame);
    assertEquals(List.of(true, true, false), program.functions().stream()
        .map(function -> function.coherent()).toList());

    var machine = new VirtualMachine(program);
    var initial = machine.snapshot();
    machine.run();
    var finish = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(initial, machine.snapshot());
    machine.run();
    assertEquals(finish, machine.snapshot());

    // Check the signature and the body even when a theorem names only
    // the caller. Coherence must hold down the entire call chain.
    for (String bad : List.of(source.replace("coherent rev void add", "rev void add"),
        source.replace("value ^= 1;", "checkpoint();"),
        source.replace("value ^= 1;", "assert(value == 3);"),
        source.replace("rev void add", "void add"),
        source.replace("entry void main", "coherent rev void extra(long n) {} entry void main"),
        source.replace("entry void main", "coherent rev long extra() { return 0; } entry void main"))) {
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(bad));
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 4096);
    }
  }

  @Test
  void callsTheLastCoherentMethodAcrossAModuleBoundary() throws Exception {
    var compiler = serializedCompiler();
    var dependency = new StringBuilder("module p.actions; classical class Actions {");
    for (int i = 0; i < 63; i++) {
      dependency.append("coherent rev void f").append(i).append("() {}");
    }

    String last = "public coherent rev void last() { f0(); } theorem Undo proves inverse(last); }";
    String root = """
        module p.main;
        import p.actions;
        classical class Caller { entry void main() { p.actions::last(); } }
        """;
    var modules = new LinkedHashMap<String, String>();
    modules.put("Actions.w", dependency + last);
    modules.put("Caller.w", root);
    var reference = new WheelerCompiler().compileModuleFiles(modules, "p.main");
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var program = compare(compiler, reference, BootstrapCompilerInput.sources(files, 1));
    assertEquals(64, program.entryFunctionId());
    var machine = new VirtualMachine(program);
    machine.run();
    assertEquals(MachineStatus.HALTED, machine.status());

    String excess = dependency + "coherent rev void extra() {}" + last;
    assertRejected(compiler, BootstrapCompilerInput.sources(
        List.of(excess.getBytes(UTF_8), root.getBytes(UTF_8)), 1), 32768);
  }

  @Test
  void checksEveryReversibleBindingAndFillsOnlyTheReturnedSlot() throws Exception {
    var compiler = serializedCompiler();
    String source = Files.readString(Path.of("src/main/wheeler/classical/control/ReversibleResult.w"));
    String choices = source.replace("long result = left + right;", """
        long result2 = left - right;
        long result = (left + right);
        long other = left + 8;
        """);
    String grouped = choices.replace("left + right", "(left) + ((right))")
        .replace("return result;", "return ((result));");
    String unused = choices.replace("left - right", "left + 9223372036854775807");
    for (String program : List.of(source, choices, grouped, unused,
        choices.replace("return result;", "return other;"))) {
      byte[] input = BootstrapCompilerInput.sources(List.of(program.getBytes(UTF_8)), 0);
      var artifact = compare(compiler, new WheelerCompiler().compile(program), input);
      var machine = new VirtualMachine(artifact);
      var initial = machine.snapshot();
      machine.run();
      assertEquals(42, machine.global("observed"));
      var finish = machine.snapshot();
      while (machine.historySize() > 0) {
        machine.rewindOne();
      }

      assertEquals(initial, machine.snapshot());
      machine.run();
      assertEquals(finish, machine.snapshot());
    }

    for (String bad : List.of(choices.replace("left - right", "left - observed"),
        choices.replace("left + 8", "result + 8"), choices.replace("left + 8", "left"),
        choices.replace("long other", "boolean other"), choices.replace("long other", "long nil"),
        choices.replace("return result;", "return left;"), choices.replace("return result;", "return missing;"),
        choices.replace("left + right", "left + right + 1"), choices.replace("left + 8", "left < 8"))) {
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(bad));
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 4096);
    }
  }

  @Test
  void evaluatesForLimitsOnceAndRunsTheUpdateAfterContinue() throws Exception {
    var compiler = serializedCompiler();
    String control = Files.readString(Path.of("src/main/wheeler/classical/control/BootstrapControl.w"));
    String nested = """
        classical class Nested {
          state long calls = 0;
          state long updates = 0;
          state long sum = 0;
          long maximum() { calls += 1; return 4; }
          long step() { updates += 1; return 1; }
          entry void main() {
            for (long i = 0; i < 4; i += step()) limit maximum() {
              if (i == 0) { continue; }
              if (i == 3) { break; }
              for (long j = 4; 0 < j; j -= 1) limit 4 {
                if (j == 4) { continue; }
                if (j == 1) { break; }
                sum += i * j;
              }
            }
            assert(calls == 1);
            assert(updates == 3);
            assert(sum == 15);
          }
        }
        """;
    for (String source : List.of(control, nested)) {
      var frame = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
      var machine = new VirtualMachine(compare(compiler, new WheelerCompiler().compile(source), frame));
      var start = machine.snapshot();
      machine.run();
      assertEquals(MachineStatus.HALTED, machine.status());
      var finish = machine.snapshot();
      while (machine.historySize() > 0) {
        machine.rewindOne();
      }

      assertEquals(start, machine.snapshot());
      machine.run();
      assertEquals(finish, machine.snapshot());
    }

    String limited = nested.replace("limit maximum()", "limit 2");
    var frame = BootstrapCompilerInput.sources(List.of(limited.getBytes(UTF_8)), 0);
    var machine = new VirtualMachine(compare(compiler, new WheelerCompiler().compile(limited), frame));
    assertThrows(VmTrap.class, machine::run);
    assertEquals(2, machine.global("updates"));
    assertEquals(5, machine.global("sum"));

    for (String bad : List.of(nested.replace("long i = 0", "i = 0"),
        nested.replace("i < 4;", "i;"), nested.replace("i += step()", "step()"),
        nested.replace("i += step()", "i += true"), nested.replace("limit maximum()", "limit true"),
        nested.replace("limit maximum()", ""))) {
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(bad));
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 4096);
    }
  }

  @Test
  void constructsAndMatchesClosedSlotVariants() throws Exception {
    var compiler = serializedCompiler();
    String source = Files.readString(Path.of("src/main/wheeler/classical/data/Variants.w"));
    var frame = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
    var machine = new VirtualMachine(compare(compiler, new WheelerCompiler().compile(source), frame));
    var before = machine.snapshot();
    machine.run();
    assertEquals(9, machine.global("selected"));
    assertEquals(1, machine.global("equal"));
    assertEquals(11, machine.global("presence"));
    var after = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(before, machine.snapshot());
    machine.run();
    assertEquals(after, machine.snapshot());

    for (String bad : List.of(source.replace("Slot<long> makeSlot", "Slot makeSlot"),
        source.replace("Holding(value)", "Holding(true)"),
        source.replace("Holding(value)", "Holding()"), source.replace(".Vacant();", ".Vacant(1);"),
        source.replace(".Vacant();", ".Empty();"), source.replace("Slot<long>", "Slot<bytes>"),
        source.replace("Slot<long>", "Slot<long[]>"), source.replace("Slot<long>", "Slot<LookupResult>"),
        source.replace("Slot<long>", "Slot<void>"), source.replace("Slot<long>", "Slot<long"),
        source.replace("case Slot<long>.Vacant()", "case Slot<Done>.Vacant()"),
        source.replace("long presentValue", "boolean presentValue"))) {
      assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(bad));
      assertRejected(compiler, BootstrapCompilerInput.sources(List.of(bad.getBytes(UTF_8)), 0), 8192);
    }
  }

  @Test
  void numbersNestedSlotsBeforeTheirContainersInSourceOrder() throws Exception {
    String source = """
        classical class Presence {
          state long result = 0;
          Slot<Slot<long>> wrap() {
            return new Slot < Slot /* nesting */ <long> >.Holding(new Slot<long>.Vacant());
          }
          variant Reply { case Accepted(Slot<Done> outcome); case Missing(); }
          record Receipt(Slot<boolean> flag) {}
          entry void main() {
            Slot<Slot<long>> nested = wrap();
            match (nested) {
              case Slot<Slot<long>>.Vacant() { result = -1; }
              case Slot<Slot<long>>.Holding(Slot<long> inner) {
                if (inner == new Slot<long>.Vacant()) { result += 1; }
              }
            }
            Reply reply = new Reply.Accepted(new Slot<Done>.Holding(done));
            Receipt receipt = new Receipt(new Slot<boolean>.Holding(true));
            Slot<long[2]> pair = new Slot<long[0x2]>.Holding(new long[2](2, 41));
            match (pair) {
              case Slot<long[2]>.Vacant() { result = -2; }
              case Slot<long[2]>.Holding(long[2] items) { result += items[1]; }
            }
            assert(result == 42);
          }
        }
        """;
    var input = BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
    var program = compare(serializedCompiler(), new WheelerCompiler().compile(source), input);
    assertEquals(List.of("Slot<long>", "Slot<Slot<long>>", "Slot<Done>", "Reply", "Slot<boolean>",
        "Slot<long[2]>"), program.variantTypes().stream().map(type -> type.name()).toList());
    var machine = new VirtualMachine(program);
    machine.run();
    assertEquals(42, machine.global("result"));
  }

  @Test
  void checksClosedSlotNameAndPayloadLimits() throws Exception {
    var compiler = serializedCompiler();
    String template = "classical class Limit { entry void main() { %1$s item = new %1$s.Vacant(); } }";
    String name = "Slot<".repeat(42) + "long" + ">".repeat(42);
    assertEquals(256, name.length());
    for (var type : List.of(name, "Slot<boolean[64]>", "Slot<Slot<Done[1]>>")) {
      String source = template.formatted(type);
      String padded = source + " ".repeat(32_768 - source.getBytes(UTF_8).length);
      var input = BootstrapCompilerInput.sources(List.of(padded.getBytes(UTF_8)), 0);
      var program = compare(compiler, new WheelerCompiler().compile(padded), input);
      assertEquals(type, program.variantTypes().getLast().name());
    }

    for (var type : List.of("Slot<" + name + ">", "Slot<long[65]>", "Slot<Done[0]>")) {
      var input = BootstrapCompilerInput.sources(List.of(template.formatted(type).getBytes(UTF_8)), 0);
      assertRejected(compiler, input, 32_768);
    }
  }

  @Test
  void linksQualifiedArrayAndSliceElementsToTheirDeclaringModule() throws Exception {
    var modules = new LinkedHashMap<String, String>();
    Path path = Path.of("src/main/wheeler/modules");
    for (String name : List.of("ModuleMain.w", "Results.w", "Collections.w", "Arithmetic.w")) {
      modules.put(name, Files.readString(path.resolve(name)));
    }

    var reference = new WheelerCompiler().compileModuleFiles(modules, "examples.main");
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var frame = BootstrapCompilerInput.sources(files, 0);
    var compiler = serializedCompiler();
    var machine = new VirtualMachine(compare(compiler, reference, frame));
    var before = machine.snapshot();
    machine.run();
    assertEquals(8, machine.global("nominalArrayValue"));
    assertEquals(26, machine.global("nominalSliceValue"));
    assertEquals(1, machine.global("qualifiedVariant"));
    var after = machine.snapshot();
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(before, machine.snapshot());
    machine.run();
    assertEquals(after, machine.snapshot());

    String original = modules.get("ModuleMain.w");
    for (String replacement : List.of("examples.results::Pair[2]", "examples.arithmetic::Pair[1]",
        "examples.arithmetic::Pair[]", "examples.arithmetic::Missing[2]")) {
      modules.put("ModuleMain.w", original.replace("new examples.arithmetic::Pair[2]", "new " + replacement));
      var bad = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
      assertRejected(compiler, BootstrapCompilerInput.sources(bad, 0), 8192);
    }
  }

  @Test
  void resolvesEightModulesWithTheRootLastAndDependenciesInReverseOrder() throws Exception {
    var modules = new LinkedHashMap<String, String>();
    for (int i = 6; i >= 0; i--) {
      String imports = i == 0 ? "" : "import p.m" + (i - 1) + ";";
      String value = i == 0 ? "36" : "f" + (i - 1) + "() + 1";
      modules.put("M" + i + ".w", "module p.m" + i + "; " + imports
          + " classical class M" + i + " { public long f" + i + "() { return " + value + "; } }");
    }
    modules.put("Root.w", """
        module p.root;
        import p.m6;
        classical class Root {
          state long result = 0;
          entry void main() { result = f6(); }
        }
        """);

    var reference = new WheelerCompiler().compileModuleFiles(modules, "p.root");
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var input = BootstrapCompilerInput.sources(files, 7);
    var machine = new VirtualMachine(compare(serializedCompiler(), reference, input));
    machine.run();
    assertEquals(42, machine.global("result"));
  }

  @Test
  void scansEachOwnerOnceWhileLinkingStateClaimsAndBodies() throws Exception {
    var compiler = serializedCompiler();
    var modules = new LinkedHashMap<String, String>();
    modules.put("Base.w", """
        module p.base;
        classical class Base { public long get() { long theorem = 42; return theorem; } }
        """);
    modules.put("Read.w", """
        module p.read;
        classical class Read {
          public long read(long n) { return n + 1; }
          theorem Cost proves steps(read, 8);
        }
        """);
    modules.put("Main.w", """
        module p.main;
        import p.base;
        import p.read;
        classical class Main {
          state long value = -1;
          theorem Cost proves steps(tick, 2);
          rev void tick() { value += 1; }
          theorem Undo proves inverse(tick);
          entry void main() { tick(); value = read(get()); }
        }
        """);
    var reference = new WheelerCompiler().compileModuleFiles(modules, "p.main");
    var expected = new BytecodeWriter().write(reference);
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var frame = BootstrapCompilerInput.sources(files, 2);

    // Headers and declaration indexing have their own passes. Count only
    // scanner entries within each call that appends a typed module.
    var scans = new ArrayList<Integer>();
    var observer = new TransitionObserver() {
      private int active = -1;

      @Override
      public void observe(Observation event) {
        if (event.instructionIndex() != 0 && event.opcode() != Opcode.RETURN_VALUE) {
          return;
        }

        String name = compiler.function(event.functionId()).name();
        if (name.equals("wheeler.compiler.closure.executable_bodies::appendTypedModule")) {
          if (event.instructionIndex() == 0) {
            active = 0;
          } else {
            scans.add(active);
            active = -1;
          }
        } else if (active >= 0 && event.instructionIndex() == 0
            && name.equals("wheeler.lexer.scanner::scan")) {
          active++;
        }
      }
    };
    var machine = VirtualMachine.withBinaryInput(compiler, frame, expected.length, observer);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(expected, machine.hostOutput());
    assertEquals(List.of(1, 1, 1), scans);

    var bad = modules.get("Read.w").replace("read, 8", "read, 1").getBytes(UTF_8);
    var invalid = BootstrapCompilerInput.sources(List.of(files.getFirst(), bad, files.getLast()), 2);
    assertRejected(compiler, invalid, expected.length);
  }

  @Test
  void linksLibraryBodiesBeforeTheInertEntry() throws Exception {
    var compiler = serializedCompiler();
    String dependency = """
        module p.values;
        classical class Values {
          public record Pair(long value) {}
          public long read(Pair item) { return item.value; }
          theorem Cost proves steps(read, 8);
        }
        """;
    String root = """
        module p.root;
        import p.values;
        classical class Library {
          state long value = 42;
          public long get() { return read(new Pair(value)); }
          rev void tick() { value += 1; }
          theorem Rewind proves inverse(tick);
          theorem Cost proves steps(tick, 2);
        }
        """;
    var modules = new LinkedHashMap<String, String>();
    modules.put("Values.w", dependency);
    modules.put("Library.w", root);
    var reference = new WheelerCompiler().compileLibraryModuleFiles(modules, "p.root");
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var program = compare(compiler, reference, BootstrapCompilerInput.library(files, 1));
    assertEquals(3, program.entryFunctionId());
    assertEquals("$library", program.function(3).name());

    var machine = new VirtualMachine(program);
    var initial = machine.snapshot();
    machine.run();
    assertEquals(MachineStatus.HALTED, machine.status());
    assertEquals(42, machine.global("value"));
    assertEquals(1, machine.historySize());
    machine.rewindOne();
    assertEquals(initial, machine.snapshot());
    machine.run();
    assertEquals(MachineStatus.HALTED, machine.status());

    assertRejected(compiler, BootstrapCompilerInput.sources(files, 1), 4096);
    for (String bad : List.of(root.replace("2);", "1);"),
        root.replace("public long get()", "entry void main() {} public long get()"),
        root.replace("read(new Pair(value))", "read(value)"))) {
      var invalid = List.of(files.getFirst(), bad.getBytes(UTF_8));
      assertRejected(compiler, BootstrapCompilerInput.library(invalid, 1), 4096);
    }
  }

  @Test
  void linksABodyFreeLibraryRootAfterThePhysicalBinaryReaders() throws Exception {
    var modules = new LinkedHashMap<String, String>();
    modules.put("Library.w", """
        module p.lib;
        import wheeler.core.encoding.binary;
        classical class Library {}
        """);
    CoreSources.addBinaryClosure(modules);
    var reference = new WheelerCompiler().compileLibraryModuleFiles(modules, "p.lib");
    var files = modules.values().stream().map(text -> text.getBytes(UTF_8)).toList();
    var program = compare(serializedCompiler(), reference, BootstrapCompilerInput.library(files, 0));
    assertEquals("$library", program.function(program.entryFunctionId()).name());
  }

  @Test
  void acceptsEmptyAndFullLibraryCallableWindows() throws Exception {
    var compiler = serializedCompiler();
    var methods = new StringBuilder();
    for (int i = 0; i < 63; i++) {
      methods.append("long f").append(i).append("() { return ").append(i).append("; }");
    }

    String header = "module p.lib; classical class Library { ";
    for (String members : List.of("", "public record Pair(long a, long b) {}",
        "state long x = -1;", methods.toString())) {
      String source = header + members + " }";
      var reference = new WheelerCompiler().compileLibraryModuleFiles(
          java.util.Map.of("Library.w", source), "p.lib");
      var frame = BootstrapCompilerInput.library(List.of(source.getBytes(UTF_8)), 0);
      var program = compare(compiler, reference, frame);
      assertEquals("$library", program.function(program.entryFunctionId()).name());
    }

    for (String bad : List.of("classical class Bare {}", header + "entry void main() {} }",
        header + "theorem Cost proves steps(main, 1); }",
        header + methods + "long extra() { return 0; } }")) {
      assertRejected(compiler, BootstrapCompilerInput.library(List.of(bad.getBytes(UTF_8)), 0), 8192);
    }
  }

  @Test
  void chargesTheLibraryHaltToTheRootInstructionLimit() throws Exception {
    var compiler = serializedCompiler();
    var source = new StringBuilder("module p.lib; classical class Library {");

    // Each writer uses four instructions per byte plus one for its frame.
    // Leave the last instruction for the entry.
    for (int i = 0; i < 16; i++) {
      source.append("void fill").append(i).append("(borrow mut bytes output) {")
          .append("writeAscii(output, 0, \"").append("x".repeat(i == 15 ? 59 : 64)).append("\");");
      if (i == 15) {
        source.append("checkpoint();".repeat(3));
      }
      source.append('}');
    }

    String full = source + "}";
    var reference = new WheelerCompiler().compileLibraryModuleFiles(
        java.util.Map.of("Library.w", full), "p.lib");
    assertEquals(4096, reference.functions().stream().mapToInt(f -> f.forward().size()).sum());
    compare(compiler, reference, BootstrapCompilerInput.library(List.of(full.getBytes(UTF_8)), 0));

    String excess = full.replaceFirst("checkpoint", "checkpoint();checkpoint");
    var frame = BootstrapCompilerInput.library(List.of(excess.getBytes(UTF_8)), 0);
    assertRejected(compiler, frame, 131_072);
  }

  @Test
  void rejectsBadHeadersInvalidUtf8AndExtraBytesBeforePublication() throws Exception {
    var compiler = serializedCompiler();
    byte[] input = BootstrapCompilerInput.sources(List.of(MAIN.getBytes(UTF_8)), 0);
    for (int size : new int[] {4, 5, 6, 9, 10, input.length - 1, input.length + 1}) {
      assertRejected(compiler, Arrays.copyOf(input, size), 4096);
    }
    for (int size : new int[] {-1, 0, Integer.MIN_VALUE, Integer.MAX_VALUE}) {
      assertRejected(compiler, length(input.clone(), size), 4096);
    }
    for (int count : new int[] {0, 9, 255}) {
      byte[] bad = input.clone();
      bad[4] = (byte) count;
      assertRejected(compiler, bad, 4096);
    }

    byte[] badRoot = input.clone();
    badRoot[5] = 1;
    assertRejected(compiler, badRoot, 4096);
    assertRejected(compiler, BootstrapCompilerInput.sources(
        List.of(new byte[] {(byte) 0xc2}, new byte[] {(byte) 0x80}), 0), 4096);
    assertRejected(compiler, BootstrapCompilerInput.sources(
        List.of(MAIN.getBytes(UTF_8), MAIN.getBytes(UTF_8)), 0), 4096);
  }

  private static byte[] length(byte[] input, int length) {
    return ByteBuffer.wrap(input).order(ByteOrder.LITTLE_ENDIAN).putInt(6, length).array();
  }

  static Program compare(Program compiler, Program reference, byte[] input) throws Exception {
    byte[] expected = new BytecodeWriter().write(reference);
    assertRejected(compiler, input, expected.length - 1);

    var machine = VirtualMachine.withBinaryInput(compiler, input, expected.length);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertEquals(1, machine.global("verification"));
    assertArrayEquals(expected, machine.hostOutput());
    return new BytecodeReader().read(machine.hostOutput());
  }
}
