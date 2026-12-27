package com.typeobject.wheeler.compiler;

import com.typeobject.wheeler.compiler.SourceModel.Statement;
import com.typeobject.wheeler.core.bytecode.ArrayType;
import com.typeobject.wheeler.core.bytecode.Instruction;
import com.typeobject.wheeler.core.bytecode.Opcode;
import com.typeobject.wheeler.core.bytecode.RecordType;
import com.typeobject.wheeler.core.bytecode.SliceType;
import com.typeobject.wheeler.core.bytecode.ValueType;
import com.typeobject.wheeler.core.bytecode.VariantType;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Assembles typed local frames and patches source control flow into canonical instructions. */
final class ClassicalLocalAssembler implements SourceStorageLowerer.Context {
  private final SourceModel.Function owner;
  private final boolean isolatedModule;
  private final Map<String, Integer> globals;
  private final Map<String, Integer> functions;
  private final Map<String, Boolean> reversibleFunctions;
  private final Map<String, ClassicalLowerer.FunctionSignature> signatures;
  private final Map<String, ValueType> typeReferences;
  private final Map<String, RecordType> records;
  private final Map<String, VariantType> variants;
  private final List<ArrayType> arrays;
  private final List<SliceType> slices;
  private final Map<String, Integer> locals = new LinkedHashMap<>();
  private final Map<String, Integer> aliases = new HashMap<>();
  private final Map<Integer, Integer> readOrigins = new HashMap<>();
  private final List<ValueType> localTypes = new ArrayList<>();
  private final Map<String, Integer> labels = new HashMap<>();
  private final List<Patch> patches = new ArrayList<>();
  private final List<Instruction> output = new ArrayList<>();
  private int assemblyTemporary;

  ClassicalLocalAssembler(
      SourceModel.Function owner,
      boolean isolatedModule,
      Map<String, Integer> globals,
      Map<String, Integer> functions,
      Map<String, Boolean> reversibleFunctions,
      Map<String, ClassicalLowerer.FunctionSignature> signatures,
      Map<String, ValueType> typeReferences,
      List<RecordType> recordTypes,
      List<VariantType> variantTypes,
      List<ArrayType> arrayTypes,
      List<SliceType> sliceTypes) {
    this.owner = owner;
    this.isolatedModule = isolatedModule;
    this.globals = globals;
    this.functions = functions;
    this.reversibleFunctions = reversibleFunctions;
    this.signatures = signatures;
    this.typeReferences = typeReferences;
    Map<String, RecordType> records = new HashMap<>();
    recordTypes.forEach(record -> records.put(record.name(), record));
    this.records = Map.copyOf(records);
    Map<String, VariantType> variants = new HashMap<>();
    variantTypes.forEach(variant -> variants.put(variant.name(), variant));
    this.variants = Map.copyOf(variants);
    this.arrays = List.copyOf(arrayTypes);
    this.slices = List.copyOf(sliceTypes);
    for (SourceModel.Parameter parameter : owner.parameters()) {
      ValueType type = SourceTypeLowerer.resolve(
          parameter.type(), owner.line(), typeReferences);
      declareUser(
          parameter.name(),
          owner.line(),
          SourceCallArgumentLowerer.parameterType(type, parameter.mode()));
    }
  }

  ClassicalLowerer.LoweredBody lower() {
    if (owner.reversible() && owner.returnsValue()) {
      return lowerReversibleResult();
    }
    for (Statement statement : owner.statements()) {
      lower(statement);
    }
    if (!owner.entry() && !owner.returnsValue()) {
      output.add(Instruction.of(Opcode.RETURN));
    }
    for (Patch patch : patches) {
      Integer target = labels.get(patch.label());
      if (target == null) {
        throw new CompilerException(patch.line(), "unknown control-flow label");
      }
      output.set(
          patch.instructionIndex(),
          patch.conditionLocal() < 0
              ? Instruction.of(Opcode.JUMP, target)
              : Instruction.of(Opcode.JUMP_IF_ZERO, patch.conditionLocal(), target));
    }
    return new ClassicalLowerer.LoweredBody(List.copyOf(output), List.copyOf(localTypes));
  }

