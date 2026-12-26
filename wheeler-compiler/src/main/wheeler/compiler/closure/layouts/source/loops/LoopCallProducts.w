//! Joins planned source calls to typed code and stable relocation products.

module wheeler.compiler.closure.loop_call_products;

import wheeler.compiler.call_arguments;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.type_codes;

classical class LoopCallProducts {
  private const long CALL_COUNT_LIMIT = SOURCE_CALL_COUNT_LIMIT;
  private const long CALL_KIND_ROW = 256;
  private const long CALL_TARGET_ROW = 768;
  private const long CALL_ROWS = 1024;
  private const long IDENTITY_BYTES = 32;
  private const long LOCAL_TYPE_COUNT_LIMIT = 4096;
  private const long LOCAL_TYPE_ROWS = 12288;
  private const long MAX_CODE_BYTES = 262144;
  private const long RELOCATION_IDENTITY_BYTES = 8192;
  private const long RELOCATION_ROWS = 768;
  private const long TARGET_COUNT_LIMIT = 4096;
  private const long TARGET_IDENTITY_BYTES = 131072;
  private const long TARGET_PARAMETER_ROWS = 16384;
  private const long STATEMENT_COUNT_LIMIT = 4096;
  private const long VALUE_COUNT_LIMIT = 1024;
  private const long STAGING_BYTES = LOCAL_TYPE_ROWS * ENCODING_WIDTH_U64 + MAX_CODE_BYTES;

  /// Reports one complete loop call, local-type, and relocation extent.
  public record LoopCallPlan(
    long instructionCount,
    long length,
    long relocationCount,
    long localTypeCount,
    boolean valid
  ) {}

  private LoopCallPlan invalidCalls() {
    return new LoopCallPlan(0, 0, 0, 0, false);
  }

  private boolean validOperand(
    long product,
    long offset,
    long type,
    long operand,
    borrow mut words positions,
    long base
  ) {
    if (product == SOURCE_CALL_LITERAL) {
      if (offset != 0) {
        return false;
      }

      if (type == TYPE_SIGNED) {
        return true;
      }

      if (type != TYPE_BOOLEAN) {
        return false;
      }

      if (operand == 0) {
        return true;
      }

      return operand == 1;
    }

    if (product == SOURCE_CALL_GLOBAL) {
      if (offset != 0) {
        return false;
      }

      if (type != TYPE_SIGNED) {
        return false;
      }

      if (operand < 0) {
        return false;
      }

      return operand < MAX_SOURCE_GLOBALS;
    }

    if (product < 0) {
      return false;
    }

    if (VALUE_COUNT_LIMIT - 1 < product) {
      return false;
    }

    // A named value must precede the evaluation window. Check the
    // product and offset separately before adding them in the writer.
    long start = positions[product];
    if (start < 0) {
      return false;
    }

    if (offset < 0) {
      return false;
    }

    return offset < base - start;
  }

  private boolean validArguments(
    long firstArgument,
    long arity,
    borrow mut words argumentRows,
    borrow mut words argumentValueProducts,
    borrow mut words valuePhysicalStarts,
    long firstParameter,
    borrow mut words targetParameterTypes,
    long localBase
  ) {
    if (firstParameter < 0) {
      return false;
    }

    if (TARGET_PARAMETER_ROWS - arity < firstParameter) {
      return false;
    }

    long argument = 0;
    while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
      long row = firstArgument + argument;
      long product = argumentValueProducts[row];
      long offset = argumentValueProducts[SOURCE_CALL_ARGUMENT_TYPE_ROW + row];
      long type = argumentRows[SOURCE_CALL_ARGUMENT_TYPE_ROW + row];
      if (
        validOperand(
          product,
          offset,
          type,
          argumentRows[row],
          valuePhysicalStarts,
          localBase
        ) == false
      ) {
        return false;
      }

      if (type < 1) {
        return false;
      }

      if (type != targetParameterTypes[firstParameter + argument]) {
        return false;
      }

      argument += 1;
    }

    return true;
  }

  private boolean validCall(
    long kind,
    long target,
    long targetCount,
    long statement,
    long instruction,
    long operand,
    long first,
    long arity,
    long expectedFirst
  ) {
    if (sourceCallResultOperandValid(kind, operand) == false) {
      return false;
    }

    if (statement < 0) {
      return false;
    }

    if (STATEMENT_COUNT_LIMIT - 1 < statement) {
      return false;
    }

    if (instruction < 0) {
      return false;
    }

    if (32767 < instruction) {
      return false;
    }

    if (target < 0) {
      return false;
    }

    if (targetCount - 1 < target) {
      return false;
    }

    // The first row is zero. Each accepted call consumes exactly its arity,
    // so comparing the next start also rules out gaps and negative offsets.
    if (first != expectedFirst) {
      return false;
    }

    if (arity < 0) {
      return false;
    }

    if (SOURCE_CALL_ARITY_LIMIT < arity) {
      return false;
    }

    return first < SOURCE_CALL_ARGUMENT_LIMIT - arity + 1;
  }

  private LoopCallPlan measureCalls(
    long count,
    borrow mut words calls,
    borrow mut words starts,
    borrow mut words arities,
    borrow mut words statements,
    borrow mut words instructions,
    borrow mut words arguments,
    borrow mut words values,
    borrow mut words positions,
    long targetCount,
    borrow mut words parameters,
    borrow mut words counts,
    borrow mut words types,
    borrow mut words widths,
    borrow mut words operands,
    borrow mut words bases,
    borrow mut words statementWidths
  ) {
    long length = 0;
    long instructionCount = 0;
    long localTypes = 0;
    long first = 0;
    long row = 0;
    while (row < count) limit CALL_COUNT_LIMIT {
      long kind = calls[CALL_KIND_ROW + row];
      long target = calls[CALL_TARGET_ROW + row];
      long statement = statements[row];
      long arity = arities[row];
      if (
        validCall(
          kind,
          target,
          targetCount,
          statement,
          instructions[row],
          operands[row],
          starts[row],
          arity,
          first
        ) == false
      ) {
        return invalidCalls();
      }

      long base = bases[statement];
      if (base < 0) {
        return invalidCalls();
      }

      if (255 < base) {
        return invalidCalls();
      }

      if (counts[target] != arity) {
        return invalidCalls();
      }

      if (
        validArguments(
          first,
          arity,
          arguments,
          values,
          positions,
          parameters[target],
          types,
          base
        ) == false
      ) {
        return invalidCalls();
      }

      long width = sourceCallLocalCount(kind, arity);
      if (widths[row] != width) {
        return invalidCalls();
      }

      if (statementWidths[statement] != width) {
        return invalidCalls();
      }

      // The child of a conditional owns a separate local. The call writer
      // emits its type too, so it must fit in this frame before publication.
      if (sourceCallConditionsResult(kind)) {
        width += 1;
      }

      if (256 - base < width) {
        return invalidCalls();
      }

      localTypes += width;
      if (LOCAL_TYPE_COUNT_LIMIT < localTypes) {
        return invalidCalls();
      }

      length += sourceCallLength(kind, arity);
      if (MAX_CODE_BYTES < length) {
        return invalidCalls();
      }

      instructionCount += sourceCallInstructionCount(kind, arity);
      first += arity;
      row += 1;
    }

    return new LoopCallPlan(instructionCount, length, count, localTypes, true);
  }

  private long writeArguments(
    borrow mut bytes output,
    long cursor,
    long first,
    long arity,
    borrow mut words arguments,
    borrow mut words values,
    borrow mut words positions,
    long base
  ) {
    long argument = 0;
    while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
      long row = first + argument;
      long product = values[row];
      long opcode = OPCODE_LOCAL_CONST;
      long source = arguments[row];
      if (product == SOURCE_CALL_GLOBAL) {
        opcode = OPCODE_LOCAL_LOAD_GLOBAL;
      }

      if (-1 < product) {
        opcode = OPCODE_LOCAL_MOVE;
        source = positions[product] + values[SOURCE_CALL_ARGUMENT_TYPE_ROW + row];
      }

      cursor = writeBinary(output, cursor, opcode, base + argument, source);
      argument += 1;
    }

    argument = 0;
    while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
      long type = arguments[SOURCE_CALL_ARGUMENT_TYPE_ROW + first + argument];
      cursor = writeBinary(
        output,
        cursor,
        callArgumentOpcode(type),
        base + arity + argument,
        base + argument
      );
      argument += 1;
    }

    return cursor;
  }

  private long writeCall(
    borrow mut bytes output,
    long cursor,
    long kind,
    long base,
    long instruction,
    long target,
    long operand,
    long arity
  ) {
    if (kind == CALL_VOID) {
      if (arity == 0) {
        return writeUnary(output, cursor, OPCODE_CALL, target);
      }

      return writeTernary(output, cursor, OPCODE_CALL_VOID, target, base + arity, arity);
    }

    long arguments = 0;
    if (0 < arity) {
      arguments = base + arity;
    }

    long result = base + arity * SOURCE_CALL_ARGUMENT_PHASES;
    cursor = writeQuaternary(
      output,
      cursor,
      OPCODE_CALL_VALUE,
      target,
      arguments,
      arity,
      result
    );
    if (sourceCallConditionsResult(kind)) {
      long exit = instruction + sourceCallInstructionCount(kind, arity);
      cursor = writeBinary(output, cursor, OPCODE_JUMP_IF_ZERO, result, exit);
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, result + 1, operand);
      cursor = writeUnary(output, cursor, OPCODE_RETURN_VALUE, result + 1);
      return writeUnary(output, cursor, OPCODE_JUMP, exit);
    }

    if (sourceCallForwardsResult(kind)) {
      return writeUnary(output, cursor, OPCODE_RETURN_VALUE, result);
    }

    if (kind == CALL_STORE_GLOBAL_SIGNED) {
      return writeBinary(output, cursor, OPCODE_LOCAL_STORE_GLOBAL, operand, result);
    }

    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, result + 1, result);
  }

  private void writeType(borrow mut words rows, long row, long owner, long local, long type) {
    set(rows, row, owner);
    set(rows, LOCAL_TYPE_COUNT_LIMIT + row, local);
    set(rows, LOCAL_TYPE_COUNT_LIMIT * 2 + row, type);
  }

  private long writeCallLocalTypes(
    borrow mut words rows,
    long cursor,
    long owner,
    long base,
    long kind,
    long first,
    long arity,
    borrow mut words arguments
  ) {
    // Evaluation and transfer have the same types, including loan modes.
    long phase = 0;
    while (phase < SOURCE_CALL_ARGUMENT_PHASES) limit SOURCE_CALL_ARGUMENT_PHASES {
      long argument = 0;
      while (argument < arity) limit SOURCE_CALL_ARITY_LIMIT {
        long type = arguments[SOURCE_CALL_ARGUMENT_TYPE_ROW + first + argument];
        writeType(rows, cursor, owner, base, type);
        cursor += 1;
        base += 1;
        argument += 1;
      }

      phase += 1;
    }

    if (kind == CALL_VOID) {
      return cursor;
    }

    long result = TYPE_SIGNED;
    if (kind == CALL_VALUE_BOOLEAN) {
      result = TYPE_BOOLEAN;
    }

    if (kind == CALL_FORWARD_BOOLEAN) {
      result = TYPE_BOOLEAN;
    }

    if (sourceCallConditionsResult(kind)) {
      result = TYPE_BOOLEAN;
    }

    writeType(rows, cursor, owner, base, result);
    if (sourceCallForwardsResult(kind)) {
      return cursor + 1;
    }

    if (kind == CALL_STORE_GLOBAL_SIGNED) {
      return cursor + 1;
    }

    if (sourceCallReturnsSignedChild(kind)) {
      result = TYPE_SIGNED;
    }

    writeType(rows, cursor + 1, owner, base + 1, result);
    return cursor + 2;
  }

  private void encodeCalls(
    LoopCallPlan plan,
    borrow mut words calls,
    borrow mut words starts,
    borrow mut words arities,
    borrow mut words statements,
    borrow mut words instructions,
    borrow mut words arguments,
    borrow mut words values,
    borrow mut words positions,
    borrow mut words operands,
    borrow mut words bases,
    borrow mut words types,
    borrow mut bytes code
  ) {
    long cursor = 0;
    long typeCursor = 0;
    long row = 0;
    while (row < plan.relocationCount) limit CALL_COUNT_LIMIT {
      long base = bases[statements[row]];
      long kind = calls[CALL_KIND_ROW + row];
      long target = calls[CALL_TARGET_ROW + row];
      long arity = arities[row];
      cursor = writeArguments(
        code,
        cursor,
        starts[row],
        arity,
        arguments,
        values,
        positions,
        base
      );
      cursor = writeCall(
        code,
        cursor,
        kind,
        base,
        instructions[row],
        target,
        operands[row],
        arity
      );
      typeCursor = writeCallLocalTypes(
        types,
        typeCursor,
        calls[row],
        base,
        kind,
        starts[row],
        arity,
        arguments
      );
      row += 1;
    }

    assert(cursor == plan.length);
    assert(typeCursor == plan.localTypeCount);
  }

  private void publishCalls(
    LoopCallPlan plan,
    borrow mut words calls,
    borrow mut words instructions,
    borrow mut words arities,
    borrow byteview targets,
    borrow mut words relocations,
    borrow mut bytes identities,
    borrow mut words types,
    borrow mut words localTypes,
    borrow byteview code,
    borrow mut bytes output
  ) {
    // Each validated call contributes one relocation immediately after both
    // argument windows. Its target and owner already reside in the input rows.
    long row = 0;
    while (row < plan.relocationCount) limit CALL_COUNT_LIMIT {
      long target = calls[CALL_TARGET_ROW + row];
      set(relocations, row, instructions[row] + arities[row] * SOURCE_CALL_ARGUMENT_PHASES);
      set(relocations, CALL_COUNT_LIMIT + row, target);
      set(relocations, CALL_COUNT_LIMIT * 2 + row, calls[row]);
      long byte = 0;
      while (byte < IDENTITY_BYTES) limit IDENTITY_BYTES {
        setByte(
          identities,
          row * IDENTITY_BYTES + byte,
          targets[target * IDENTITY_BYTES + byte]
        );
        byte += 1;
      }

      row += 1;
    }

    long column = 0;
    while (column < 3) limit 3 {
      row = 0;
      while (row < plan.localTypeCount) limit LOCAL_TYPE_COUNT_LIMIT {
        long cell = column * LOCAL_TYPE_COUNT_LIMIT + row;
        set(localTypes, cell, types[cell]);
        row += 1;
      }

      column += 1;
    }

    long offset = 0;
    while (offset < plan.length) limit MAX_CODE_BYTES {
      setByte(output, offset, code[offset]);
      offset += 1;
    }
  }

  private void requireBackings(
    long callCount,
    borrow mut words callRows,
    borrow mut words callArgumentStarts,
    borrow mut words callArgumentCounts,
    borrow mut words callStatements,
    borrow mut words callInstructionStarts,
    borrow mut words argumentRows,
    borrow mut words argumentValueProducts,
    borrow mut words valuePhysicalStarts,
    long targetCount,
    borrow byteview targetIdentities,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words relocationRows,
    borrow mut bytes relocationIdentities,
    borrow mut words localTypeRows,
    borrow mut words callLocalWidths,
    borrow mut words callResultOperands,
    borrow mut words statementPhysicalStarts,
    borrow mut words statementPhysicalWidths,
    borrow mut bytes output
  ) {
    assert(-1 < callCount);
    assert(callCount < CALL_COUNT_LIMIT + 1);
    assert(bufferLength(callRows) == CALL_ROWS);
    assert(bufferLength(callArgumentStarts) == CALL_COUNT_LIMIT);
    assert(bufferLength(callArgumentCounts) == CALL_COUNT_LIMIT);
    assert(bufferLength(callStatements) == CALL_COUNT_LIMIT);
    assert(bufferLength(callInstructionStarts) == CALL_COUNT_LIMIT);
    assert(bufferLength(argumentRows) == SOURCE_CALL_ARGUMENT_ROWS);
    assert(bufferLength(argumentValueProducts) == SOURCE_CALL_ARGUMENT_ROWS);
    assert(bufferLength(valuePhysicalStarts) == VALUE_COUNT_LIMIT);
    assert(-1 < targetCount);
    assert(targetCount < TARGET_COUNT_LIMIT + 1);
    assert(bufferLength(targetIdentities) == TARGET_IDENTITY_BYTES);
    assert(bufferLength(targetParameterStarts) == TARGET_COUNT_LIMIT);
    assert(bufferLength(targetParameterCounts) == TARGET_COUNT_LIMIT);
    assert(bufferLength(targetParameterTypes) == TARGET_PARAMETER_ROWS);
    assert(bufferLength(relocationRows) == RELOCATION_ROWS);
    assert(bufferLength(relocationIdentities) == RELOCATION_IDENTITY_BYTES);
    assert(bufferLength(localTypeRows) == LOCAL_TYPE_ROWS);
    assert(bufferLength(callLocalWidths) == CALL_COUNT_LIMIT);
    assert(bufferLength(callResultOperands) == CALL_COUNT_LIMIT);
    assert(bufferLength(statementPhysicalStarts) == STATEMENT_COUNT_LIMIT);
    assert(bufferLength(statementPhysicalWidths) == STATEMENT_COUNT_LIMIT);
    assert(bufferLength(output) == MAX_CODE_BYTES);
  }

  /// Emits typed calls and publishes relocations only after the code and
  /// type cursors agree with the complete measured windows.
  public LoopCallPlan writeLoopCallProducts(
    long callCount,
    borrow mut words callRows,
    borrow mut words callArgumentStarts,
    borrow mut words callArgumentCounts,
    borrow mut words callStatements,
    borrow mut words callInstructionStarts,
    borrow mut words argumentRows,
    borrow mut words argumentValueProducts,
    borrow mut words valuePhysicalStarts,
    long targetCount,
    borrow byteview targetIdentities,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words relocationRows,
    borrow mut bytes relocationIdentities,
    borrow mut words localTypeRows,
    borrow mut words callLocalWidths,
    borrow mut words callResultOperands,
    borrow mut words statementPhysicalStarts,
    borrow mut words statementPhysicalWidths,
    borrow mut bytes output
  ) {
    requireBackings(
      callCount,
      callRows,
      callArgumentStarts,
      callArgumentCounts,
      callStatements,
      callInstructionStarts,
      argumentRows,
      argumentValueProducts,
      valuePhysicalStarts,
      targetCount,
      targetIdentities,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      relocationRows,
      relocationIdentities,
      localTypeRows,
      callLocalWidths,
      callResultOperands,
      statementPhysicalStarts,
      statementPhysicalWidths,
      output
    );
    LoopCallPlan plan = measureCalls(
      callCount,
      callRows,
      callArgumentStarts,
      callArgumentCounts,
      callStatements,
      callInstructionStarts,
      argumentRows,
      argumentValueProducts,
      valuePhysicalStarts,
      targetCount,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      callLocalWidths,
      callResultOperands,
      statementPhysicalStarts,
      statementPhysicalWidths
    );
    if (plan.valid == false) {
      return plan;
    }

    region staging = new region(STAGING_BYTES, 2);
    words types = allocate(staging, LOCAL_TYPE_ROWS);
    bytes code = allocateBytes(staging, MAX_CODE_BYTES);
    encodeCalls(
      plan,
      callRows,
      callArgumentStarts,
      callArgumentCounts,
      callStatements,
      callInstructionStarts,
      argumentRows,
      argumentValueProducts,
      valuePhysicalStarts,
      callResultOperands,
      statementPhysicalStarts,
      types,
      code
    );
    publishCalls(
      plan,
      callRows,
      callInstructionStarts,
      callArgumentCounts,
      targetIdentities,
      relocationRows,
      relocationIdentities,
      types,
      localTypeRows,
      code,
      output
    );
    drop(code);
    drop(types);
    drop(staging);
    return plan;
  }
}
