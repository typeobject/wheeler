package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static com.typeobject.wheeler.examples.NativeCompilerSourceFrameExampleTest.compare;
import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.CompilerException;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeException;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ProgramKind;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/** Compare complete artifacts before the runtime can observe a workflow. */
class NativeCircuitCompilationExampleTest {
  private static Program compiler;

  @BeforeAll
  static void loadCompiler() throws Exception {
    compiler = serializedCompiler();
  }

  private static byte[] frame(String source) {
    return BootstrapCompilerInput.sources(List.of(source.getBytes(UTF_8)), 0);
  }

  private static void reject(String source) {
    assertThrows(CompilerException.class, () -> new WheelerCompiler().compile(source), source);
    assertRejected(compiler, frame(source), 32768);
  }

  private static void rejectAtVerification(String source) {
    assertThrows(BytecodeException.class, () -> new WheelerCompiler().compile(source), source);
    assertRejected(compiler, frame(source), 32768);
  }

  @Test
  void compilesAllPhysicalCircuitsAndWorkflows() throws Exception {
    int quantum = 0;
    int hybrid = 0;
    try (var files = Files.walk(Path.of("src/main/wheeler/quantum"))) {
      for (var path : files.filter(p -> p.toString().endsWith(".w")).sorted().toList()) {
        String source = Files.readString(path);
        Program reference = new WheelerCompiler().compile(source);
        if (reference.kind() == ProgramKind.CLASSICAL) {
          continue;
        }

        Program result = compare(compiler, reference, frame(source));
        if (result.kind() == ProgramKind.QUANTUM) {
          quantum++;
        } else {
          hybrid++;
        }
      }
    }

    assertEquals(14, quantum);
    assertEquals(3, hybrid);
  }

  private static String phases(String... angles) {
    StringBuilder source = new StringBuilder("""
        quantum class Angles {
          qreg q = new qreg(1);
          entry void main() { turn(); }
          unitary void turn() {
        """);
    for (String angle : angles) {
      source.append("Phase(q[0], ").append(angle).append(");\n");
    }

    return source.append("} }").toString();
  }

  @Test
  void roundsPhaseLiteralsOnceIncludingHalfwayCasesAndSignedZero() throws Exception {
    // At one, a half ulp is 2^-53. The first tie rounds down and the
    // second rounds up. A digit beyond the conversion window breaks a tie.
    String halfway = "1.00000000000000011102230246251565404236316680908203125";
    String source = phases("- 0", "-0.0", "0.1", "9007199254740993", halfway,
        "1.00000000000000033306690738754696212708950042724609375",
        halfway + "0".repeat(1100) + "1", "1.e+3d", "0x1.8P2", "0Xf.p3F",
        "5e-324", "-1e-99999", "2.2250738585072014e-308", "1.7976931348623157e308");
    compare(compiler, new WheelerCompiler().compile(source), frame(source));

    String padded = phases("0".repeat(64) + "1", "0".repeat(120) + "5e-324",
        "0x0." + "0".repeat(270) + "1p3");
    compare(compiler, new WheelerCompiler().compile(padded), frame(padded));

    String maximum = phases("1." + "0".repeat(4094));
    compare(compiler, new WheelerCompiler().compile(maximum), frame(maximum));
    reject(phases("1." + "0".repeat(4095)));
  }

  @Test
  void rejectsFragmentedMalformedAndInfiniteAngles() {
    for (String invalid : List.of("1e309", "1.7976931348623159e308", "1.2.3", "1e+",
        "1 .25", "1. /* gap */ 25", "0x1", "1_0", ".5", "-", "0x1p-1", "0x1p+1")) {
      reject(phases(invalid));
    }
  }

  @Test
  void keepsAll64DigitsAfterTheIntegerRadixPrefix() throws Exception {
    String minimum = "-0b1" + "0".repeat(63);
    String source = "classical class Numbers { entry void main() { assert("
        + minimum + " == -9223372036854775808); } }";
    compare(compiler, new WheelerCompiler().compile(source), frame(source));

    String quantum = "quantum class Numbers { qreg q = new qreg(1);"
        + " entry void main() { prepare(q, 0b" + "0".repeat(63) + "1); } }";
    compare(compiler, new WheelerCompiler().compile(quantum), frame(quantum));
    reject(quantum.replace("0b", "0b1"));
  }

