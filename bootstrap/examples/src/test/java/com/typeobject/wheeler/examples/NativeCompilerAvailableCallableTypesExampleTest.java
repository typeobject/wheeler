package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for partial primitive callable-type materialization. */
final class NativeCompilerAvailableCallableTypesExampleTest {
  @Test
  void freezesPrimitiveSignaturesBesideNominalSignatures() throws Exception {
    byte[] source = "longPairlongMystery".getBytes(StandardCharsets.US_ASCII);
    VirtualMachine machine = VirtualMachine.withBinaryInput(program(false), source, 1);

    machine.run();

    assertEquals(3, machine.global("callableCount"));
    assertEquals(1, machine.global("validCount"));
    assertEquals(1, machine.global("firstResultType"));
    assertEquals(1, machine.global("firstParameterType"));
    assertEquals(1, machine.global("firstPrimitive"));
    assertEquals(0, machine.global("secondPrimitive"));
    assertEquals(0, machine.global("thirdPrimitive"));
  }

  @Test
  void rejectsInvalidRangesBeforeTypeProductPublication() throws Exception {
    byte[] source = "longPairlongMystery".getBytes(StandardCharsets.US_ASCII);
    VirtualMachine machine = VirtualMachine.withBinaryInput(program(true), source, 1);

    assertThrows(VmTrap.class, machine::run);

    assertEquals(-1, machine.global("firstResultType"));
    assertEquals(0, machine.global("firstPrimitive"));
  }

  @Test
  void rejectsPrimitiveLookupsOutsideTheSourceLoan() throws Exception {
    var machine = run("longPairlongMystery", """
        firstResultType = sourcePrimitiveType(source, 9223372036854775807, 4);
        firstParameterType = sourcePrimitiveType(source, -1, 4);
        secondPrimitive = sourcePrimitiveType(source, 16, 4);
        thirdPrimitive = sourcePrimitiveType(source, 8, 4);
        """);
    assertEquals(-1, machine.global("firstResultType"));
    assertEquals(-1, machine.global("firstParameterType"));
    assertEquals(-1, machine.global("secondPrimitive"));
    assertEquals(1, machine.global("thirdPrimitive"));
  }

  @Test
  void publishesVoidResultsAndLeavesIncompleteSignaturesUntouched() throws Exception {
    var machine = run("voidPairlongMystery", """
        set(resultTypes, 1, 93);
        set(parameterTypes, 1, 94);
        set(primitiveCallables, 1, 95);
        %s
        secondResultType = resultTypes[1];
        secondParameterType = parameterTypes[1];
        """.formatted(AVAILABLE));
    assertEquals(1, machine.global("validCount"));
    assertEquals(0, machine.global("firstResultType"));
    assertEquals(1, machine.global("firstPrimitive"));
    assertEquals(93, machine.global("secondResultType"));
    assertEquals(94, machine.global("secondParameterType"));
    assertEquals(95, machine.global("secondPrimitive"));
  }

  @Test
  void checksEveryTypeAndParameterWindowBeforeStrictPublication() throws Exception {
    String strict = """
        set(resultTypes, 0, 89);
        set(parameterTypes, 0, 90);
        %s
        CallableTypeProductPlan plan = materializePrimitiveCallableTypes(
          source, 3, 2, resultStarts, resultLengths, firstParameters, parameterCounts,
          parameterStarts, parameterLengths, parameterModes, resultTypes, parameterTypes
        );
        if (plan.valid) {
          validCount = 1;
        }
        firstResultType = resultTypes[0];
        firstParameterType = parameterTypes[0];
        secondParameterType = parameterTypes[1];
        """;
    var exact = run("voidDonelongboolean", strict.formatted(""));
    assertEquals(1, exact.global("validCount"));
    assertEquals(0, exact.global("firstResultType"));
    assertEquals(1, exact.global("firstParameterType"));
    assertEquals(2, exact.global("secondParameterType"));

    for (String change : new String[] {
        "set(parameterStarts, 1, 13);", "set(parameterLengths, 1, -1);",
        "set(firstParameters, 2, 9223372036854775807);", "set(parameterModes, 1, 3);",
        "set(parameterStarts, 1, 0); set(parameterLengths, 1, 4);",
        "set(resultLengths, 2, 9223372036854775807);"
    }) {
      var rejected = run("voidDonelongboolean", strict.formatted(change));
      assertEquals(0, rejected.global("validCount"), change);
      assertEquals(89, rejected.global("firstResultType"), change);
      assertEquals(90, rejected.global("firstParameterType"), change);
    }
  }

