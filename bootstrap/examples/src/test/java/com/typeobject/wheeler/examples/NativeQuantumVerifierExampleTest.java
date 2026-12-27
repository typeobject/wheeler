package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/** Checks the final artifact independently of the source compiler. */
class NativeQuantumVerifierExampleTest {
  private static Program verifier;

  @BeforeAll
  static void compileVerifier() throws Exception {
    var modules = new LinkedHashMap<>(CompilerSources.moduleClosure("wheeler.compiler.verifier"));
    CoreSources.addBinaryClosure(modules);
    modules.put("Check.w", """
        module examples.check;
        import wheeler.compiler.verifier;
        classical class Check {
          state long linked = 0;
          state long interpreted = 0;
          entry void main(borrow byteview input) {
            linked = verifyLinkedArtifact(input, bufferLength(input));
            interpreted = verifyArtifact(input, bufferLength(input));
          }
        }
        """);
    verifier = new WheelerCompiler().compileModuleFiles(modules, "examples.check");
  }

  @Test
  void admitsEveryPhysicalWorkflowOnlyForLinkedPublication() throws Exception {
    int count = 0;
    var compiler = new WheelerCompiler();
    try (var paths = Files.walk(Path.of("src/main/wheeler/quantum"))) {
      for (var path : paths.filter(p -> p.toString().endsWith(".w")).sorted().toList()) {
        var program = compiler.compile(Files.readString(path));
        if (program.kind() != ProgramKind.CLASSICAL) {
          verify(new BytecodeWriter().write(program), 1, path.toString());
          count++;
        }
      }
    }

    assertEquals(17, count);
  }

  @Test
  void checksRegisterAndOperationExtentsBeforeReadingFields() throws Exception {
    byte[] bytes = artifact("""
        quantum class Limits {
          qreg wide = new qreg(62);
          unitary void pair() { CPhase(wide[0], wide[61], -0.25); }
          entry void main() { prepare(wide, 4611686018427387903); pair(); }
        }
        """);
    int start = section(bytes, 7);
    int gate = start + 36;
    int workflow = section(bytes, 6);
    rejectInt(bytes, 40 + 6 * 32, 8);
    rejectInt(bytes, section(bytes, 0) + 12, 0);
    rejectInt(bytes, section(bytes, 0) + 12, 3);
    rejectInt(bytes, start, -1);
    rejectInt(bytes, start + 4, 1);
    rejectInt(bytes, start + 8, Integer.MAX_VALUE);
    rejectInt(bytes, start + 12, 0);
    rejectInt(bytes, start + 12, 63);
    rejectInt(bytes, start + 16, 0);
    rejectInt(bytes, start + 20, 1);
    rejectInt(bytes, start + 28, 1);
    rejectInt(bytes, start + 32, 2);
    rejectInt(bytes, gate, 99);
    rejectInt(bytes, gate + 4, -1);
    rejectInt(bytes, gate + 4, 3);
    rejectLong(bytes, gate + 8, 8);
    rejectLong(bytes, gate + 16, 61);
    rejectLong(bytes, gate + 24, 62);
    rejectLong(bytes, gate + 32, Double.doubleToRawLongBits(Double.NaN));
    rejectLong(bytes, gate + 32, Double.doubleToRawLongBits(Double.NEGATIVE_INFINITY));

    rejectInt(bytes, workflow, 2);
    rejectInt(bytes, workflow + 8, 1);
    rejectLong(bytes, workflow + 12, -1);
    rejectLong(bytes, workflow + 20, 1L << 62);
    rejectInt(bytes, workflow + 36, 8);
    rejectLong(bytes, workflow + 44, 1);
    rejectInt(bytes, workflow + 68, 7);
    rejectLong(bytes, workflow + 92, 1);
  }

  @Test
  void checksTheNameBytesBeforeTrustingDistinctIds() {
    byte[] bytes = artifact("""
        quantum class Names {
          qreg a = new qreg(2);
          qreg b = new qreg(2);
          unitary void flip() { X(a[1]); }
          unitary void swap() { Swap(b[0], b[1]); }
          entry void main() { flip(); swap(); }
        }
        """);
    int quantum = section(bytes, 7);
    int first = quantum + 32;
    int second = first + 40;
    rejectInt(bytes, quantum + 20, data(bytes).getInt(quantum + 8));
    rejectInt(bytes, second + 4, data(bytes).getInt(first + 4));

    int strings = section(bytes, 1);
    int a = strings + 4 + 4 + "Names".length();
    assertEquals('a', bytes[a + 4]);
    rejectInt(bytes, strings, 16_385);
    rejectInt(bytes, a, Integer.MAX_VALUE);
    verify(data(bytes.clone()).put(a + 4, (byte) 'b').array(), 0, "duplicate register text");
  }