  private ClassicalLowerer.LoweredBody lowerReversibleResult() {
    List<Statement> statements = owner.statements();
    ValueType resultType = SourceTypeLowerer.resolve(
        owner.returnType(), owner.line(), typeReferences);
    localTypes.add(ValueType.BOOLEAN);
    localTypes.add(resultType);
    int resultSlot = localTypes.size() - 2;
    if (directReversibleResult(statements, resultSlot, resultType)
        || (resultType.equals(ValueType.SIGNED)
            && binaryReversibleResult(statements, resultSlot))) {
      output.add(Instruction.of(Opcode.RETURN_RESULT_SLOT, resultSlot));
      return new ClassicalLowerer.LoweredBody(List.copyOf(output), List.copyOf(localTypes));
    }
    throw new CompilerException(
        owner.line(),
        "reversible value functions return a scalar constant, preserved parameter, "
            + "or signed operation over preserved parameters and constants");
  }

  private boolean directReversibleResult(
      List<Statement> statements, int resultSlot, ValueType resultType) {
    if (statements.size() != 2
        || !statements.get(1).operation().equals("return_value")
        || !statements.get(0).arguments().getFirst()
            .equals(statements.get(1).arguments().getFirst())) {
      return false;
    }
    Statement value = statements.getFirst();
    if (value.operation().equals("local_const") && resultType.equals(ValueType.SIGNED)) {
      long constant = SourceParser.parseInteger(value.arguments().get(1), value.line());
      output.add(Instruction.of(Opcode.RESULT_FILL_CONSTANT, resultSlot, constant));
      return true;
    }
    if (value.operation().equals("local_boolean") && resultType.equals(ValueType.BOOLEAN)) {
      long constant = SourceParser.parseInteger(value.arguments().get(1), value.line());
      output.add(Instruction.of(Opcode.RESULT_FILL_CONSTANT, resultSlot, constant));
      return true;
    }
    if (value.operation().equals("local_read")) {
      int source = preservedParameter(value, resultType);
      output.add(Instruction.of(Opcode.RESULT_FILL_SOURCE, resultSlot, source));
      return true;
    }
    return false;
  }

  private boolean binaryReversibleResult(List<Statement> statements, int resultSlot) {
    if (statements.size() == 4) {
      Statement binary = statements.get(2);
      Statement returned = statements.get(3);
      if (!returned.operation().equals("return_value")
          || !returned.arguments().getFirst().equals(binary.arguments().getFirst())) {
        return false;
      }
      return binaryResult(statements.get(0), statements.get(1), binary, resultSlot, true);
    }
    if (statements.size() < 6 || (statements.size() - 2) % 4 != 0) {
      return false;
    }

    Statement resultValue = statements.get(statements.size() - 2);
    Statement returned = statements.getLast();
    if (!resultValue.operation().equals("local_read")
        || !returned.operation().equals("return_value")
        || !returned.arguments().getFirst().equals(resultValue.arguments().getFirst())) {
      return false;
    }

    int selected = -1;
    for (int start = 0; start < statements.size() - 2; start += 4) {
      Statement binary = statements.get(start + 2);
      Statement binding = statements.get(start + 3);
      if (!binding.operation().equals("local_bind")
          || !binding.arguments().get(1).equals(binary.arguments().getFirst())
          || !binding.arguments().get(2).equals("long")
          || !binaryResult(
              statements.get(start), statements.get(start + 1), binary, resultSlot, false)) {
        return false;
      }
      if (resultValue.arguments().get(1).equals(binding.arguments().getFirst())) {
        selected = start;
      }
    }
    if (selected < 0) {
      return false;
    }
    return binaryResult(
        statements.get(selected),
        statements.get(selected + 1),
        statements.get(selected + 2),
        resultSlot,
        true);
  }

  private boolean binaryResult(
      Statement sourceValue,
      Statement rightValue,
      Statement binary,
      int resultSlot,
      boolean publish) {
    if (!sourceValue.operation().equals("local_read")
        || !binary.operation().equals("local_binary")
        || !binary.arguments().get(2).equals(sourceValue.arguments().getFirst())
        || !binary.arguments().get(3).equals(rightValue.arguments().getFirst())) {
      return false;
    }
    int source = preservedSignedParameter(sourceValue);
    long operation = resultBinaryOperation(binary.arguments().get(1), binary.line()).code();
    if (rightValue.operation().equals("local_const")) {
      long immediate = SourceParser.parseInteger(
          rightValue.arguments().get(1), rightValue.line());
      if (publish) {
        output.add(Instruction.of(
            Opcode.RESULT_FILL_BINARY, resultSlot, source, operation, immediate));
      }
      return true;
    }
    if (rightValue.operation().equals("local_read")) {
      int right = preservedSignedParameter(rightValue);
      if (publish) {
        output.add(Instruction.of(
            Opcode.RESULT_FILL_BINARY_SOURCES, resultSlot, source, operation, right));
      }
      return true;
    }
    return false;
  }

