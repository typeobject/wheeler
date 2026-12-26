//! Decodes source-local descriptors and their forward and inverse instructions.

module wheeler.compiler.closure.compiled_function_products;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.instruction_forms;
import wheeler.core.encoding.binary;

classical class CompiledFunctionProducts {
  private const long MAX_FUNCTIONS = 64;
  private const long MAX_INSTRUCTIONS = 4096;
  private const long FUNCTION_ROWS = 10 * MAX_FUNCTIONS;
  private const long INSTRUCTION_ROWS = 6 * MAX_INSTRUCTIONS;
  private const long PRODUCT_ARENA_BYTES = (FUNCTION_ROWS + INSTRUCTION_ROWS) * 8;

  /// Reports the exact source-local function product extent.
  public record CompiledFunctionPlan(
    long functionCount,
    long instructionCount,
    long maxLocalCount
  ) {}

  private long indexStream(
    borrow byteview artifact,
    long start,
    long length,
    long function,
    long direction,
    long instruction,
    borrow mut words rows
  ) {
    long cursor = start;
    long end = start + length;
    while (cursor < end) limit MAX_INSTRUCTIONS {
      assert(7 < end - cursor);
      long opcode = readUnsigned(artifact, cursor, 2);
      long operands = readUnsigned(artifact, cursor + 2, 2);
      long width = readUnsigned(artifact, cursor + 4, 4);
      assert(operands == expectedOperandCount(opcode));
      assert(width == 8 + operands * 8);
      assert(width < end - cursor + 1);
      assert(instruction < MAX_INSTRUCTIONS);

      set(rows, instruction, function);
      set(rows, 4096 + instruction, direction);
      set(rows, 8192 + instruction, cursor);
      set(rows, 12288 + instruction, opcode);
      set(rows, 16384 + instruction, operands);
      set(rows, 20480 + instruction, width);
      instruction += 1;
      cursor += width;
    }

    return instruction;
  }

  // The directory stores offsets relative to the code section. The product
  // keeps absolute byte positions so later consumers need no directory loan.
  private long indexBody(
    borrow byteview artifact,
    Section code,
    long function,
    Descriptor row,
    long instruction,
    borrow mut words functions,
    borrow mut words instructions
  ) {
    long start = code.start + row.forward;
    assert(artifactRange(row.forward, row.forwardBytes, code.length));
    instruction = indexStream(
      artifact,
      start,
      row.forwardBytes,
      function,
      /* direction= */ 0,
      instruction,
      instructions
    );

    long inverse = -1;
    if (row.flags % 2 == 1) {
      assert(row.inverse == row.forward + row.forwardBytes);
      assert(artifactRange(row.inverse, row.inverseBytes, code.length));
      inverse = code.start + row.inverse;
      instruction = indexStream(
        artifact,
        inverse,
        row.inverseBytes,
        function,
        /* direction= */ 1,
        instruction,
        instructions
      );
    } else {
      assert(row.inverse == 4294967295);
      assert(row.inverseBytes == 0);
    }

    set(functions, function, function);
    set(functions, 64 + function, row.flags);
    set(functions, 128 + function, start);
    set(functions, 192 + function, row.forwardBytes);
    set(functions, 256 + function, inverse);
    set(functions, 320 + function, row.inverseBytes);
    return instruction;
  }

  private CompiledFunctionPlan stageFunctions(
    borrow byteview artifact,
    Section table,
    Section code,
    borrow mut words functions,
    borrow mut words instructions
  ) {
    assert(3 < table.length);
    long count = readUnsigned(artifact, table.start, 4);
    assert(0 < count);
    assert(count < MAX_FUNCTIONS + 1);
    long types = table.start + 4 + count * DESCRIPTOR_BYTES;
    long end = table.start + table.length;
    assert(types < end + 1);

    long codeOffset = 0;
    long typeOffset = 0;
    long instruction = 0;
    long maxLocals = 0;
    long function = 0;
    while (function < count) limit MAX_FUNCTIONS {
      long descriptor = table.start + 4 + function * DESCRIPTOR_BYTES;
      assert(readUnsigned(artifact, descriptor, 4) == function);
      Descriptor row = readDescriptor(artifact, descriptor);
      assert(row.flags < 16);
      assert(row.parameters < row.locals + 1);
      assert(row.locals < 257);
      assert(row.firstType == typeOffset);
      assert(row.forward == codeOffset);

      // The result word precedes the locals of a value-returning function.
      long width = row.locals + row.flags / 4 % 2;
      long start = types + typeOffset * 4;
      assert(artifactRange(start, width * 4, end));
      set(functions, 384 + function, row.parameters);
      set(functions, 448 + function, row.locals);
      set(functions, 512 + function, start);
      set(functions, 576 + function, width);
      if (maxLocals < row.locals) {
        maxLocals = row.locals;
      }

      instruction = indexBody(
        artifact,
        code,
        function,
        row,
        instruction,
        functions,
        instructions
      );
      typeOffset += width;
      codeOffset += row.forwardBytes + row.inverseBytes;
      function += 1;
    }

    assert(types + typeOffset * 4 == end);
    assert(codeOffset == code.length);
    return new CompiledFunctionPlan(count, instruction, maxLocals);
  }

  /// Only a complete artifact can replace the active prefix of either table.
  public CompiledFunctionPlan indexCompiledFunctionProducts(
    borrow byteview artifact,
    long artifactLength,
    borrow mut words functionRows,
    borrow mut words instructionRows
  ) {
    assert(bufferLength(functionRows) == FUNCTION_ROWS);
    assert(bufferLength(instructionRows) == INSTRUCTION_ROWS);
    Section table = artifactSection(artifact, artifactLength, /* minimumSections= */ 6, 5);
    Section code = artifactSection(artifact, artifactLength, /* minimumSections= */ 6, 6);

    region arena = new region(/* bytes= */ PRODUCT_ARENA_BYTES, /* allocations= */ 2);
    words functions = allocate(arena, FUNCTION_ROWS);
    words instructions = allocate(arena, INSTRUCTION_ROWS);
    CompiledFunctionPlan plan = stageFunctions(artifact, table, code, functions, instructions);
    publishArtifactColumns(functions, functionRows, MAX_FUNCTIONS, plan.functionCount);
    publishArtifactColumns(
      instructions,
      instructionRows,
      MAX_INSTRUCTIONS,
      plan.instructionCount
    );
    drop(arena);
    return plan;
  }
}
