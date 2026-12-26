package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.MachineStatus;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for source-ordered callable coordinate products. */
final class NativeCompilerCallableCoordinateProductsExampleTest {
  @Test
  void plansSequentialRootsAndANestedFirstLoopIndependentOfStorageOrder() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false, false));

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(10, machine.global("productCount"));
    assertEquals(30, machine.global("localTypeCount"));
    assertEquals(31, machine.global("instructionCount"));
    assertEquals(736, machine.global("codeLength"));
    assertEquals(30, machine.global("localCount"));
    assertEquals(2, machine.global("outerLocal"));
    assertEquals(10, machine.global("nestedLocal"));
    assertEquals(20, machine.global("secondLocal"));
    assertEquals(26, machine.global("assertionLocal"));
    assertEquals(29, machine.global("returnLocal"));
    assertEquals(19, machine.global("secondInstruction"));
    assertEquals(456, machine.global("secondCode"));
  }

  @Test
  void logicalGapPublishesNoCoordinateOrCallableRows() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(true, false));

    machine.run();

    assertEquals(0, machine.global("valid"));
    assertEquals(0, machine.global("productCount"));
    assertEquals(91, machine.global("localCount"));
    assertEquals(92, machine.global("outerLocal"));
  }

  @Test
  void overlappingRootProductsPublishNothing() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(false, true));

    machine.run();

    assertEquals(0, machine.global("valid"));
    assertEquals(0, machine.global("productCount"));
    assertEquals(91, machine.global("localCount"));
    assertEquals(92, machine.global("outerLocal"));
  }

  @Test
  void countsSignaturesEvenWhenTheLastCallableHasNoProducts() throws Exception {
    String signatures = """
        long owner = 1;
        while (owner < 16) limit 15 {
          set(signatures, owner, 256);
          owner += 1;
        }
        set(signatures, 16, %d);
        """;
    var exact = new VirtualMachine(program(17, 10, signatures.formatted(226)));
    var before = exact.snapshot();
    exact.run();
    assertEquals(1, exact.global("valid"));
    assertEquals(4096, exact.global("localTypeCount"));
    assertEquals(3870, exact.global("lastTypeStart"));

    while (exact.historySize() > 0) {
      exact.rewindOne();
    }

    assertEquals(before, exact.snapshot());
    assertRejected(17, signatures.formatted(227));
  }

  @Test
  void rejectsForgedSourceAndParentCoordinatesWithoutArithmeticTraps() throws Exception {
    for (String change : new String[] {
        "set(rows, 4097, 9223372036854775807);",
        "set(rows, 8193, 9223372036854775807);",
        "set(rows, 12291, 9223372036854775807);",
        "set(rows, 12291, 1);", "set(rows, 12291, -1);",
        "set(rows, 4103, 100);", "set(rows, 8195, 301);",
        "set(rows, 32770, 262144);", "set(rows, 28674, 32768);"
    }) {
      assertRejected(1, change);
    }
  }

  @Test
  void followsFourParentsAndPopsEveryLevelBeforeTheNextRoot() throws Exception {
    String setup = """
        long child = 0;
        while (child < %d) limit 6 {
          putProduct(rows, child, child, 12, child - 1, 2, 0, 1, 1, 8, 1);
          child += 1;
        }
        putProduct(rows, 6, 12, 13, -1, 2, 0, 4, 1, 8, 2);
        """;
    var machine = new VirtualMachine(program(1, 7, setup.formatted(5) + """
        putProduct(rows, 5, 13, 14, -1, 2, 0, 0, 1, 8, 2);
        """));
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(7, machine.global("secondLocal"));
    assertEquals(4, machine.global("secondWidth"));
    assertEquals(4, machine.global("secondTypes"));

    var excessive = new VirtualMachine(program(1, 7, setup.formatted(6)));
    excessive.run();
    assertEquals(0, excessive.global("valid"));
    assertEquals(91, excessive.global("localCount"));
    assertEquals(92, excessive.global("outerLocal"));
  }

  @Test
  void resetsInstructionsAndContinuesTypesAndBytesAtTheLastOwner() throws Exception {
    var machine = new VirtualMachine(program(64, 7, """
        long row = 0;
        while (row < 6) limit 6 {
          putProduct(rows, row, row, row + 1, -1, 2, 0, 1, 2, 24, 2);
          row += 1;
        }
        putProduct(rows, 6, 0, 1, -1, 255, 1, 1, 1, 8, 2);
        set(rows, 6, 63);
        set(signatures, 63, 255);
        """));
    machine.run();
    assertEquals(1, machine.global("valid"));
    assertEquals(264, machine.global("localTypeCount"));
    assertEquals(255, machine.global("secondLocal"));
    assertEquals(263, machine.global("secondTypeStart"));
    assertEquals(0, machine.global("secondInstruction"));
    assertEquals(144, machine.global("secondCode"));
  }

  @Test
  void ordersEveryProductAtCapacityAndIncludesTheLastSourceByte() throws Exception {
    var machine = new VirtualMachine(program(1, 4096, """
        long row = 0;
        while (row < 4096) limit 4096 {
          long start = 32767 - row;
          putProduct(rows, row, start, start + 1, -1, 2, 0, 0, 8, 64, 2);
          row += 1;
        }
        """));

    long steps = 0;
    while (machine.status() != MachineStatus.HALTED && steps < 20_000_000) {
      machine.stepWithoutRewindHistory();
      steps++;
    }

    assertEquals(MachineStatus.HALTED, machine.status());
    assertEquals(1, machine.global("valid"));
    assertEquals(4096, machine.global("productCount"));
    assertEquals(32768, machine.global("instructionCount"));
    assertEquals(262144, machine.global("codeLength"));
    assertEquals(4089 * 8, machine.global("secondInstruction"));
    assertEquals(4089 * 64, machine.global("secondCode"));
  }

  private static void assertRejected(int owners, String change) throws Exception {
    var machine = new VirtualMachine(program(owners, 10, change));
    machine.run();
    assertEquals(0, machine.global("valid"), change);
    assertEquals(0, machine.global("productCount"), change);
    assertEquals(91, machine.global("localCount"), change);
    assertEquals(92, machine.global("outerLocal"), change);
  }

  private static Program program(boolean logicalGap, boolean overlappingRoot) throws Exception {
    String change = logicalGap ? "set(rows, 16388, 11);" : "";
    return program(1, 10, overlappingRoot ? "set(rows, 4100, 390);" : change);
  }

  private static Program program(int owners, int count, String change) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.callable_coordinate_products"));
    sources.put("CallableCoordinateProductsExample.w", """
        module example.callable_coordinate_products;

        import wheeler.compiler.closure.callable_coordinate_products;

        classical class CallableCoordinateProductsExample {
          state long valid = 0;
          state long productCount = 0;
          state long localTypeCount = 0;
          state long instructionCount = 0;
          state long codeLength = 0;
          state long localCount = 0;
          state long outerLocal = 0;
          state long nestedLocal = 0;
          state long secondLocal = 0;
          state long assertionLocal = 0;
          state long returnLocal = 0;
          state long secondInstruction = 0;
          state long secondCode = 0;
          state long lastTypeStart = 0;
          state long secondWidth = 0;
          state long secondTypes = 0;
          state long secondTypeStart = 0;

          private void putProduct(
            borrow mut words rows,
            long product,
            long start,
            long end,
            long parent,
            long logicalStart,
            long logicalWidth,
            long physicalWidth,
            long instructions,
            long bytes,
            long kind
          ) {
            set(rows, product, 0);
            set(rows, 4096 + product, start);
            set(rows, 8192 + product, end);
            set(rows, 12288 + product, parent);
            set(rows, 16384 + product, logicalStart);
            set(rows, 20480 + product, logicalWidth);
            set(rows, 24576 + product, physicalWidth);
            set(rows, 28672 + product, instructions);
            set(rows, 32768 + product, bytes);
            set(rows, 36864 + product, kind);
          }

          entry void main() {
            region products = new region(/* bytes= */ 625664, /* allocations= */ 4);
            words signatures = allocate(products, /* length= */ 64);
            words rows = allocate(products, /* length= */ 40960);
            words callables = allocate(products, /* length= */ 320);
            words coordinates = allocate(products, /* length= */ 36864);
            set(signatures, 0, 2);
            putProduct(rows, 0, 550, 570, 6, 13, 1, 1, 1, 24, 2);
            putProduct(rows, 1, 100, 400, -1, 2, 1, 5, 5, 120, 1);
            putProduct(rows, 2, 650, 670, -1, 17, 1, 1, 2, 40, 8);
            putProduct(rows, 3, 250, 270, 7, 7, 2, 2, 2, 48, 2);
            putProduct(
              rows,
              4,
              450,
              470,
              -1,
              10,
              2,
              2,
              2,
              48,
              2
            );
            putProduct(rows, 5, 600, 620, -1, 14, 3, 3, 4, 96, 2);
            putProduct(rows, 6, 500, 590, -1, 12, 1, 5, 5, 120, 1);
            putProduct(rows, 7, 200, 300, 1, 6, 1, 5, 5, 120, 1);
            putProduct(rows, 8, 150, 180, 1, 3, 3, 3, 4, 96, 2);
            putProduct(rows, 9, 350, 370, 1, 9, 1, 1, 1, 24, 2);
            set(callables, 0, 91);
            set(coordinates, 1, 92);
            %s
            CallableCoordinatePlan plan = materializeCallableCoordinateProducts(
              /* callableCount= */ %d,
              signatures,
              /* productCount= */ %d,
              rows,
              callables,
              coordinates
            );
            if (plan.valid) {
              valid = 1;
            }
            productCount = plan.productCount;
            localTypeCount = plan.localTypeCount;
            instructionCount = plan.instructionCount;
            codeLength = plan.codeLength;
            localCount = callables[0];
            outerLocal = coordinates[1];
            nestedLocal = coordinates[7];
            secondLocal = coordinates[6];
            assertionLocal = coordinates[5];
            returnLocal = coordinates[2];
            secondInstruction = coordinates[12288 + 6];
            secondCode = coordinates[20480 + 6];
            lastTypeStart = callables[256 + 16];
            secondWidth = coordinates[4096 + 6];
            secondTypes = coordinates[32768 + 6];
            secondTypeStart = coordinates[28672 + 6];
            drop(coordinates);
            drop(callables);
            drop(rows);
            drop(signatures);
            drop(products);
          }
        }
        """.formatted(change, owners, count));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.callable_coordinate_products");
  }
}
