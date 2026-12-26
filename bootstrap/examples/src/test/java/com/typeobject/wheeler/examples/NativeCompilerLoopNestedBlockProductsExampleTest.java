package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Instruction;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Native evidence for resolved one-arm blocks inside loop bodies. */
final class NativeCompilerLoopNestedBlockProductsExampleTest {
  private static final String SOURCE = """
      classical class Example {
        entry void main() {
          long cursor = 0;
          while (cursor < 2) limit 2 {
            if (cursor == 0) {
              cursor += 1;
            }
            cursor += 1;
          }
        }
      }
      """.strip();

  @Test
  void matchesTheStageZeroNestedGuardWindowByteForByte() throws Exception {
    List<Instruction> expected = new WheelerCompiler().compile(SOURCE)
        .functions().getFirst().forward().subList(9, 16);
    VirtualMachine machine = new VirtualMachine(
        program(
            false,
            false,
            /* conditionKind= */ 1,
            /* conditionLiteral= */ 0),
        new byte[0],
        262_144);

    machine.run();

    assertEquals(1, machine.global("valid"));
    assertEquals(7, machine.global("instructionCount"));
    assertEquals(176, machine.global("length"));
    assertEquals(1, machine.global("childBodyCount"));
    int cursor = 0;
    for (Instruction instruction : expected) {
      assertEquals(instruction.opcode().code(), unsigned(machine.hostOutput(), cursor, 2));
      for (int operand = 0; operand < instruction.operands().size(); operand++) {
        assertEquals(
            instruction.operands().get(operand).longValue(),
            unsigned(machine.hostOutput(), cursor + 8 + operand * 8, 8));
      }
      cursor += instruction.encodedLength();
    }
  }

  @Test
  void matchesTheStageZeroLessThanGuardWindowByteForByte() throws Exception {
    String source = SOURCE.replace("cursor == 0", "cursor < 1");
    List<Instruction> expected = new WheelerCompiler().compile(source)
        .functions().getFirst().forward().subList(9, 16);
    VirtualMachine machine = new VirtualMachine(
        program(
            false,
            false,
            /* conditionKind= */ 2,
            /* conditionLiteral= */ 1),
        new byte[0],
        262_144);

    machine.run();

    assertEquals(1, machine.global("valid"));
    int cursor = 0;
    for (Instruction instruction : expected) {
      assertEquals(instruction.opcode().code(), unsigned(machine.hostOutput(), cursor, 2));
      for (int operand = 0; operand < instruction.operands().size(); operand++) {
        assertEquals(
            instruction.operands().get(operand).longValue(),
            unsigned(machine.hostOutput(), cursor + 8 + operand * 8, 8));
      }
      cursor += instruction.encodedLength();
    }
  }

  @Test
  void rejectsDetachedOrRecursiveChildrenBeforePublishingBytes() throws Exception {
    for (boolean[] relation : List.of(
        new boolean[] {true, false},
        new boolean[] {false, true})) {
      VirtualMachine machine = new VirtualMachine(
          program(
              relation[0],
              relation[1],
              /* conditionKind= */ 1,
              /* conditionLiteral= */ 0),
          new byte[0],
          262_144);

      machine.run();

      assertEquals(0, machine.global("valid"));
      assertEquals(0, machine.global("instructionCount"));
      assertEquals(0, machine.global("childBodyCount"));
      assertEquals(0xff, machine.global("firstOutputByte"));
    }
  }

  private static Program program(
      boolean detached,
      boolean recursive,
      long conditionKind,
      long conditionLiteral) throws Exception {
    return program(detached, recursive, conditionKind, conditionLiteral, "");
  }

  @Test
  void rejectsInvalidLaterChildrenWithoutWritingAnEarlierBranchOrCall() throws Exception {
    // Put a valid call first. The second child must fail during measurement,
    // before the call moves from its initial instruction position.
    for (String mutation : List.of(
        "set(bodies, 8192, 2560);",
        "set(bodies, 8192, 18176);",
        "set(bodies, 8192, 34050); set(bodies, 16384, 17179869184);",
        "set(bodies, 12288, 2);",
        "set(bodies, 4096, 256);")) {
      String twoChildren = """
          set(statements, 4098, 2);
          set(bodies, 0, 2);
          set(callStatements, 0, 1);
          set(callWindowRows, 256, 1);
          set(callWindowRows, 512, 16);
          set(callInstructionStarts, 0, 99);
          """ + mutation;
      var writer = program(false, false, 1, 0, twoChildren);
      var machine = new VirtualMachine(writer, new byte[0], 262_144);
      machine.run();

      assertEquals(0, machine.global("valid"), mutation);
      assertEquals(99, machine.global("callStart"), mutation);
      assertEquals(0xff, machine.global("firstOutputByte"), mutation);
    }
  }