  private static VirtualMachine run(String text, String action) throws Exception {
    var source = text.getBytes(StandardCharsets.US_ASCII);
    var machine = VirtualMachine.withBinaryInput(program(action), source, 1);
    machine.run();
    return machine;
  }

  private static final String AVAILABLE = """
      AvailablePrimitiveCallableTypePlan types = materializeAvailablePrimitiveCallableTypes(
        source, 3, 2, resultStarts, resultLengths, firstParameters, parameterCounts,
        parameterStarts, parameterLengths, parameterModes, resultTypes, parameterTypes,
        primitiveCallables
      );
      callableCount = types.callableCount;
      validCount = types.validCount;
      firstResultType = resultTypes[0];
      firstParameterType = parameterTypes[0];
      firstPrimitive = primitiveCallables[0];
      secondPrimitive = primitiveCallables[1];
      thirdPrimitive = primitiveCallables[2];
      """;

  private static Program program(boolean invalid) throws Exception {
    return program((invalid ? "set(resultLengths, 2, 100);" : "") + AVAILABLE);
  }

  private static Program program(String action) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_type_products"));
    sources.put("AvailableCallableTypesExample.w", """
        module example.available_callable_types;

        import wheeler.compiler.closure.callable_type_products;

        classical class AvailableCallableTypesExample {
          state long callableCount = 0;
          state long validCount = 0;
          state long firstResultType = -1;
          state long firstParameterType = -1;
          state long firstPrimitive = 0;
          state long secondPrimitive = 0;
          state long thirdPrimitive = 0;
          state long secondResultType = 0;
          state long secondParameterType = 0;

          entry void main(borrow byteview source, borrow mut bytes output) {
            region rows = new region(/* bytes= */ 720896, /* allocations= */ 10);
            words resultStarts = allocate(rows, /* length= */ 4096);
            words resultLengths = allocate(rows, /* length= */ 4096);
            words firstParameters = allocate(rows, /* length= */ 4096);
            words parameterCounts = allocate(rows, /* length= */ 4096);
            words parameterStarts = allocate(rows, /* length= */ 16384);
            words parameterLengths = allocate(rows, /* length= */ 16384);
            words parameterModes = allocate(rows, /* length= */ 16384);
            words resultTypes = allocate(rows, /* length= */ 4096);
            words parameterTypes = allocate(rows, /* length= */ 16384);
            words primitiveCallables = allocate(rows, /* length= */ 4096);
            set(resultStarts, 0, 0);
            set(resultLengths, 0, 4);
            set(firstParameters, 0, 0);
            set(parameterCounts, 0, 1);
            set(resultStarts, 1, 4);
            set(resultLengths, 1, 4);
            set(firstParameters, 1, 1);
            set(parameterCounts, 1, 0);
            set(resultStarts, 2, 8);
            set(resultLengths, 2, 4);
            set(firstParameters, 2, 1);
            set(parameterCounts, 2, 1);
            set(parameterStarts, 0, 8);
            set(parameterLengths, 0, 4);
            set(parameterStarts, 1, 12);
            set(parameterLengths, 1, 7);
            %s
            setOutputLength(output, 0);
            drop(primitiveCallables);
            drop(parameterTypes);
            drop(resultTypes);
            drop(parameterModes);
            drop(parameterLengths);
            drop(parameterStarts);
            drop(parameterCounts);
            drop(firstParameters);
            drop(resultLengths);
            drop(resultStarts);
            drop(rows);
          }
        }
        """.formatted(action));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.available_callable_types");
  }
}
