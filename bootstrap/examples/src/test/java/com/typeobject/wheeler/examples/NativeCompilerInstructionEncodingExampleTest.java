package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Checks exact instruction extents and sign handling at the writer boundary. */
final class NativeCompilerInstructionEncodingExampleTest {
  @Test
  void fillsTheLastOperandWithoutChangingEarlierInstructions() throws Exception {
    var machine = writer("""
        long cursor = writeBinary(output, 0, OPCODE_LOCAL_CONST, 1, -257);
        cursor = writeTernary(output, cursor, OPCODE_LOCAL_ADD, 3, 1, 2);
        cursor = writeQuaternary(output, cursor, OPCODE_RESULT_FILL_BINARY, 4, 3, OPCODE_LOCAL_SUB, -1);
        cursor = writeUnary(output, cursor, OPCODE_RETURN_RESULT_SLOT, 4);
        setOutputLength(output, cursor);
        """, 112);
    var initial = machine.snapshot();
    machine.run();

    ByteBuffer expected = ByteBuffer.allocate(112).order(ByteOrder.LITTLE_ENDIAN);
    instruction(expected, Opcode.LOCAL_CONST, 1, -257);
    instruction(expected, Opcode.LOCAL_ADD, 3, 1, 2);
    instruction(expected, Opcode.RESULT_FILL_BINARY, 4, 3, Opcode.LOCAL_SUB.code(), -1);
    instruction(expected, Opcode.RETURN_RESULT_SLOT, 4);
    assertEquals(expected.capacity(), expected.position());
    assertArrayEquals(expected.array(), machine.hostOutput());

    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());
    machine.run();
    assertArrayEquals(expected.array(), machine.hostOutput());
  }

  @Test
  void checksTheFifthIndexAndTheWholeVariantWindowBeforeWriting() throws Exception {
    var machine = writer("""
        setByte(output, 0, 71);
        assert(writeQuinary(output, 0, OPCODE_VARIANT_NEW, 0, 1, 2, 3, -1) == -1);
        assert(writeQuinary(output, 0, OPCODE_SLICE_NEW, 0, 1, 2, -1, 4) == -1);
        assert(writeQuinary(output, 0, OPCODE_RECORD_NEW, 0, 1, 2, 3, 4) == -1);
        assert(writeQuinary(output, 2, OPCODE_VARIANT_NEW, 0, 1, 2, 3, 4) == -1);
        long end = writeQuinary(output, 1, OPCODE_VARIANT_NEW, 0, 1, 2, 3, 4);
        setOutputLength(output, end);
        """, 49);
    machine.run();

    ByteBuffer expected = ByteBuffer.allocate(49).order(ByteOrder.LITTLE_ENDIAN);
    expected.put((byte) 71);
    instruction(expected, Opcode.VARIANT_NEW, 0, 1, 2, 3, 4);
    assertArrayEquals(expected.array(), machine.hostOutput());
  }

  @Test
  void rejectsBadFormsIndicesAndWindowsBeforeWritingTheHeader() throws Exception {
    // The last call needs one byte more than the space after the sentinel.
    var machine = writer("""
        setByte(output, 0, 71);
        assert(writeUnary(output, 0, OPCODE_LOCAL_CONST, 1) == -1);
        assert(writeUnary(output, -1, OPCODE_RETURN_VALUE, 1) == -1);
        assert(writeUnary(output, 0, 65535, 1) == -1);
        assert(writeBinary(output, 0, OPCODE_LOCAL_CONST, -1, 0) == -1);
        assert(writeBinary(output, 0, OPCODE_LOCAL_MOVE, 0, -1) == -1);
        assert(writeTernary(output, 0, OPCODE_LOCAL_ADD, 0, -1, 1) == -1);
        assert(writeQuaternary(output, 0, OPCODE_RESULT_FILL_BINARY_SOURCES, 0, 1, OPCODE_LOCAL_SUB, -1) == -1);
        assert(writeQuaternary(output, 1, OPCODE_CALL_VALUE, 0, 1, 2, 3) == -1);
        setOutputLength(output, 40);
        """, 40);
    machine.run();

    byte[] expected = new byte[40];
    expected[0] = 71;
    assertArrayEquals(expected, machine.hostOutput());
  }

  private static void instruction(ByteBuffer buffer, Opcode opcode, long... operands) {
    assertEquals(opcode.form().roles().size(), operands.length);
    buffer.putShort((short) opcode.code()).putShort((short) operands.length);
    buffer.putInt(8 + operands.length * Long.BYTES);
    for (long operand : operands) {
      buffer.putLong(operand);
    }
  }

  private static VirtualMachine writer(String statements, int capacity) throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure(
        "wheeler.compiler.instruction_encoding"));
    sources.put("InstructionWindow.w", """
        module example.instruction_window;
        import wheeler.compiler.instruction_encoding;
        import wheeler.compiler.opcodes;
        import wheeler.compiler.storage_opcodes;
        classical class InstructionWindow {
          entry void main(borrow mut bytes output) {
            %s
          }
        }
        """.formatted(statements));
    var program = new WheelerCompiler().compileModuleFiles(sources, "example.instruction_window");
    return new VirtualMachine(program, null, capacity);
  }
}
