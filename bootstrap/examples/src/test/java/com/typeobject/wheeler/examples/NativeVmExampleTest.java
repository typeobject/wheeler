package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeReader;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.FunctionBody;
import com.typeobject.wheeler.core.bytecode.Global;
import com.typeobject.wheeler.core.bytecode.Instruction;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.bytecode.ValueType;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.core.vm.VmTrap;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Conformance tests for Wheeler-native verification and interpreted execution parity. */
class NativeVmExampleTest {
  @Test
  void wheelerInterpretsBoundedArtifactsIncludingCounter() throws Exception {
    Path root = Path.of("src/main/wheeler");
    var modules = new LinkedHashMap<>(
        CompilerSources.moduleClosure("wheeler.compiler.verifier"));
    modules.put(
        "AggregateInterpreter.w",
        RuntimeSources.read("runtime/AggregateInterpreter.w"));
    CoreSources.addBinaryClosure(modules);
    modules.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    modules.put("Interpreter.w", RuntimeSources.read("runtime/Interpreter.w"));
    modules.put(
        "InterpreterLayout.w",
        RuntimeSources.read("runtime/interpreter/InterpreterLayout.w"));
    modules.put("MapInterpreter.w", RuntimeSources.read("runtime/MapInterpreter.w"));
    modules.put(
        "NativeVm.w",
        Files.readString(Path.of(
            "../wheeler-conformance/src/main/wheeler/runtime/NativeVm.w")));
    modules.put("ResultSlots.w", RuntimeSources.read("runtime/ResultSlots.w"));
    modules.put("StorageInterpreter.w", RuntimeSources.read("runtime/StorageInterpreter.w"));
    modules.put("Utf8Interpreter.w", RuntimeSources.read("runtime/Utf8Interpreter.w"));
    Program interpreter = new WheelerCompiler().compileModuleFiles(
        modules, "wheeler.conformance.runtime.native_vm");
    WheelerCompiler compiler = new WheelerCompiler();
    byte[] update = compiler.compileToBytecode(
        "classical class NativeSubject { state long value = 7; "
            + "entry void main() { value += 5; assert(value == 12); } }");
    VirtualMachine machine = VirtualMachine.withBinaryInput(interpreter, update);
    var initial = machine.snapshot();

    machine.run();

    assertEquals(12, machine.global("finalGlobal"));
    assertEquals(update.length, machine.global("artifactLength"));
    assertTrue(machine.global("interpretedSteps") > 0);
    ByteArrayOutputStream updateTrace = new ByteArrayOutputStream();
    VirtualMachine stageZero = tracingMachine(new BytecodeReader().read(update), updateTrace);
    stageZero.run();
    assertEquals(stageZero.global("value"), machine.global("finalGlobal"));
    assertTraceIdentity(updateTrace, machine);
    assertInterpretedGlobal(
        interpreter,
        "classical class Conditional { state long value = 0; "
            + "entry void main() { long x = 3; if (x < 4) { value += 7; } "
            + "else { value += 1; } assert(value == 7); } }",
        "value",
        7);
    byte[] damagedBranch = withBadJumpTarget(compiler.compileToBytecode(
        "classical class DamagedBranch { state long value = 0; "
            + "entry void main() { if (value == 0) { value += 1; } } }"));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, damagedBranch).run());
    assertInterpretedGlobal(
        interpreter,
        "classical class Equality { state long value = 0; "
            + "entry void main() { long x = 3; if (x == 3) { value += 4; } "
            + "assert(value == 4); } }",
        "value",
        4);
    assertInterpretedGlobal(
        interpreter,
        "classical class LocalAssertion { state long value = 0; "
            + "entry void main() { long x = 3; assert(x == 3); value = 4; } }",
        "value",
        4);
    assertInterpretedGlobal(
        interpreter,
        "classical class ValueCall { state long value = 0; "
            + "long add(long left, long right) { return left + right; } "
            + "entry void main() { value = add(4, 5); assert(value == 9); } }",
        "value",
        9);
    byte[] damagedCall = withBadCallTarget(compiler.compileToBytecode(
        "classical class DamagedCall { state long value = 0; "
            + "long identity(long input) { return input; } "
            + "entry void main() { value = identity(3); } }"));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, damagedCall).run());
    assertInterpretedGlobal(
        interpreter,
        "classical class VoidCall { state long value = 1; "
            + "void increase(long amount) { value += amount; } "
            + "entry void main() { increase(6); assert(value == 7); } }",
        "value",
        7);
    assertInterpretedGlobal(
        interpreter,
        "classical class MultipleInverseOffsets { state long value = 0; "
            + "rev void first() { value += 1; } rev void second() { value += 2; } "
            + "entry void main() { first(); second(); assert(value == 3); "
            + "reverse { first(); second(); } assert(value == 0); } }",
        "value",
        0);
    assertInterpretedGlobal(
        interpreter,
        "classical class FunctionGraph { state long value = 0; "
            + "long add(long left, long right) { return left + right; } "
            + "long twice(long input) { return input * 2; } "
            + "boolean same(long left, long right) { return left == right; } "
            + "entry void main() { long sum = add(2, 3); "
            + "long doubled = twice(sum); boolean valid = same(doubled, 10); "
            + "if (valid) { value = doubled; } assert(value == 10); } }",
        "value",
        10);
    String functionValues = Files.readString(root.resolve("classical/control/FunctionValues.w"));
    assertInterpretedGlobal(interpreter, functionValues, "result", 10);
    assertInterpretedGlobal(
        interpreter,
        Files.readString(root.resolve("classical/control/RecursiveValue.w")),
        "result",
        6);
    assertInterpretedGlobal(
        interpreter,
        Files.readString(root.resolve("classical/control/ReversibleResult.w")),
        "observed",
        42);
    assertInterpretedGlobal(
        interpreter,
        reversibleResultRoundTrip(),
        "observed",
        1);
    assertInterpretedGlobal(
        interpreter,
        preservedResultRoundTrip(),
        "observed",
        1);
    assertInterpretedGlobal(
        interpreter,
        computedSourcesRoundTrip(),
        "observed",
        1);
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, wrongHeldResult()).run());
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, wrongHeldComputedResult()).run());
    assertInterpretedTwoGlobals(
        interpreter,
        Files.readString(root.resolve("classical/control/LoopControl.w")),
        "sum",
        12,
        "selected",
        7);
    String arrays = "classical class NativeArrays { "
        + "record Box(long[4] values) {} "
        + "variant Choice { case Present(boolean[2] flags); } "
        + "state long selected = 0; state long sliceSelected = 0; "
        + "entry void main() { "
        + "long[4] first = new long[4](2, 4, 6, 8); "
        + "Box box = new Box(first); "
        + "Choice choice = new Choice.Present(new boolean[2](true, false)); "
        + "long[] middle = slice(first, 1, 2); "
        + "selected = box.values[2]; "
        + "match (choice) { case Choice.Present(boolean[2] flags) { "
        + "if (flags[0]) { sliceSelected = middle[1]; } } } "
        + "assert(selected == 6); assert(sliceSelected == 6); } }";
    assertInterpretedTwoGlobals(
        interpreter, arrays, "selected", 6, "sliceSelected", 6);
    byte[] forgedArray = withBadArrayIndex(
        compiler.compileToBytecode(arrays));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedArray).run());
    byte[] forgedSlice = withBadSliceIndex(
        compiler.compileToBytecode(arrays));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedSlice).run());
    byte[] forgedEmbeddedArray = withAggregateArrayElement(
        compiler.compileToBytecode(arrays));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedEmbeddedArray).run());
    String storage = "classical class NativeStorage { "
        + "state long first = 0; state long byteValue = 0; "
        + "long readWord(borrow mut words data, long index) { return data[index]; } "
        + "long readByte(borrow mut bytes data, long index) { return data[index]; } "
        + "long scratch(borrow mut region arena, long value) { "
        + "long one = 1; words temporary = allocate(arena, one); "
        + "set(temporary, 0, value); long result = temporary[0]; "
        + "drop(temporary); return result; } "
        + "entry void main() { "
        + "region arena = new region(32, 2); first = scratch(arena, 7); "
        + "long length = 2; words data = allocate(arena, length); "
        + "set(data, 0, 7); first = readWord(data, 0); "
        + "long packetLength = 3; "
        + "bytes packet = allocateBytes(arena, packetLength); "
        + "setByte(packet, 1, 194); byteValue = readByte(packet, 1); "
        + "long measuredLength = bufferLength(packet); "
        + "first = measuredLength; assert(first == 3); first = 7; "
        + "assert(first == 7); assert(byteValue == 194); "
        + "drop(packet); drop(data); drop(arena); } }";
    assertInterpretedTwoGlobals(
        interpreter, storage, "first", 7, "byteValue", 194);
    String ownedReturns = Files.readString(root.resolve("classical/ownership/OwnedReturns.w"));
    assertInterpretedTwoGlobals(
        interpreter, ownedReturns, "wordValue", 17, "byteValue", 65);
    byte[] forgedOwnedParameter = withOwnedParameter(
        compiler.compileToBytecode(ownedReturns));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedOwnedParameter).run());
    byte[] forgedStorage = withBadWordsIndex(
        compiler.compileToBytecode(storage));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedStorage).run());
    byte[] forgedBytes = withBadBytesIndex(
        compiler.compileToBytecode(storage));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedBytes).run());
    String utf8 = "classical class NativeUtf8 { "
        + "state long valid = 0; state long scalars = 0; "
        + "entry void main() { region arena = new region(3, 1); "
        + "long length = 3; bytes packet = allocateBytes(arena, length); "
        + "setByte(packet, 0, 65); setByte(packet, 1, 194); "
        + "setByte(packet, 2, 162); boolean accepted = utf8Valid(packet); "
        + "if (accepted) { valid = 1; } else { valid = 0; } "
        + "long decoded = utf8Scalar(packet, 1); scalars = decoded; "
        + "assert(scalars == 162); long width = utf8Width(packet, 1); "
        + "valid = width; assert(valid == 2); "
        + "if (accepted) { valid = 1; } else { valid = 0; } "
        + "long count = utf8Count(packet); scalars = count; "
        + "assert(valid == 1); assert(scalars == 2); "
        + "drop(packet); drop(arena); } }";
    assertInterpretedTwoGlobals(
        interpreter, utf8, "valid", 1, "scalars", 2);
    assertInterpretedGlobal(
        interpreter,
        "classical class InvalidNativeUtf8 { state long valid = 1; "
            + "entry void main() { region arena = new region(2, 1); "
            + "long length = 2; bytes packet = allocateBytes(arena, length); "
            + "setByte(packet, 0, 192); setByte(packet, 1, 128); "
            + "boolean accepted = utf8Valid(packet); "
            + "if (accepted) { valid = 1; } else { valid = 0; } "
            + "assert(valid == 0); drop(packet); drop(arena); } }",
        "valid",
        0);
    Program frozenUtf8 = compiler.compileModuleFiles(
        Map.of(
            "FrozenUtf8.w", Files.readString(root.resolve("text/FrozenUtf8.w")),
            "CoreUtf8.w", Files.readString(CoreSources.path("text/Utf8.w"))),
        "examples.text.frozen_utf8_main");
    assertInterpretedTwoGlobals(
        interpreter,
        new BytecodeWriter().write(frozenUtf8),
        "byteLength",
        6,
        "scalarCount",
        3);
    byte[] malformedFreeze = compiler.compileToBytecode(
        "classical class InvalidFreeze { entry void main() { "
            + "region arena = new region(2, 1); long length = 2; "
            + "bytes raw = allocateBytes(arena, length); "
            + "setByte(raw, 0, 192); setByte(raw, 1, 128); "
            + "utf8 text = freezeUtf8(raw); drop(text); drop(arena); } }");
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(
            interpreter, malformedFreeze).run());
    byte[] forgedUtf8 = withBadUtf8Index(
        compiler.compileToBytecode(utf8));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedUtf8).run());
    String map = "classical class NativeMap { "
        + "state long selected = 0; state long present = 0; "
        + "entry void main() { region arena = new region(96, 1); "
        + "longmap values = allocateMap(arena, 4); put(values, 7, 19); "
        + "selected = mapGet(values, 7); "
        + "boolean found = mapHas(values, 7); "
        + "if (found) { present = 1; } else { present = 0; } "
        + "assert(selected == 19); assert(present == 1); "
        + "drop(values); drop(arena); } }";
    assertInterpretedTwoGlobals(
        interpreter, map, "selected", 19, "present", 1);
    assertInterpretedTwoGlobals(
        interpreter,
        "classical class BorrowedNativeMap { "
            + "state long selected = 0; state long present = 0; "
            + "long lookup(borrow mut longmap values, long key) { "
            + "return mapGet(values, key); } "
            + "entry void main() { region arena = new region(24, 1); "
            + "longmap values = allocateMap(arena, 1); put(values, 7, 17); "
            + "selected = lookup(values, 7); boolean found = mapHas(values, 7); "
            + "if (found) { present = 1; } else { present = 0; } "
            + "assert(selected == 17); assert(present == 1); "
            + "drop(values); drop(arena); } }",
        "selected",
        17,
        "present",
        1);
    assertInterpretedGlobal(
        interpreter, wideLocalSource(), "result", 16);
    assertInterpretedGlobal(
        interpreter, wideCodeSource(), "result", 0);
    byte[] forgedMap = withBadMapKey(
        compiler.compileToBytecode(map));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedMap).run());
    String records = Files.readString(root.resolve("classical/data/Records.w"));
    assertInterpretedTwoGlobals(
        interpreter, records, "width", 5, "equal", 1);
    assertInterpretedGlobal(
        interpreter,
        Files.readString(root.resolve("classical/data/FiniteEnums.w")),
        "selected",
        7);
    String variants = Files.readString(root.resolve("classical/data/Variants.w"));
    assertInterpretedTwoGlobals(
        interpreter, variants, "selected", 9, "equal", 1);
    byte[] forgedVariant = withBadVariantTag(
        compiler.compileToBytecode(variants));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedVariant).run());
    byte[] forgedRecord = withBadRecordField(
        compiler.compileToBytecode(records));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedRecord).run());
    byte[] forgedBound = withForgedProofBound(
        compiler.compileToBytecode(functionValues));
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedBound).run());
    assertInterpretedGlobal(
        interpreter,
        "classical class Loop { state long value = 0; "
            + "entry void main() { long index = 0; "
            + "while (index < 3) limit 3 { value += 2; index += 1; } "
            + "assert(value == 6); } }",
        "value",
        6);
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }
    assertEquals(initial, machine.snapshot());

    String counterSource = Files.readString(root.resolve("classical/control/Counter.w"));
    byte[] counter = compileInWheeler(counterSource);
    assertArrayEquals(compiler.compileToBytecode(counterSource), counter);
    VirtualMachine counterMachine = VirtualMachine.withBinaryInput(
        interpreter, counter);
    counterMachine.run();
    assertEquals(0, counterMachine.global("finalGlobal"));
    assertTrue(counterMachine.global("interpretedSteps") > 8);
    byte[] forgedInverse = withForgedInverseOpcode(counter);
    assertThrows(
        VmTrap.class,
        () -> VirtualMachine.withBinaryInput(interpreter, forgedInverse).run());

    byte[] malformed = update.clone();
    malformed[0] = 0;
    VirtualMachine rejected = VirtualMachine.withBinaryInput(
        interpreter, malformed);
    assertThrows(VmTrap.class, rejected::run);
  }

  private static void assertInterpretedGlobal(
      Program interpreter, String source, String global, long expected) {
    assertInterpretedGlobal(
        interpreter, new WheelerCompiler().compileToBytecode(source), global, expected);
  }

  private static void assertInterpretedGlobal(
      Program interpreter, byte[] artifact, String global, long expected) {
    VirtualMachine nativeMachine = VirtualMachine.withBinaryInput(interpreter, artifact);
    var initial = nativeMachine.snapshot();
    nativeMachine.run();
    Program decoded = new BytecodeReader().read(artifact);
    ByteArrayOutputStream trace = new ByteArrayOutputStream();
    VirtualMachine stageZero = tracingMachine(decoded, trace);
    stageZero.run();
    assertEquals(expected, stageZero.global(global));
    assertTraceIdentity(trace, nativeMachine);
    assertAllInterpretedGlobals(decoded, stageZero, nativeMachine);
    while (nativeMachine.historySize() > 0) {
      nativeMachine.rewindOne();
    }
    assertEquals(initial, nativeMachine.snapshot());
  }

  private static void assertInterpretedTwoGlobals(
      Program interpreter,
      String source,
      String firstGlobal,
      long firstExpected,
      String secondGlobal,
      long secondExpected) {
    assertInterpretedTwoGlobals(
        interpreter,
        new WheelerCompiler().compileToBytecode(source),
        firstGlobal,
        firstExpected,
        secondGlobal,
        secondExpected);
  }

  private static void assertInterpretedTwoGlobals(
      Program interpreter,
      byte[] artifact,
      String firstGlobal,
      long firstExpected,
      String secondGlobal,
      long secondExpected) {
    VirtualMachine nativeMachine = VirtualMachine.withBinaryInput(interpreter, artifact);
    var initial = nativeMachine.snapshot();
    nativeMachine.run();
    Program decoded = new BytecodeReader().read(artifact);
    ByteArrayOutputStream trace = new ByteArrayOutputStream();
    VirtualMachine stageZero = tracingMachine(decoded, trace);
    stageZero.run();
    assertEquals(firstExpected, stageZero.global(firstGlobal));
    assertEquals(secondExpected, stageZero.global(secondGlobal));
    assertTraceIdentity(trace, nativeMachine);
    assertAllInterpretedGlobals(decoded, stageZero, nativeMachine);
    while (nativeMachine.historySize() > 0) {
      nativeMachine.rewindOne();
    }
    assertEquals(initial, nativeMachine.snapshot());
  }

  private static VirtualMachine tracingMachine(
      Program program, ByteArrayOutputStream trace) {
    return new VirtualMachine(program, observation -> {
      trace.write(observation.opcode().code() & 0xff);
      trace.write(observation.opcode().code() >>> 8);
    });
  }

  private static void assertTraceIdentity(
      ByteArrayOutputStream trace, VirtualMachine nativeMachine) {
    try {
      byte[] identity = MessageDigest.getInstance("SHA-256").digest(trace.toByteArray());
      ByteBuffer words = ByteBuffer.wrap(identity).order(ByteOrder.BIG_ENDIAN);
      String[] names = {
          "traceZero", "traceOne", "traceTwo", "traceThree",
          "traceFour", "traceFive", "traceSix", "traceSeven"
      };
      for (String name : names) {
        assertEquals(Integer.toUnsignedLong(words.getInt()), nativeMachine.global(name), name);
      }
    } catch (NoSuchAlgorithmException exception) {
      throw new AssertionError(exception);
    }
  }

  private static byte[] reversibleResultRoundTrip() {
    return parameterResultRoundTrip("ComputedResultRoundTrip", addEightResult(), 34);
  }

  private static byte[] preservedResultRoundTrip() {
    return parameterResultRoundTrip("PreservedResultRoundTrip", preservedResult(), 42);
  }

  private static byte[] computedSourcesRoundTrip() {
    FunctionBody entry = new FunctionBody(
        1,
        "main",
        false,
        0,
        List.of(
            ValueType.SIGNED,
            ValueType.SIGNED,
            ValueType.BOOLEAN,
            ValueType.SIGNED,
            ValueType.SIGNED,
            ValueType.BOOLEAN),
        null,
        List.of(
            Instruction.of(Opcode.LOCAL_CONST, 0, 34),
            Instruction.of(Opcode.LOCAL_CONST, 1, 8),
            Instruction.of(Opcode.LOCAL_CONST, 2, 0),
            Instruction.of(Opcode.LOCAL_CONST, 3, 0),
            Instruction.of(Opcode.CALL_RESULT_SLOT, 0, 0, 2, 2),
            Instruction.of(Opcode.UNCALL_RESULT_SLOT, 0, 0, 2, 2),
            Instruction.of(Opcode.LOCAL_CONST, 4, 0),
            Instruction.of(Opcode.LOCAL_EQ, 5, 3, 4),
            Instruction.of(Opcode.EXPECT_TRUE, 5),
            Instruction.of(Opcode.ADD_CONST, 0, 1),
            Instruction.of(Opcode.HALT)),
        List.of());
    Program program = new Program(
        "ComputedSourcesRoundTrip",
        1,
        List.of(new Global("observed", 0)),
        List.of(computedSourcesResult(), entry));
    return new BytecodeWriter().write(program);
  }

  private static byte[] parameterResultRoundTrip(
      String name, FunctionBody relation, long argument) {
    FunctionBody entry = new FunctionBody(
        1,
        "main",
        false,
        0,
        List.of(
            ValueType.SIGNED,
            ValueType.BOOLEAN,
            ValueType.SIGNED,
            ValueType.SIGNED,
            ValueType.BOOLEAN),
        null,
        List.of(
            Instruction.of(Opcode.LOCAL_CONST, 0, argument),
            Instruction.of(Opcode.LOCAL_CONST, 1, 0),
            Instruction.of(Opcode.LOCAL_CONST, 2, 0),
            Instruction.of(Opcode.CALL_RESULT_SLOT, 0, 0, 1, 1),
            Instruction.of(Opcode.UNCALL_RESULT_SLOT, 0, 0, 1, 1),
            Instruction.of(Opcode.LOCAL_CONST, 3, 0),
            Instruction.of(Opcode.LOCAL_EQ, 4, 2, 3),
            Instruction.of(Opcode.EXPECT_TRUE, 4),
            Instruction.of(Opcode.ADD_CONST, 0, 1),
            Instruction.of(Opcode.HALT)),
        List.of());
    Program program = new Program(
        name,
        1,
        List.of(new Global("observed", 0)),
        List.of(relation, entry));
    return new BytecodeWriter().write(program);
  }

  private static byte[] wrongHeldResult() {
    FunctionBody entry = new FunctionBody(
        1,
        "main",
        false,
        0,
        List.of(ValueType.BOOLEAN, ValueType.SIGNED),
        null,
        List.of(
            Instruction.of(Opcode.LOCAL_CONST, 0, 1),
            Instruction.of(Opcode.LOCAL_CONST, 1, 7),
            Instruction.of(Opcode.UNCALL_RESULT_SLOT, 0, 0, 0, 0),
            Instruction.of(Opcode.HALT)),
        List.of());
    return new BytecodeWriter().write(new Program(
        "WrongHeldResult", 1, List.of(), List.of(minusOneResult(), entry)));
  }

  private static byte[] wrongHeldComputedResult() {
    FunctionBody entry = new FunctionBody(
        1,
        "main",
        false,
        0,
        List.of(ValueType.SIGNED, ValueType.BOOLEAN, ValueType.SIGNED),
        null,
        List.of(
            Instruction.of(Opcode.LOCAL_CONST, 0, 34),
            Instruction.of(Opcode.LOCAL_CONST, 1, 1),
            Instruction.of(Opcode.LOCAL_CONST, 2, 41),
            Instruction.of(Opcode.UNCALL_RESULT_SLOT, 0, 0, 1, 1),
            Instruction.of(Opcode.HALT)),
        List.of());
    return new BytecodeWriter().write(new Program(
        "WrongHeldComputedResult", 1, List.of(), List.of(addEightResult(), entry)));
  }

  private static FunctionBody addEightResult() {
    Instruction fill = Instruction.of(
        Opcode.RESULT_FILL_BINARY, 1, 0, Opcode.LOCAL_ADD.code(), 8);
    return new FunctionBody(
        0,
        "addEight",
        false,
        1,
        List.of(ValueType.SIGNED, ValueType.BOOLEAN, ValueType.SIGNED),
        ValueType.SIGNED,
        true,
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 1)),
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 1)));
  }

  private static FunctionBody computedSourcesResult() {
    Instruction fill = Instruction.of(
        Opcode.RESULT_FILL_BINARY_SOURCES, 2, 0, Opcode.LOCAL_ADD.code(), 1);
    return new FunctionBody(
        0,
        "add",
        false,
        2,
        List.of(ValueType.SIGNED, ValueType.SIGNED, ValueType.BOOLEAN, ValueType.SIGNED),
        ValueType.SIGNED,
        true,
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 2)),
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 2)));
  }

  private static FunctionBody preservedResult() {
    Instruction fill = Instruction.of(Opcode.RESULT_FILL_SOURCE, 1, 0);
    return new FunctionBody(
        0,
        "preserve",
        false,
        1,
        List.of(ValueType.SIGNED, ValueType.BOOLEAN, ValueType.SIGNED),
        ValueType.SIGNED,
        true,
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 1)),
        List.of(fill, Instruction.of(Opcode.RETURN_RESULT_SLOT, 1)));
  }

  private static FunctionBody minusOneResult() {
    return new FunctionBody(
        0,
        "minusOne",
        false,
        0,
        List.of(ValueType.BOOLEAN, ValueType.SIGNED),
        ValueType.SIGNED,
        true,
        List.of(
            Instruction.of(Opcode.RESULT_FILL_CONSTANT, 0, -1),
            Instruction.of(Opcode.RETURN_RESULT_SLOT, 0)),
        List.of(
            Instruction.of(Opcode.RESULT_FILL_CONSTANT, 0, -1),
            Instruction.of(Opcode.RETURN_RESULT_SLOT, 0)));
  }

  private static String wideCodeSource() {
    StringBuilder source = new StringBuilder(
        "classical class WideCode { state long result = 0; entry void main() { ");
    for (int statement = 0; statement < 80; statement++) {
      source.append("assert(result == 0); ");
    }
    return source.append("} }").toString();
  }

  private static String wideLocalSource() {
    StringBuilder source = new StringBuilder(
        "classical class WideLocals { state long result = 0; entry void main() { ");
    for (int local = 0; local < 17; local++) {
      source.append("long value").append(local).append(" = ").append(local).append("; ");
    }
    return source.append("result = value16; assert(result == 16); } }").toString();
  }

  private static void assertAllInterpretedGlobals(
      Program program, VirtualMachine stageZero, VirtualMachine nativeMachine) {
    assertEquals(program.globals().size(), nativeMachine.global("interpretedGlobalCount"));
    for (int index = 0; index < program.globals().size(); index++) {
      String nativeName = switch (index) {
        case 0 -> "finalGlobal";
        case 1 -> "finalGlobalOne";
        case 2 -> "finalGlobalTwo";
        case 3 -> "finalGlobalThree";
        case 4 -> "finalGlobalFour";
        case 5 -> "finalGlobalFive";
        case 6 -> "finalGlobalSix";
        case 7 -> "finalGlobalSeven";
        default -> throw new AssertionError("native global profile exceeded");
      };
      assertEquals(
          stageZero.global(program.globals().get(index).name()),
          nativeMachine.global(nativeName));
    }
  }

  private static byte[] withBadJumpTarget(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int directory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(directory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(directory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.JUMP.code()) {
        bytes.putLong(cursor + 8, Long.MAX_VALUE);
        return damaged;
      }
      if (opcode == Opcode.JUMP_IF_ZERO.code()) {
        bytes.putLong(cursor + 16, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("control-flow fixture has no branch");
  }

  private static byte[] withBadCallTarget(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int directory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(directory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(directory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.CALL_VALUE.code() || opcode == Opcode.CALL_VOID.code()) {
        bytes.putLong(cursor + 8, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("call fixture has no argument call");
  }

  private static byte[] withOwnedParameter(byte[] artifact) {
    byte[] forged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(forged).order(ByteOrder.LITTLE_ENDIAN);
    int functionsDirectory = 40 + 4 * 32;
    int functionsOffset = Math.toIntExact(bytes.getLong(functionsDirectory + 8));
    int functionCount = bytes.getInt(functionsOffset);
    int typeTable = functionsOffset + 4 + functionCount * 40;
    for (int function = 0; function < functionCount; function++) {
      int descriptor = functionsOffset + 4 + function * 40;
      int flags = bytes.getInt(descriptor + 8);
      int parameters = bytes.getInt(descriptor + 28);
      int typeOffset = bytes.getInt(descriptor + 36) + ((flags & 4) == 0 ? 0 : 1);
      for (int parameter = 0; parameter < parameters; parameter++) {
        int location = typeTable + (typeOffset + parameter) * 4;
        if (bytes.getInt(location) == ValueType.REGION_BORROW.code()) {
          bytes.putInt(location, ValueType.REGION.code());
          return forged;
        }
      }
    }
    throw new AssertionError("owned-result fixture has no region borrow parameter");
  }

  private static byte[] withBadMapKey(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.MAP_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("map fixture has no lookup");
  }

  private static byte[] withBadUtf8Index(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.UTF8_SCALAR.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("UTF-8 fixture has no scalar read");
  }

  private static byte[] withBadBytesIndex(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.BYTES_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("storage fixture has no byte read");
  }

  private static byte[] withBadWordsIndex(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.WORDS_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("storage fixture has no word read");
  }

  private static byte[] withBadSliceIndex(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.SLICE_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("slice fixture has no element read");
  }

  private static byte[] withAggregateArrayElement(byte[] artifact) {
    byte[] forged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(forged).order(ByteOrder.LITTLE_ENDIAN);
    int typesDirectory = 40 + 2 * 32;
    int cursor = Math.toIntExact(bytes.getLong(typesDirectory + 8));
    int globalCount = bytes.getInt(cursor);
    cursor += 4 + globalCount * 16;
    int recordCount = bytes.getInt(cursor);
    cursor += 4;
    for (int record = 0; record < recordCount; record++) {
      int fieldCount = bytes.getInt(cursor + 8);
      cursor += 12 + fieldCount * 8;
    }
    int arrayCount = bytes.getInt(cursor);
    if (arrayCount < 1) {
      throw new AssertionError("array fixture has no descriptor");
    }
    bytes.putInt(cursor + 8, ValueType.record(0).code());
    return forged;
  }

  private static byte[] withBadArrayIndex(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.ARRAY_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("array fixture has no element read");
  }

  private static byte[] withBadVariantTag(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.VARIANT_NEW.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("variant fixture has no construction");
  }

  private static byte[] withBadRecordField(byte[] artifact) {
    byte[] damaged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(damaged).order(ByteOrder.LITTLE_ENDIAN);
    int codeDirectory = 40 + 5 * 32;
    int cursor = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int end = cursor + Math.toIntExact(bytes.getLong(codeDirectory + 16));
    while (cursor < end) {
      int opcode = Short.toUnsignedInt(bytes.getShort(cursor));
      if (opcode == Opcode.RECORD_GET.code()) {
        bytes.putLong(cursor + 24, Long.MAX_VALUE);
        return damaged;
      }
      cursor += bytes.getInt(cursor + 4);
    }
    throw new AssertionError("record fixture has no field read");
  }

  private static byte[] withForgedInverseOpcode(byte[] artifact) {
    byte[] forged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(forged).order(ByteOrder.LITTLE_ENDIAN);
    int functionsDirectory = 40 + 4 * 32;
    int codeDirectory = 40 + 5 * 32;
    int functionsOffset = Math.toIntExact(bytes.getLong(functionsDirectory + 8));
    int codeOffset = Math.toIntExact(bytes.getLong(codeDirectory + 8));
    int inverseOffset = bytes.getInt(functionsOffset + 24);
    bytes.putShort(codeOffset + inverseOffset, (short) Opcode.ADD_CONST.code());
    return forged;
  }

  private static byte[] withForgedProofBound(byte[] artifact) {
    byte[] forged = artifact.clone();
    ByteBuffer bytes = ByteBuffer.wrap(forged).order(ByteOrder.LITTLE_ENDIAN);
    int proofDirectory = 40 + 6 * 32;
    int proofOffset = Math.toIntExact(bytes.getLong(proofDirectory + 8));
    bytes.putLong(proofOffset + 20, 3);
    return forged;
  }

  private static byte[] compileInWheeler(String source) throws Exception {
    Map<String, String> modules = CompilerSources.minimalCompilerModules();
    CoreSources.addBinaryClosure(modules);
    Program compiler = new WheelerCompiler().compileModuleFiles(
        modules, "wheeler.compiler.main");
    VirtualMachine machine = CompilerMachineRunner.singleSource(
        compiler, source.getBytes(StandardCharsets.UTF_8), 1024);
    machine.run();
    return machine.hostOutput();
  }
}
