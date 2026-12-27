package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for source ownership coordinates. */
final class NativeCompilerSourceOwnershipProductsExampleTest {
  @Test
  void mapsSourceEffectsThroughPlannedStatementsAndValues() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(""), new byte[0]);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(3, machine.global("effectCount"));
    assertEquals(2, machine.global("firstStatement"));
    assertEquals(20, machine.global("firstInstruction"));
    assertEquals(10, machine.global("firstDestination"));
    assertEquals(-1, machine.global("firstSource"));
    assertEquals(3, machine.global("secondStatement"));
    assertEquals(26, machine.global("secondInstruction"));
    assertEquals(13, machine.global("secondDestination"));
    assertEquals(4, machine.global("secondSource"));
    assertEquals(4, machine.global("thirdStatement"));
    assertEquals(30, machine.global("thirdInstruction"));
    assertEquals(-1, machine.global("thirdDestination"));
    assertEquals(13, machine.global("thirdSource"));
  }

  @Test
  void rejectsOutOfRangeSourceEffectsAtomically() throws Exception {
    VirtualMachine machine = new VirtualMachine(program("set(effects, 24576, 3);"), new byte[0]);

    machine.run();

    assertEquals(0, machine.global("valid"));
    assertEquals(0, machine.global("effectCount"));
    assertEquals(77, machine.global("firstStatement"));
  }

  @Test
  void checksEachBaseAndOffsetBeforeAddingOrPublishing() throws Exception {
    for (String change : new String[] {
        "set(effects, 16386, 9223372036854775807);",
        "set(statementInstructions, 3, -1);",
        "set(statementStarts, 2, 254);",
        "set(statementStarts, 2, 9223372036854775807); set(effects, 24576, 1);",
        "set(valueStarts, 1, 9223372036854775807); set(sourceOffsets, 2, 1);",
        "set(valueStarts, 1, -1); set(sourceOffsets, 2, 1);",
        "set(effects, 32768, -2);",
        "set(effects, 24578, -2);",
        "set(effects, 8194, 4096);",
        "set(effects, 32770, 1024);"}) {
      var machine = new VirtualMachine(program(change), new byte[0]);
      var before = machine.snapshot();

      machine.run();

      assertEquals(0, machine.global("valid"), change);
      assertEquals(0, machine.global("effectCount"));
      assertEquals(77, machine.global("firstStatement"));
      assertEquals(78, machine.global("secondDestination"));
      assertEquals(79, machine.global("thirdSource"));

      while (machine.historySize() > 0) machine.rewindOne();
      assertEquals(before, machine.snapshot());
    }
  }

  @Test
  void mapsTheLastValueAndStatementToTheLastSlotAndInstruction() throws Exception {
    var machine = new VirtualMachine(program("""
        set(statementStarts, 2, 253);
        set(effects, 24576, 2);
        set(effects, 8194, 4095);
        set(statementStarts, 4095, 256);
        set(statementInstructions, 4095, 32766);
        set(effects, 16386, 1);
        set(effects, 32770, 1023);
        set(valueStarts, 1023, 254);
        set(sourceOffsets, 2, 1);
        """), new byte[0]);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(255, machine.global("firstDestination"));
    assertEquals(4095, machine.global("thirdStatement"));
    assertEquals(32767, machine.global("thirdInstruction"));
    assertEquals(-1, machine.global("thirdDestination"));
    assertEquals(255, machine.global("thirdSource"));
  }

  private static Program program(String change) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.source_ownership_products"));
    sources.put("SourceOwnershipProductsExample.w", """
        module example.source_ownership_products;

        import wheeler.compiler.closure.source_ownership_products;

        classical class SourceOwnershipProductsExample {
          state long valid = 0;
          state long effectCount = 0;
          state long firstStatement = 0;
          state long firstInstruction = 0;
          state long firstDestination = 0;
          state long firstSource = 0;
          state long secondStatement = 0;
          state long secondInstruction = 0;
          state long secondDestination = 0;
          state long secondSource = 0;
          state long thirdStatement = 0;
          state long thirdInstruction = 0;
          state long thirdDestination = 0;
          state long thirdSource = 0;

          entry void main(borrow utf8 input) {
            assert(bufferLength(input) == 0);
            region products = new region(/* bytes= */ 761856, /* allocations= */ 7);
            words effects = allocate(products, /* length= */ 40960);
            words sourceOffsets = allocate(products, /* length= */ 8192);
            words statementStarts = allocate(products, /* length= */ 4096);
            words statementWidths = allocate(products, /* length= */ 4096);
            words statementInstructions = allocate(products, /* length= */ 4096);
            words valueStarts = allocate(products, /* length= */ 1024);
            words coordinates = allocate(products, /* length= */ 32768);
            set(statementStarts, 2, 10);
            set(statementWidths, 2, 3);
            set(statementInstructions, 2, 20);
            set(statementStarts, 3, 13);
            set(statementWidths, 3, 1);
            set(statementInstructions, 3, 25);
            set(statementStarts, 4, 14);
            set(statementWidths, 4, 0);
            set(statementInstructions, 4, 30);
            set(valueStarts, 0, 4);
            set(valueStarts, 1, 13);
            set(effects, 0, 5);
            set(effects, 8192, 2);
            set(effects, 16384, 0);
            set(effects, 24576, 0);
            set(effects, 32768, -1);
            set(effects, 1, 1);
            set(effects, 8193, 3);
            set(effects, 16385, 1);
            set(effects, 24577, 0);
            set(effects, 32769, 0);
            set(sourceOffsets, 1, 0);
            set(effects, 2, 4);
            set(effects, 8194, 4);
            set(effects, 16386, 0);
            set(effects, 24578, -1);
            set(effects, 32770, 1);
            set(sourceOffsets, 2, 0);
            set(coordinates, 0, 77);
            set(coordinates, 16385, 78);
            set(coordinates, 24578, 79);
            set(coordinates, 24579, 80);
            %s

            SourceOwnershipPlan plan = materializeSourceOwnershipProducts(
              /* effectCount= */ 3,
              effects,
              sourceOffsets,
              statementStarts,
              statementWidths,
              statementInstructions,
              valueStarts,
              coordinates
            );
            if (plan.valid) {
              valid = 1;
            }
            assert(coordinates[24579] == 80);
            effectCount = plan.effectCount;
            firstStatement = coordinates[0];
            firstInstruction = coordinates[8192];
            firstDestination = coordinates[16384];
            firstSource = coordinates[24576];
            secondStatement = coordinates[1];
            secondInstruction = coordinates[8193];
            secondDestination = coordinates[16385];
            secondSource = coordinates[24577];
            thirdStatement = coordinates[2];
            thirdInstruction = coordinates[8194];
            thirdDestination = coordinates[16386];
            thirdSource = coordinates[24578];
            drop(coordinates);
            drop(valueStarts);
            drop(statementInstructions);
            drop(statementWidths);
            drop(statementStarts);
            drop(sourceOffsets);
            drop(effects);
            drop(products);
          }
        }
        """.formatted(change));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.source_ownership_products");
  }
}