  private int preservedSignedParameter(Statement value) {
    return preservedParameter(value, ValueType.SIGNED);
  }

  private int preservedParameter(Statement value, ValueType resultType) {
    String sourceName = value.arguments().get(1);
    Integer source = locals.get(sourceName);
    boolean parameter = owner.parameters().stream()
        .anyMatch(candidate -> candidate.name().equals(sourceName));
    if (source == null || !parameter || !localTypes.get(source).equals(resultType)) {
      throw new CompilerException(
          owner.line(), "reversible value functions preserve one exact result parameter");
    }
    return source;
  }

  private Opcode resultBinaryOperation(String operation, int line) {
    return switch (operation) {
      case "add" -> Opcode.LOCAL_ADD;
      case "sub" -> Opcode.LOCAL_SUB;
      case "mul" -> Opcode.LOCAL_MUL;
      case "div" -> Opcode.LOCAL_DIV;
      case "mod" -> Opcode.LOCAL_MOD;
      case "xor" -> Opcode.LOCAL_XOR;
      case "and" -> Opcode.LOCAL_AND;
      default -> throw new CompilerException(line, "unsupported reversible result operation");
    };
  }

  private void lower(Statement statement) {
    List<String> arguments = statement.arguments();
    switch (statement.operation()) {
      case "local_const" -> {
        ClassicalLowerer.requireArguments(statement, 2);
        output.add(Instruction.of(
            Opcode.LOCAL_CONST,
            declareInternal(arguments.get(0), statement.line(), ValueType.SIGNED),
            SourceParser.parseInteger(arguments.get(1), statement.line())));
      }
      case "local_boolean" -> {
        ClassicalLowerer.requireArguments(statement, 2);
        output.add(Instruction.of(
            Opcode.LOCAL_CONST,
            declareInternal(arguments.get(0), statement.line(), ValueType.BOOLEAN),
            SourceParser.parseInteger(arguments.get(1), statement.line())));
      }
      case "local_done" -> {
        ClassicalLowerer.requireArguments(statement, 1);
        output.add(Instruction.of(
            Opcode.LOCAL_CONST,
            declareInternal(arguments.getFirst(), statement.line(), ValueType.DONE),
            0));
      }
      case "local_expect" -> {
        ClassicalLowerer.requireArguments(statement, 1);
        int condition = requireLocal(arguments.getFirst(), statement.line());
        requireType(condition, ValueType.BOOLEAN, statement.line());
        output.add(Instruction.of(Opcode.EXPECT_TRUE, condition));
      }
      case "local_read" -> lowerRead(statement);
      case "local_binary" -> lowerBinary(statement);
      case "local_rotate_right32" -> lowerRotateRight32(statement);
      case "record_new" -> lowerRecordNew(statement);
      case "record_get" -> lowerRecordGet(statement);
      case "variant_new" -> lowerVariantNew(statement);
      case "variant_tag" -> lowerVariantTag(statement);
      case "variant_get" -> lowerVariantGet(statement);
      case "array_new" -> lowerArrayNew(statement);
      case "array_get" -> lowerIndexedGet(statement);
      case "slice_new" -> lowerSliceNew(statement);
      case "region_new", "words_alloc", "bytes_alloc", "map_alloc",
          "words_set", "bytes_set", "map_put", "owned_drop", "utf8_valid",
          "utf8_freeze", "utf8_count", "buffer_length", "utf8_scalar", "utf8_width",
          "map_get", "map_has", "output_length" ->
          SourceStorageLowerer.lower(statement, this);
      case "local_bind" -> {
        ClassicalLowerer.requireArguments(statement, 3);
        int source = requireLocal(arguments.get(1), statement.line());
        ValueType declaredType = SourceTypeLowerer.resolve(arguments.get(2), statement.line(), typeReferences);
        requireType(source, declaredType, statement.line());
        int destination = declareUser(arguments.get(0), statement.line(), declaredType);
        output.add(Instruction.of(
            ClassicalLowerer.owned(declaredType) ? Opcode.OWNED_MOVE : Opcode.LOCAL_MOVE,
            destination,
            source));
      }
      case "assign" -> lowerAssignment(statement);
      case "call_value" -> lowerValueCall(statement);
      case "call_void" -> lowerVoidCall(statement);
      case "return_value" -> {
        ClassicalLowerer.requireArguments(statement, 1);
        int result = requireLocal(statement.arguments().getFirst(), statement.line());
        requireType(result, SourceTypeLowerer.resolve(owner.returnType(), statement.line(), typeReferences), statement.line());
        output.add(Instruction.of(Opcode.RETURN_VALUE, result));
      }
      case "label" -> {
        ClassicalLowerer.requireArguments(statement, 1);
        if (labels.put(arguments.getFirst(), output.size()) != null) {
          throw new CompilerException(statement.line(), "duplicate control-flow label");
        }
      }
      case "jump" -> {
        ClassicalLowerer.requireArguments(statement, 1);
        patches.add(new Patch(output.size(), arguments.getFirst(), -1, statement.line()));
        output.add(Instruction.of(Opcode.JUMP, 0));
      }
      case "jump_zero" -> {
        ClassicalLowerer.requireArguments(statement, 2);
        int condition = requireLocal(arguments.get(0), statement.line());
        requireType(condition, ValueType.BOOLEAN, statement.line());
        patches.add(new Patch(output.size(), arguments.get(1), condition, statement.line()));
        output.add(Instruction.of(Opcode.JUMP_IF_ZERO, condition, 0));
      }
      case "loop_check" -> {
        ClassicalLowerer.requireArguments(statement, 2);
        int iterations = requireLocal(arguments.get(0), statement.line());
        int limit = requireLocal(arguments.get(1), statement.line());
        requireType(iterations, ValueType.SIGNED, statement.line());
        requireType(limit, ValueType.SIGNED, statement.line());
        output.add(Instruction.of(Opcode.LOCAL_LOOP_CHECK, iterations, limit));
      }
      default -> {
        if ((statement.operation().equals("invoke") || statement.operation().equals("reverse"))
            && signatures.containsKey(statement.arguments().getFirst())) {
          ClassicalLowerer.FunctionSignature signature = signatures.get(statement.arguments().getFirst());
          if (signature.parameterCount() != 0 || signature.returnsValue()) {
            throw new CompilerException(
                statement.line(), "method requires a value call: " + statement.arguments().getFirst());
          }
        }
        output.add(ClassicalLowerer.lowerStatement(statement, globals, functions, reversibleFunctions));
      }
    }
  }

