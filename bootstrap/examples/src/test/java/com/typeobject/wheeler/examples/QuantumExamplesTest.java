package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.proof.ProofRule;
import com.typeobject.wheeler.core.quantum.Gate;
import com.typeobject.wheeler.core.quantum.GateOperation;
import com.typeobject.wheeler.runtime.ExecutionResult;
import com.typeobject.wheeler.runtime.WheelerRuntime;
import com.typeobject.wheeler.runtime.hybrid.HybridRun;
import com.typeobject.wheeler.runtime.hybrid.HybridRunException;
import com.typeobject.wheeler.runtime.hybrid.HybridRunStore;
import com.typeobject.wheeler.runtime.hybrid.RunStatus;
import com.typeobject.wheeler.runtime.hybrid.TransactionPhase;
import com.typeobject.wheeler.runtime.quantum.DynamicCircuitResult;
import com.typeobject.wheeler.runtime.quantum.DynamicStateVectorSimulator;
import com.typeobject.wheeler.runtime.quantum.DynamicStateVectorTarget;
import com.typeobject.wheeler.runtime.quantum.StateVectorTarget;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Map;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

/** Conformance tests for the executable quantum and hybrid Wheeler examples. */
class QuantumExamplesTest {
  @ParameterizedTest
  @MethodSource("examples")
  void checkedInQuantumExamplesRoundTripAndRun(String file, Map<String, Long> expected)
      throws Exception {
    WheelerCompiler compiler = new WheelerCompiler();
    byte[] first = compiler.compileToBytecode(
        Files.readString(Path.of("src/main/wheeler/quantum", file)));
    Program decoded = new BytecodeReader().read(first);
    byte[] second = new BytecodeWriter().write(decoded);

    ExecutionResult result = new WheelerRuntime().execute(decoded, new StateVectorTarget());

    assertArrayEquals(first, second);
    if (file.equals("QFT.w")) {
      assertEquals(
          java.util.List.of(
              GateOperation.of(Gate.H, 2),
              new GateOperation(Gate.CPHASE, java.util.List.of(1, 2), Math.PI / 2),
              new GateOperation(Gate.CPHASE, java.util.List.of(0, 2), Math.PI / 4),
              GateOperation.of(Gate.H, 1),
              new GateOperation(Gate.CPHASE, java.util.List.of(0, 1), Math.PI / 2),
              GateOperation.of(Gate.H, 0),
              GateOperation.of(Gate.SWAP, 0, 2)),
          decoded.quantumCircuits().getFirst().operations());
    }
    if (file.equals("QFT.w") || file.equals("GroverSearch.w")
        || file.equals("QuantumWalk.w") || file.equals("algorithms/StaticPhaseEstimation.w")
        || file.equals("algorithms/AmplitudeEstimation.w")
        || file.equals("algorithms/VqeHydrogen.w")
        || file.equals("algorithms/QaoaMaxCut.w")
        || file.equals("algorithms/QuantumKernelClassifier.w")
        || file.equals("algorithms/ParameterShift.w")) {
      assertEquals(ProofRule.GENERATED_ADJOINT, decoded.proofCertificates().getFirst().rule());
    }
    if (file.equals("algorithms/AmplitudeEstimation.w")) {
      assertEquals(2, decoded.proofCertificates().size());
    } else if (file.equals("algorithms/ParameterShift.w")) {
      assertEquals(2, decoded.proofCertificates().size());
    } else if (file.equals("QuantumCompiler.w")) {
      assertEquals(ProofRule.CIRCUIT_EQUIVALENCE, decoded.proofCertificates().getFirst().rule());
    }
    expected.forEach((global, value) -> assertEquals(value, result.globals().get(global), global));
  }

  @Test
  void checkedInDynamicTeleportationRoundTripsAndRunsWithoutHostSplit() throws Exception {
    byte[] artifact = new WheelerCompiler().compileToBytecode(
        Path.of("src/main/wheeler/quantum/DynamicTeleportation.w"));
    Program program = new BytecodeReader().read(artifact);
    assertArrayEquals(artifact, new BytecodeWriter().write(program));

    var circuit = program.quantumCircuits().getFirst();
    DynamicCircuitResult result = new DynamicStateVectorSimulator()
        .execute(program, circuit, 0);

    assertEquals(1, (result.basisState() >> 2) & 1);
    assertEquals(2, result.resultSlots().size());

    ExecutionResult executed = new WheelerRuntime().execute(
        program, new DynamicStateVectorTarget());
    assertEquals(1, (executed.globals().get("measured") >> 2) & 1);
    assertEquals(1, executed.quantumJobs().size());
  }