  @Test
  void checksPreparationMeasurementResetAndFeedbackInSourceOrder() throws Exception {
    String source = """
        hybrid class Feedback {
          qreg q = new qreg(2);
          dynamic void run() {
            prepare(q, 0b11);
            measure(q[0], 2147483647);
            reset(q[0]);
            applyIf(2147483647, false, x, q[0]);
            measure(q[0], 0);
            applyIf(0, true, Z, q[1]);
          }
          entry void main() { run(); commit(); }
        }
        """;
    compare(compiler, new WheelerCompiler().compile(source), frame(source));
    reject(source.replace("2147483647", "2147483648"));
    rejectAtVerification(source.replace("0b11", "4"));

    reject(source.replace("reset(q[0]);", ""));
    reject(source.replace("measure(q[0], 0)", "measure(q[0], 2147483647)"));
    reject(source.replace("applyIf(0,", "applyIf(1,"));
    reject(source.replace("true, Z", "true, H"));
    reject(source.replace("commit();", "checkpoint();"));
  }

  @Test
  void acceptsARegisterOnlyAtAnExecutableWorkflowRoot() throws Exception {
    String source = """
        quantum class Register {
          qreg q = new qreg(62);
          state long result = 0;
          entry void main() {
            prepare(q, 4611686018427387903);
            result = measure(q);
          }
        }
        """;
    compare(compiler, new WheelerCompiler().compile(source), frame(source));
    reject(source.replace("quantum", "classical"));
    reject(source.replace("qreg(62)", "qreg(0)"));
    reject(source.replace("measure(q)", "measure(other)"));
    assertRejected(compiler, BootstrapCompilerInput.library(
        List.of(source.substring(0, source.indexOf("entry")).concat("}").getBytes(UTF_8)), 0), 4096);
  }

  @Test
  void expandsRepeatedCallsAndChecksTheCombinedProofLimit() throws Exception {
    String source = """
        hybrid class Calls {
          qreg q = new qreg(1);
          unitary void q() { X(q[0]); }
          unitary void twice() { q(); H(q[0]); q(); }
          entry void main() { twice(); reverse twice(); }
          theorem Cost proves steps(main, 1);
        """;
    StringBuilder claims = new StringBuilder(source);
    for (int index = 0; index < 63; index++) {
      claims.append("theorem P").append(index).append(" proves adjoint(q);\n");
    }

    String full = claims + "}";
    compare(compiler, new WheelerCompiler().compile(full), frame(full));
    assertRejected(compiler, frame(claims + "theorem Extra proves adjoint(q); }"), 32768);
    reject(full.replace("X(q[0]);", "twice(); X(q[0]);"));
    reject(full.replace("H(q[0]);", ""));
    rejectAtVerification(full.replace("X(q[0]);", "CNOT(q[0], q[0]);"));
  }

  @Test
  void keepsRegisterCircuitFunctionAndProofIdsSeparate() throws Exception {
    String source = """
        hybrid class Names {
          theorem Equal proves equivalent(pair, inline);
          theorem Back proves inverse(flip);
          theorem Forward proves adjoint(single);
          theorem Cost proves steps(main, 1);
          qreg q = new qreg(1);
          qreg other = new qreg(WIDTH + 1);
          const long WIDTH = 1;
          state long value = 0;
          unitary void pair() { single(); cZ(other[0], other[1]); }
          entry void main() {
            prepare(other, 1);
            pair();
            flip();
            reverse { flip(); pair(); }
            value = measure(other);
            assert(value == 1);
          }
          unitary void single() { x(other[1]); }
          unitary void inline() { X(other[1]); CZ(other[0], other[1]); }
          rev void flip() { value ^= 1; }
        }
        """;
    compare(compiler, new WheelerCompiler().compile(source), frame(source));

    reject(source.replace("single();", "pair();"));
    reject(source.replace("single();", "unknown();"));
    reject(source.replace("x(other[1])", "x(q[0])"));
    reject(source.replace("other[0], other[1]", "other[0], q[0]"));
    reject(source.replace("theorem Equal", "theorem Back"));
    reject(source.replace("equivalent(pair, inline)", "equivalent(pair, single)"));
    reject(source.replace("adjoint(single)", "adjoint(flip)"));
    reject(source.replace("qreg q =", "qreg other ="));
    reject(source.replace("qreg(1)", "qreg(63)"));
  }
}
