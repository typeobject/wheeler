package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for canonical linked function-section emission. */
final class NativeCompilerLinkedFunctionSectionExampleTest {
  @Test
  void emitsExactDescriptorAndTypeExtents() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(8, 0, ""), null, 4_358_152);

    CompilerMachineRunner.runWithoutRewindHistory(machine);

    assertEquals(44, machine.global("sectionBytes"));
    assertEquals(1, machine.global("published"));
    assertArrayEquals(expected(), machine.hostOutput());
  }

  @Test
  void restoresAllFourTagsAndTheLastDescriptorAndStorageRow() throws Exception {
    int[] types = {1, 14, 0x1000_0000, 0x2000_0100, 0x3000_00ff, 0x4000_0fff};
    var setup = new StringBuilder();
    for (int i = 0; i < types.length; i++) {
      setup.append("storeLinkedType(linkedTypes, %d, %d, true);\n".formatted(i, types[i]));
    }

    setup.append("""
        storeLinkedType(linkedTypes, 1048575, 1073745919, true);
        assert(linkedTypes[2097150] == 255);
        assert(linkedTypes[2097151] == 79);
        assert(readLinkedType(linkedTypes, 1048575) == 1073745919);
        """);
    var machine = new VirtualMachine(program(8, types.length, setup.toString()), null, 4_358_152);
    CompilerMachineRunner.runWithoutRewindHistory(machine);
    assertArrayEquals(expected(types), machine.hostOutput());
  }

  @Test
  void rejectsInvalidIdsAndLatePackedCodesBeforeWritingTheDescriptor() throws Exception {
    for (String fault : new String[] {
        "storeLinkedType(linkedTypes, 1, 268439552, true);",
        "storeLinkedType(linkedTypes, 1, 15, true);",
        "storeLinkedType(linkedTypes, 1048576, 1, true);",
        "setByte(linkedTypes, 3, 80);",
        "setByte(linkedTypes, 2, 15);",
        ""}) {
      String setup = "storeLinkedType(linkedTypes, 0, 1, true);\n" + fault;
      var machine = new VirtualMachine(program(8, 2, setup), null, 4_358_152);
      assertThrows(VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine), fault);
      assertEquals(0, machine.global("published"));
      assertArrayEquals(new byte[4_358_152], machine.hostOutput());
    }
  }

  @Test
  void rejectsCodeExtentMismatchBeforePublication() throws Exception {
    VirtualMachine machine = new VirtualMachine(program(7, 0, ""), null, 4_358_152);

    assertThrows(
        VmTrap.class, () -> CompilerMachineRunner.runWithoutRewindHistory(machine));
    assertEquals(0, machine.global("published"));
  }

  private static byte[] expected(int... types) {
    ByteBuffer output = ByteBuffer.allocate(44 + 4 * types.length).order(ByteOrder.LITTLE_ENDIAN);
    output.putInt(1);
    output.putInt(0);
    output.putInt(0);
    output.putInt(0);
    output.putInt(0);
    output.putInt(8);
    output.putInt(-1);
    output.putInt(0);
    output.putInt(0);
    output.putInt(types.length);
    output.putInt(0);
    for (int type : types) {
      output.putInt(type);
    }

    return output.array();
  }

  private static Program program(int codeBytes, int typeCount, String setup) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.linked_function_section"));
    sources.put("LinkedFunctionSectionExample.w", """
        module example.linked_function_section;

        import wheeler.compiler.closure.linked_function_section;

        classical class LinkedFunctionSectionExample {
          state long sectionBytes = 0;
          state long published = 0;

          entry void main(borrow mut bytes output) {
            region rows = new region(/* bytes= */ 2523136, /* allocations= */ 3);
            words functions = allocate(rows, /* length= */ 49152);
            words functionNames = allocate(rows, /* length= */ 4096);
            bytes linkedTypes = allocateBytes(rows, LINKED_TYPE_BYTES);
            set(functions, 20480, 8);
            set(functions, 36864, %1$d);
            set(functions, 45056, %1$d);
            %2$s

            sectionBytes = emitLinkedFunctionSection(
              /* functionCount= */ 1,
              functions,
              /* stringCount= */ 1,
              functionNames,
              /* linkedTypeCount= */ %1$d,
              linkedTypes,
              /* linkedCodeBytes= */ %3$d,
              output
            );
            published = 1;
            setOutputLength(output, sectionBytes);
            drop(linkedTypes);
            drop(functionNames);
            drop(functions);
            drop(rows);
          }
        }
        """.formatted(typeCount, setup, codeBytes));
    return new WheelerCompiler().compileModuleFiles(sources, "example.linked_function_section");
  }
}