  @Test
  void adaptivePhaseEstimateCorrectsAndResetsInsideTheTarget() throws Exception {
    byte[] artifact = new WheelerCompiler().compileToBytecode(
        Path.of("src/main/wheeler/quantum/algorithms/AdaptivePhaseEstimation.w"));
    Program program = new BytecodeReader().read(artifact);
    assertArrayEquals(artifact, new BytecodeWriter().write(program));

    DynamicCircuitResult result = new DynamicStateVectorSimulator()
        .execute(program, program.quantumCircuits().getFirst(), 0);
    assertEquals(2, result.resultSlots().size());
    assertTrue(result.resultSlots().get(0));
    assertFalse(result.resultSlots().get(1));
    assertEquals(0, result.basisState());

    ExecutionResult executed = new WheelerRuntime().execute(
        program, new DynamicStateVectorTarget());
    assertEquals(0, executed.globals().get("measured"));
    assertEquals(1, executed.quantumJobs().size());
  }

  @Test
  void restoresAndReplaysPreparationInsideADynamicRegion() throws Exception {
    Program program = new WheelerCompiler().compile(
        Path.of("src/main/wheeler/quantum/algorithms/AdaptivePhaseEstimation.w"));
    var target = new DynamicStateVectorTarget();
    var run = HybridRun.start(program, target);
    assertEquals(RunStatus.WAITING, run.advance());

    var store = new HybridRunStore();
    var saved = store.decode(store.encode(run.snapshot()));
    var restored = HybridRun.restore(program, target, saved);
    var result = restored.runToCompletion(Duration.ofSeconds(1));
    assertEquals(java.util.List.of(saved.continuation().pendingJobId()), result.quantumJobs());
    assertEquals(java.util.List.of(0L), result.measurements());

    var replayed = HybridRun.replay(program, restored.snapshot());
    assertEquals(result.globals(), replayed.globals());
    assertEquals(result.measurements(), replayed.measurements());
    assertEquals(result.quantumJobs(), replayed.quantumJobs());
    assertEquals(result.workflowSteps(), replayed.workflowSteps());
  }

  @Test
  void rejectsAnUnpreparedStaticApplication() {
    Program program = new WheelerCompiler().compile("""
        quantum class Unprepared {
          qreg q = new qreg(1);
          unitary void flip() { X(q[0]); }
          entry void main() { flip(); }
        }
        """);
    var run = HybridRun.start(program, new StateVectorTarget());
    assertThrows(HybridRunException.class, run::advance);
  }

  @Test
  void optimizerLifecycleCoversRecoveryReplayRetryCancellationAndCommit() throws Exception {
    Program program = new WheelerCompiler().compile(
        Path.of("src/main/wheeler/quantum/QuantumOptimizer.w"));
    StateVectorTarget target = new StateVectorTarget();
    HybridRun original = HybridRun.start(program, target);
    original.beginTransaction();
    assertEquals(RunStatus.WAITING, original.advance());
    byte[] encoded = new HybridRunStore().encode(original.snapshot());
    HybridRun restored = HybridRun.restore(
        program, target, new HybridRunStore().decode(encoded));

    ExecutionResult recorded = restored.runToCompletion(Duration.ofSeconds(1));
    assertEquals(TransactionPhase.COMMITTED, restored.transactionPhase());
    assertThrows(HybridRunException.class, restored::abortTransaction);
    ExecutionResult replayed = HybridRun.replay(program, restored.snapshot());
    assertEquals(recorded.globals(), replayed.globals());
    assertEquals(recorded.measurements(), replayed.measurements());

    HybridRun retried = HybridRun.start(program, new StateVectorTarget());
    assertEquals(RunStatus.WAITING, retried.advance());
    String firstBranch = retried.activeBranch();
    retried.retry();
    assertNotEquals(firstBranch, retried.activeBranch());
    retried.runToCompletion(Duration.ofSeconds(1));
    assertEquals(RunStatus.COMPLETED, retried.status());

    HybridRun cancelled = HybridRun.start(program, new StateVectorTarget());
    assertEquals(RunStatus.WAITING, cancelled.advance());
    assertFalse(cancelled.cancel());
    assertEquals(RunStatus.CANCELLED, cancelled.status());
    assertThrows(
        HybridRunException.class,
        () -> cancelled.resume(Duration.ofSeconds(1)));
  }