  private static Program program(
      boolean detached, boolean recursive, long conditionKind, long conditionLiteral,
      String twoChildren) throws Exception {
    Map<String, String> sources = new LinkedHashMap<>();
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.loop_nested_block_products"));
    sources.put("LoopNestedBlockProductsExample.w", """
        module example.loop_nested_block_products;

        import wheeler.compiler.closure.loop_nested_block_products;

        classical class LoopNestedBlockProductsExample {
          state long valid = 0;
          state long instructionCount = 0;
          state long length = 0;
          state long childBodyCount = 0;
          state long firstOutputByte = 0;
          state long callStart = 0;

          entry void main(borrow utf8 input, borrow mut bytes output) {
            assert(bufferLength(input) == 0);
            region products = new region(/* bytes= */ 714752, /* allocations= */ 7);
            words statements = allocate(products, /* length= */ 28672);
            words blocks = allocate(products, /* length= */ 6144);
            words bodies = allocate(products, /* length= */ 20480);
            words callStatements = allocate(products, /* length= */ 256);
            words callWindowRows = allocate(products, /* length= */ 768);
            words callInstructionStarts = allocate(products, /* length= */ 256);
            bytes callCode = allocateBytes(products, /* length= */ 262144);
            set(statements, 4096, 1);
            set(statements, 20480, 2);
            set(statements, 24576, 1);
            set(statements, 4097, 2);
            set(statements, 24577, CHILD_COUNT);
            set(blocks, 1026, PARENT);
            set(bodies, 0, 1);
            set(bodies, 4096, 10);
            set(bodies, 8192, 16129);
            set(bodies, 12288, 0);
            set(bodies, 16384, 1);
            TWO_CHILDREN
            setByte(output, 0, 0xff);
            LoopNestedBlockPlan plan = writeLoopNestedBlockProducts(
              /* parentStatement= */ 0,
              /* statementCount= */ 2,
              statements,
              /* blockCount= */ 3,
              blocks,
              /* bodyCount= */ 1,
              bodies,
              /* callCount= */ 0,
              callStatements,
              callWindowRows,
              callInstructionStarts,
              callCode,
              /* conditionKind= */ CONDITION_KIND,
              /* conditionLocal= */ 1,
              /* conditionLiteral= */ CONDITION_LITERAL,
              /* conditionLocalBase= */ 7,
              /* instructionBase= */ 9,
              /* publish= */ true,
              /* outputStart= */ 0,
              output
            );
            if (plan.valid) {
              valid = 1;
            }
            instructionCount = plan.instructionCount;
            length = plan.length;
            childBodyCount = plan.childBodyCount;
            firstOutputByte = output[0];
            callStart = callInstructionStarts[0];
            drop(callCode);
            drop(callInstructionStarts);
            drop(callWindowRows);
            drop(callStatements);
            drop(bodies);
            drop(blocks);
            drop(statements);
            drop(products);
          }
        }
        """
        .replace("/* statementCount= */ 2", twoChildren.isEmpty() ? "2" : "3")
        .replace("/* callCount= */ 0", twoChildren.isEmpty() ? "0" : "1")
        .replace("TWO_CHILDREN", twoChildren)
        .replace("PARENT", detached ? "0" : "1")
        .replace("CHILD_COUNT", recursive ? "1" : "0")
        .replace("CONDITION_KIND", Long.toString(conditionKind))
        .replace("CONDITION_LITERAL", Long.toString(conditionLiteral)));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.loop_nested_block_products");
  }

  private static long unsigned(byte[] bytes, int offset, int width) {
    long value = 0;
    for (int index = width - 1; index >= 0; index--) {
      value = (value << 8) | Byte.toUnsignedInt(bytes[offset + index]);
    }
    return value;
  }
}