  @Test
  void requiresPreparationFreshSlotsAndResetBeforeReuse() throws Exception {
    byte[] bytes = artifact("""
        quantum class Feedback {
          qreg q = new qreg(2);
          dynamic void run() {
            prepare(q, 3);
            measure(q[0], 2147483647);
            reset(q[0]);
            applyIf(2147483647, false, X, q[0]);
            measure(q[0], 2);
          }
          entry void main() { run(); }
        }
        """);
    int prepare = section(bytes, 7) + 36;
    int reset = prepare + 40;
    int apply = reset + 16;
    rejectInt(bytes, prepare, 6);
    rejectLong(bytes, prepare + 8, 4);
    rejectLong(bytes, prepare + 32, 1L << 31);
    rejectInt(bytes, reset, 4);
    rejectLong(bytes, reset + 8, 1);
    rejectLong(bytes, apply + 8, 2);
    rejectLong(bytes, apply + 16, 2);
    rejectLong(bytes, apply + 24, 3);
    rejectLong(bytes, apply + 56, Integer.MAX_VALUE);
  }

  @Test
  void checksLiftedCallsAndMixedProofSubjects() throws Exception {
    byte[] bytes = artifact("""
        hybrid class Claims {
          state long value = 0;
          qreg q = new qreg(2);
          coherent rev void flip() { value ^= 1; }
          unitary void a() { q.apply(flip); Phase(q[0], 0.25); H(q[0]); H(q[0]); Phase(q[0], -0.25); }
          unitary void b() { q.apply(flip); }
          theorem Match proves equivalent(a, b);
          theorem Undo proves inverse(flip);
          theorem Restore proves adjoint(b);
          entry void main() { a(); reverse b(); reverse flip(); }
        }
        """);
    int proof = section(bytes, 8) + 4;
    int lift = section(bytes, 7) + 36;
    rejectInt(bytes, section(bytes, 4) + 12, 1);
    rejectLong(bytes, lift + 8, 1);
    rejectLong(bytes, lift + 16, 2);
    rejectLong(bytes, lift + 16, 1);
    rejectLong(bytes, lift + 48, Double.doubleToRawLongBits(0.5));
    rejectInt(bytes, proof + 12, 1);
    rejectLong(bytes, proof + 40, 2);
    rejectInt(bytes, proof + 60, 2);
    rejectLong(bytes, proof + 64, 0);
    rejectInt(bytes, proof + 52, data(bytes).getInt(proof + 4));
    rejectLong(bytes, section(bytes, 6) + 76, 1);
  }

  @Test
  void checksCircuitSubjectsBeyondTheLastFunctionAndRejectsDynamicClaims() {
    byte[] bytes = artifact("""
        quantum class Proofs {
          qreg q = new qreg(1);
          dynamic void observe() { prepare(q, 0); measure(q[0], 0); }
          unitary void first() { Z(q[0]); }
          unitary void second() { Z(q[0]); }
          theorem Same proves equivalent(first, second);
          theorem Restore proves adjoint(second);
          entry void main() { observe(); }
        }
        """);
    int proof = section(bytes, 8) + 4;
    rejectInt(bytes, proof + 12, 0);
    rejectLong(bytes, proof + 16, 0);
    rejectLong(bytes, proof + 16, Long.MAX_VALUE);
    rejectInt(bytes, proof + 36, 0);
    rejectInt(bytes, proof + 32, 4);
  }

  @Test
  void indexesLongClassicalTablesWithoutAdmittingDuplicateClaims() {
    StringBuilder claims = new StringBuilder();
    for (int index = 0; index < 65; index++) {
      claims.append("theorem Bound").append(index).append(" proves steps(main, 1);\n");
    }

    byte[] bytes = new WheelerCompiler().compileToBytecode(
        "classical class Many { entry void main() {} " + claims + " }");
    var machine = VirtualMachine.withBinaryInput(verifier, bytes);
    var initial = machine.snapshot();
    machine.run();
    assertEquals(1, machine.global("linked"));
    assertEquals(1, machine.global("interpreted"));
    while (machine.historySize() > 0) machine.rewindOne();
    assertEquals(initial, machine.snapshot());

    int name = section(bytes, 6) + 8;
    rejectInt(bytes, name + 64 * 24, data(bytes).getInt(name));
  }

  private static byte[] artifact(String source) {
    byte[] bytes = new WheelerCompiler().compileToBytecode(source);
    verify(bytes, 1, source);
    return bytes;
  }

  private static void verify(byte[] bytes, int expected, String message) {
    var machine = VirtualMachine.withBinaryInput(verifier, bytes);
    machine.run();
    assertEquals(expected, machine.global("linked"), message);
    assertEquals(0, machine.global("interpreted"), message);
  }

  private static ByteBuffer data(byte[] bytes) {
    return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
  }

  private static int section(byte[] bytes, int index) {
    return Math.toIntExact(data(bytes).getLong(40 + index * 32 + 8));
  }

  private static void rejectInt(byte[] bytes, int offset, int value) {
    verify(data(bytes.clone()).putInt(offset, value).array(), 0, "field at " + offset);
  }

  private static void rejectLong(byte[] bytes, int offset, long value) {
    verify(data(bytes.clone()).putLong(offset, value).array(), 0, "operand at " + offset);
  }
}