  static Stream<Arguments> examples() {
    return Stream.of(
        Arguments.of("QFT.w", Map.of("measured", 5L)),
        Arguments.of("QFTProof.w", Map.of("measured", 2L)),
        Arguments.of("CoherentOracle.w", Map.of("value", 0L, "measured", 0L)),
        Arguments.of("GroverSearch.w", Map.of("measured", 3L)),
        Arguments.of("QuantumOptimizer.w", Map.of("sample", 1L, "bestCost", 1L, "accepted", 1L)),
        Arguments.of("QuantumNeuralNetwork.w", Map.of("activation", 1L, "measured", 0L)),
        Arguments.of("QuantumCompiler.w", Map.of("sourceResult", 1L, "normalizedResult", 1L)),
        Arguments.of("QuantumWalk.w", Map.of("measured", 0L)),
        Arguments.of("SurfaceCode.w", Map.of("measured", 0L)),
        Arguments.of(
            "algorithms/DelegatedComputation.w",
            Map.of(
                "protocol", 1L,
                "threatModel", 1L,
                "secret", 1L,
                "clientMask", 0L,
                "blindedInput", 1L,
                "blindedOutput", 0L,
                "verifiedOutput", 0L,
                "verified", 1L,
                "generalPrivacyClaim", 0L)),
        Arguments.of(
            "algorithms/DistributedBell.w",
            Map.of(
                "requestedCycle", 10L,
                "deadlineCycle", 20L,
                "heraldCycle", 19L,
                "sessionState", 1L,
                "localDiscarded", 1L,
                "remoteDestroyed", 0L)),
        Arguments.of("algorithms/StaticPhaseEstimation.w", Map.of("measured", 7L)),
        Arguments.of(
            "algorithms/LogicalMagicPlanning.w",
            Map.of(
                "logicalQubits", 3L,
                "layers", 4L,
                "cliffordGates", 4L,
                "tGates", 5L,
                "measurements", 3L,
                "tDepth", 2L,
                "magicStates", 5L,
                "factoryBatches", 2L,
                "targetCycles", 28L)),
        Arguments.of(
            "algorithms/AmplitudeEstimation.w",
            Map.of("measured", 3L, "circuitApplications", 4L, "plannedShots", 4_096L)),
        Arguments.of(
            "algorithms/VqeHydrogen.w",
            Map.of(
                "measured", 1L,
                "selectedEnergyMilli", -1_000L,
                "batchApplications", 2L,
                "plannedShots", 4_096L)),
        Arguments.of(
            "algorithms/QaoaMaxCut.w",
            Map.of("vertices", 2L, "edges", 1L, "layers", 1L, "plannedDepth", 5L)),
        Arguments.of(
            "algorithms/QuantumKernelClassifier.w",
            Map.of(
                "measured", 0L,
                "trainingRows", 2L,
                "kernelEntries", 4L,
                "acceptedLabel", 1L)),
        Arguments.of(
            "algorithms/ParameterShift.w",
            Map.of(
                "measured", 0L,
                "shiftedApplications", 2L,
                "exactGradientMilli", -1_000L)),
        Arguments.of(
            "workflows/CalibrationCompiler.w",
            Map.of(
                "requiredEpoch", 7L,
                "measuredEpoch", 7L,
                "staleMeasuredEpoch", 6L,
                "requestedGateKinds", 2L,
                "samplesPerGate", 128L,
                "compiled", 1L,
                "acceptedOlderEpoch", 0L,
                "durationCycles", 7L,
                "unionErrorBound", 40L)));
  }
}