  private void lowerRead(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 2);
    String source = statement.arguments().get(1);
    Integer local = locals.get(source);
    if (local != null) {
      if (ClassicalLowerer.owned(localTypes.get(local))) {
        String alias = statement.arguments().get(0);
        if (locals.containsKey(alias) || aliases.putIfAbsent(alias, local) != null) {
          throw new CompilerException(statement.line(), "duplicate local alias: " + alias);
        }
        return;
      }

      // Reading a borrowed parameter copies its handle. Track the local that
      // owns the loan so two reads cannot count as two exclusive arguments.
      int destination = declareInternal(
          statement.arguments().get(0), statement.line(), localTypes.get(local));
      readOrigins.put(destination, local);
      output.add(Instruction.of(Opcode.LOCAL_MOVE, destination, local));
      return;
    }
    Integer global = globals.get(source);
    if (global == null) {
      throw new CompilerException(statement.line(), "unknown local or state: " + source);
    }
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), ValueType.SIGNED);
    output.add(Instruction.of(Opcode.LOCAL_LOAD_GLOBAL, destination, global));
  }

  private void lowerBinary(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 4);
    List<String> arguments = statement.arguments();
    int left = requireLocal(arguments.get(2), statement.line());
    int right = requireLocal(arguments.get(3), statement.line());
    String operator = arguments.get(1);
    ValueType resultType;
    switch (operator) {
      case "add", "sub", "mul", "div", "mod", "and", "lt" -> {
        requireType(left, ValueType.SIGNED, statement.line());
        requireType(right, ValueType.SIGNED, statement.line());
        resultType = operator.equals("lt") ? ValueType.BOOLEAN : ValueType.SIGNED;
      }
      case "xor" -> {
        requireSameType(left, right, statement.line());
        resultType = localTypes.get(left);
        if (resultType.kind() == ValueType.Kind.RECORD
            || resultType.kind() == ValueType.Kind.VARIANT
            || resultType.kind() == ValueType.Kind.ARRAY
            || resultType.kind() == ValueType.Kind.SLICE) {
          throw new CompilerException(statement.line(), "XOR does not accept aggregates");
        }
      }
      case "eq" -> {
        requireSameType(left, right, statement.line());
        resultType = ValueType.BOOLEAN;
      }
      default -> throw new CompilerException(
          statement.line(), "unsupported local operator: " + operator);
    }
    int destination = declareInternal(arguments.get(0), statement.line(), resultType);
    output.add(Instruction.of(
        binaryOpcode(operator, statement.line()), destination, left, right));
  }

  private void lowerRotateRight32(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 4);
    int value = requireLocal(statement.arguments().get(2), statement.line());
    int amount = requireLocal(statement.arguments().get(3), statement.line());
    requireType(value, ValueType.SIGNED, statement.line());
    requireType(amount, ValueType.SIGNED, statement.line());
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), ValueType.SIGNED);
    output.add(Instruction.of(Opcode.LOCAL_ROTR32, destination, value, amount));
  }

  private void lowerRecordNew(Statement statement) {
    if (statement.arguments().size() < 2) {
      throw new CompilerException(statement.line(), "malformed record construction");
    }
    String destinationName = statement.arguments().get(0);
    RecordType record = records.get(statement.arguments().get(1));
    int fieldCount = statement.arguments().size() - 2;
    if (record == null || fieldCount != record.fields().size()) {
      throw new CompilerException(statement.line(), "record construction signature mismatch");
    }
    int fieldBase = locals.size();
    for (int field = 0; field < fieldCount; field++) {
      int source = requireLocal(statement.arguments().get(field + 2), statement.line());
      ValueType fieldType = record.fields().get(field).type();
      requireType(source, fieldType, statement.line());
      int window = declareInternal(
          "$record" + assemblyTemporary++, statement.line(), fieldType);
      output.add(Instruction.of(Opcode.LOCAL_MOVE, window, source));
    }
    int destination = declareInternal(
        destinationName, statement.line(), ValueType.record(record.id()));
    output.add(Instruction.of(
        Opcode.RECORD_NEW, destination, record.id(), fieldBase, fieldCount));
  }

  private void lowerRecordGet(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 3);
    int source = requireLocal(statement.arguments().get(1), statement.line());
    ValueType sourceType = localTypes.get(source);
    if (sourceType.kind() != ValueType.Kind.RECORD) {
      throw new CompilerException(statement.line(), "field access requires a record");
    }
    RecordType record = records.values().stream()
        .filter(candidate -> candidate.id() == sourceType.descriptorId())
        .findFirst()
        .orElseThrow(() -> new CompilerException(statement.line(), "unknown record type"));
    int fieldIndex = -1;
    for (int index = 0; index < record.fields().size(); index++) {
      if (record.fields().get(index).name().equals(statement.arguments().get(2))) {
        fieldIndex = index;
        break;
      }
    }
    if (fieldIndex < 0) {
      throw new CompilerException(
          statement.line(), "unknown field " + statement.arguments().get(2));
    }
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), record.fields().get(fieldIndex).type());
    output.add(Instruction.of(Opcode.RECORD_GET, destination, source, fieldIndex));
  }

  private void lowerVariantNew(Statement statement) {
    if (statement.arguments().size() < 3) {
      throw new CompilerException(statement.line(), "malformed variant construction");
    }
    String destinationName = statement.arguments().get(0);
    VariantType variant = variants.get(statement.arguments().get(1));
    int tag = variantCase(variant, statement.arguments().get(2), statement.line());
    VariantType.Case variantCase = variant.cases().get(tag);
    int fieldCount = statement.arguments().size() - 3;
    if (fieldCount != variantCase.fields().size()) {
      throw new CompilerException(statement.line(), "variant construction signature mismatch");
    }
    int fieldBase = locals.size();
    for (int field = 0; field < fieldCount; field++) {
      int source = requireLocal(statement.arguments().get(field + 3), statement.line());
      ValueType fieldType = variantCase.fields().get(field).type();
      requireType(source, fieldType, statement.line());
      int window = declareInternal(
          "$variant" + assemblyTemporary++, statement.line(), fieldType);
      output.add(Instruction.of(Opcode.LOCAL_MOVE, window, source));
    }
    int destination = declareInternal(
        destinationName, statement.line(), ValueType.variant(variant.id()));
    output.add(Instruction.of(
        Opcode.VARIANT_NEW, destination, variant.id(), tag, fieldBase, fieldCount));
  }

  private void lowerVariantTag(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 4);
    int source = requireLocal(statement.arguments().get(1), statement.line());
    VariantType variant = variants.get(statement.arguments().get(2));
    int tag = variantCase(variant, statement.arguments().get(3), statement.line());
    requireType(source, ValueType.variant(variant.id()), statement.line());
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), ValueType.BOOLEAN);
    output.add(Instruction.of(Opcode.VARIANT_TAG_EQ, destination, source, tag));
  }

  private void lowerVariantGet(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 5);
    int source = requireLocal(statement.arguments().get(1), statement.line());
    VariantType variant = variants.get(statement.arguments().get(2));
    int tag = variantCase(variant, statement.arguments().get(3), statement.line());
    int field = Math.toIntExact(
        SourceParser.parseInteger(statement.arguments().get(4), statement.line()));
    VariantType.Case variantCase = variant.cases().get(tag);
    if (field < 0 || field >= variantCase.fields().size()) {
      throw new CompilerException(statement.line(), "variant payload index out of range");
    }
    requireType(source, ValueType.variant(variant.id()), statement.line());
    int destination = declareUser(
        statement.arguments().get(0), statement.line(), variantCase.fields().get(field).type());
    output.add(Instruction.of(Opcode.VARIANT_GET, destination, source, tag, field));
  }

  private static int variantCase(VariantType variant, String name, int line) {
    if (variant == null) {
      throw new CompilerException(line, "unknown variant type");
    }
    for (int index = 0; index < variant.cases().size(); index++) {
      if (variant.cases().get(index).name().equals(name)) {
        return index;
      }
    }
    throw new CompilerException(line, "unknown variant case " + name);
  }

  private void lowerArrayNew(Statement statement) {
    if (statement.arguments().size() < 2) {
      throw new CompilerException(statement.line(), "malformed array construction");
    }
    ValueType arrayType = typeReferences.get(statement.arguments().get(1));
    if (arrayType == null || arrayType.kind() != ValueType.Kind.ARRAY) {
      throw new CompilerException(statement.line(), "unknown fixed array type");
    }
    ArrayType descriptor = arrays.get(arrayType.descriptorId());
    int count = statement.arguments().size() - 2;
    if (count != descriptor.length()) {
      throw new CompilerException(statement.line(), "array construction length mismatch");
    }
    int elementBase = locals.size();
    for (int element = 0; element < count; element++) {
      int source = requireLocal(statement.arguments().get(element + 2), statement.line());
      requireType(source, descriptor.elementType(), statement.line());
      int window = declareInternal(
          "$array" + assemblyTemporary++, statement.line(), descriptor.elementType());
      output.add(Instruction.of(Opcode.LOCAL_MOVE, window, source));
    }
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), arrayType);
    output.add(Instruction.of(
        Opcode.ARRAY_NEW, destination, descriptor.id(), elementBase, count));
  }

  private void lowerIndexedGet(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 3);
    int source = requireLocal(statement.arguments().get(1), statement.line());
    int index = requireLocal(statement.arguments().get(2), statement.line());
    ValueType sourceType = localTypes.get(source);
    ValueType elementType;
    Opcode opcode;
    if (sourceType.kind() == ValueType.Kind.ARRAY) {
      elementType = arrays.get(sourceType.descriptorId()).elementType();
      opcode = Opcode.ARRAY_GET;
    } else if (sourceType.kind() == ValueType.Kind.SLICE) {
      elementType = slices.get(sourceType.descriptorId()).elementType();
      opcode = Opcode.SLICE_GET;
    } else if (sourceType.equals(ValueType.WORDS)
        || sourceType.equals(ValueType.BYTES)
        || sourceType.equals(ValueType.WORDS_BORROW)
        || sourceType.equals(ValueType.BYTES_BORROW)
        || sourceType.equals(ValueType.BYTE_VIEW)) {
      elementType = ValueType.SIGNED;
      opcode = SourceStorageLowerer.getOpcode(sourceType, statement.line());
    } else {
      throw new CompilerException(
          statement.line(), "indexing requires an array, slice, or buffer");
    }
    requireType(index, ValueType.SIGNED, statement.line());
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), elementType);
    output.add(Instruction.of(opcode, destination, source, index));
  }

  private void lowerSliceNew(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 5);
    int array = requireLocal(statement.arguments().get(2), statement.line());
    int start = requireLocal(statement.arguments().get(3), statement.line());
    int length = requireLocal(statement.arguments().get(4), statement.line());
    ValueType arrayType = localTypes.get(array);
    if (arrayType.kind() != ValueType.Kind.ARRAY) {
      throw new CompilerException(statement.line(), "slice origin must be a fixed array");
    }
    requireType(start, ValueType.SIGNED, statement.line());
    requireType(length, ValueType.SIGNED, statement.line());
    ValueType elementType = arrays.get(arrayType.descriptorId()).elementType();
    SliceType descriptor = slices.stream()
        .filter(slice -> slice.elementType().equals(elementType))
        .findFirst()
        .orElseThrow(() -> new CompilerException(
            statement.line(), "slice element type is not declared"));
    int destination = declareInternal(
        statement.arguments().get(0), statement.line(), ValueType.slice(descriptor.id()));
    output.add(Instruction.of(
        Opcode.SLICE_NEW, destination, descriptor.id(), array, start, length));
  }

  private void lowerValueCall(Statement statement) {
    if (statement.arguments().size() < 2) {
      throw new CompilerException(statement.line(), "malformed value call");
    }
    String destinationName = statement.arguments().get(0);
    String functionName = statement.arguments().get(1);
    ClassicalLowerer.FunctionSignature signature = signatures.get(functionName);
    int argumentCount = statement.arguments().size() - 2;
    if (signature == null || !signature.returnsValue()
        || signature.parameterCount() != argumentCount) {
      throw new CompilerException(
          statement.line(), "value call signature mismatch: " + functionName);
    }
    int argumentBase = lowerCallArguments(statement, signature, 2);
    if (reversibleFunctions.getOrDefault(functionName, false)) {
      int resultSlot = declareInternal(
          "$result" + assemblyTemporary++, statement.line(), ValueType.BOOLEAN);
      int destination = declareInternal(
          destinationName, statement.line(), signature.resultType());
      output.add(Instruction.of(Opcode.LOCAL_CONST, resultSlot, 0));
      output.add(Instruction.of(Opcode.LOCAL_CONST, destination, 0));
      output.add(Instruction.of(
          Opcode.CALL_RESULT_SLOT,
          signature.id(),
          argumentBase,
          argumentCount,
          resultSlot));
    } else {
      int destination = declareInternal(
          destinationName, statement.line(), signature.resultType());
      output.add(Instruction.of(
          Opcode.CALL_VALUE,
          signature.id(),
          argumentBase,
          argumentCount,
          destination));
    }
  }

  private void lowerVoidCall(Statement statement) {
    if (statement.arguments().isEmpty()) {
      throw new CompilerException(statement.line(), "malformed void call");
    }
    String functionName = statement.arguments().getFirst();
    ClassicalLowerer.FunctionSignature signature = signatures.get(functionName);
    int argumentCount = statement.arguments().size() - 1;
    if (signature == null || signature.returnsValue()
        || signature.parameterCount() != argumentCount) {
      throw new CompilerException(
          statement.line(), "void call signature mismatch: " + functionName);
    }
    int argumentBase = lowerCallArguments(statement, signature, 1);
    output.add(Instruction.of(
        Opcode.CALL_VOID, signature.id(), argumentBase, argumentCount));
  }

  private int lowerCallArguments(
      Statement statement, ClassicalLowerer.FunctionSignature signature, int argumentOffset) {
    int argumentCount = statement.arguments().size() - argumentOffset;
    if (signature.parameterCount() != argumentCount) {
      throw new CompilerException(statement.line(), "call argument count mismatch");
    }
    if (argumentCount == 0) {
      return 0;
    }
    int argumentBase = locals.size();
    Set<Integer> mutableBorrows = new HashSet<>();
    for (int index = 0; index < argumentCount; index++) {
      int source = requireLocal(
          statement.arguments().get(index + argumentOffset), statement.line());
      ValueType parameterType = signature.parameterTypes().get(index);
      ValueType sourceType = localTypes.get(source);
      int origin = readOrigins.getOrDefault(source, source);
      Opcode copy = SourceCallArgumentLowerer.copyOpcode(
          parameterType, sourceType, origin, mutableBorrows, statement.line());

      int window = declareInternal(
          "$call" + assemblyTemporary++, statement.line(), parameterType);
      output.add(Instruction.of(copy, window, source));
    }
    return argumentBase;
  }

  private void lowerAssignment(Statement statement) {
    ClassicalLowerer.requireArguments(statement, 3);
    String target = statement.arguments().get(0);
    String operator = statement.arguments().get(1);
    int value = requireLocal(statement.arguments().get(2), statement.line());
    Integer local = locals.get(target);
    if (local != null) {
      requireSameType(local, value, statement.line());
      if (operator.equals("ASSIGN")) {
        output.add(Instruction.of(
            ClassicalLowerer.owned(localTypes.get(local)) ? Opcode.OWNED_MOVE : Opcode.LOCAL_MOVE,
            local,
            value));
      } else {
        if (!operator.equals("XOR_ASSIGN")) {
          requireType(local, ValueType.SIGNED, statement.line());
        }
        output.add(Instruction.of(
            assignmentOpcode(operator, statement.line()), local, local, value));
      }
      return;
    }
    Integer global = globals.get(target);
    if (global == null) {
      throw new CompilerException(statement.line(), "unknown assignment target: " + target);
    }
    requireType(value, ValueType.SIGNED, statement.line());
    if (operator.equals("ASSIGN")) {
      output.add(Instruction.of(Opcode.LOCAL_STORE_GLOBAL, global, value));
      return;
    }
    int temporary = declareInternal(
        "$a" + assemblyTemporary++, statement.line(), ValueType.SIGNED);
    output.add(Instruction.of(Opcode.LOCAL_LOAD_GLOBAL, temporary, global));
    output.add(Instruction.of(
        assignmentOpcode(operator, statement.line()), temporary, temporary, value));
    output.add(Instruction.of(Opcode.LOCAL_STORE_GLOBAL, global, temporary));
  }

  private static Opcode binaryOpcode(String operator, int line) {
    return switch (operator) {
      case "add" -> Opcode.LOCAL_ADD;
      case "sub" -> Opcode.LOCAL_SUB;
      case "xor" -> Opcode.LOCAL_XOR;
      case "mul" -> Opcode.LOCAL_MUL;
      case "div" -> Opcode.LOCAL_DIV;
      case "mod" -> Opcode.LOCAL_MOD;
      case "and" -> Opcode.LOCAL_AND;
      case "eq" -> Opcode.LOCAL_EQ;
      case "lt" -> Opcode.LOCAL_LT;
      default -> throw new CompilerException(line, "unsupported local operator: " + operator);
    };
  }

  private static Opcode assignmentOpcode(String operator, int line) {
    return switch (operator) {
      case "PLUS_ASSIGN" -> Opcode.LOCAL_ADD;
      case "MINUS_ASSIGN" -> Opcode.LOCAL_SUB;
      case "XOR_ASSIGN" -> Opcode.LOCAL_XOR;
      default -> throw new CompilerException(line, "unsupported assignment operator: " + operator);
    };
  }

  @Override
  public int declareInternal(String name, int line, ValueType type) {
    if (!name.startsWith("$")) {
      throw new CompilerException(line, "invalid compiler temporary");
    }
    return declare(name, line, type);
  }

  private int declareUser(String name, int line, ValueType type) {
    if ((!isolatedModule && globals.containsKey(name)) || functions.containsKey(name)) {
      throw new CompilerException(line, "local shadows class member: " + name);
    }
    return declare(name, line, type);
  }

  private int declare(String name, int line, ValueType type) {
    if (locals.containsKey(name) || aliases.containsKey(name)) {
      throw new CompilerException(line, "duplicate local: " + name);
    }
    int index = locals.size();
    locals.put(name, index);
    localTypes.add(type);
    return index;
  }

  @Override
  public int requireLocal(String name, int line) {
    Integer index = locals.get(name);
    if (index == null) {
      index = aliases.get(name);
    }
    if (index == null) {
      throw new CompilerException(line, "unknown local: " + name);
    }
    return index;
  }

  @Override
  public void requireType(int local, ValueType type, int line) {
    if (!localTypes.get(local).equals(type)) {
      throw new CompilerException(
          line, "expected " + type.displayName() + " expression");
    }
  }

  @Override
  public ValueType localType(int local) {
    return localTypes.get(local);
  }

  @Override
  public void emit(Instruction instruction) {
    output.add(instruction);
  }

  private void requireSameType(int left, int right, int line) {
    if (!localTypes.get(left).equals(localTypes.get(right))) {
      throw new CompilerException(line, "expression type mismatch");
    }
  }

  private record Patch(
      int instructionIndex, String label, int conditionLocal, int line) {}
}

