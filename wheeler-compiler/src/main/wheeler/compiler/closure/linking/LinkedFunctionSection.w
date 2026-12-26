//! Emits canonical function descriptors and final local-type rows.

module wheeler.compiler.closure.linked_function_section;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;

classical class LinkedFunctionSection {
  private const long CLOSURE_FUNCTION_ROWS = 49152;
  private const long FUNCTION_SECTION_BYTES = 4358152;
  private const long DESCRIPTOR_BYTES = 40;
  private const long NO_INVERSE = 4294967295;

  // Each source artifact uses its own offsets. Check the sum of the windows
  // before the first write, then derive new offsets in final function order.
  private void requireExtents(
    long count,
    borrow mut words rows,
    long strings,
    borrow mut words names,
    long types,
    long code
  ) {
    long function = 0;
    while (function < count) limit MAX_CLOSURE_FUNCTIONS {
      long name = names[function];
      long flags = rows[8192 + function];
      long forward = rows[20480 + function];
      long inverse = rows[28672 + function];
      long parameters = rows[32768 + function];
      long locals = rows[36864 + function];
      long width = rows[45056 + function];
      assert(-1 < name);
      assert(name < strings);
      assert(-1 < flags);
      assert(flags < 16);
      assert(-1 < locals);
      assert(locals < 257);
      assert(-1 < parameters);
      assert(parameters < locals + 1);

      // A value result precedes the local types on disk. The frame itself
      // excludes that prefix, even when all 256 local slots are live.
      assert(width == locals + flags / 4 % 2);
      assert(width < types + 1);
      types -= width;
      assert(-1 < forward);
      assert(forward < code + 1);
      code -= forward;
      assert(-1 < inverse);
      assert(inverse < code + 1);
      code -= inverse;
      function += 1;
    }

    assert(types == 0);
    assert(code == 0);
  }

  private long writeDescriptors(
    long count,
    borrow mut words rows,
    borrow mut words names,
    borrow mut bytes output,
    long cursor
  ) {
    cursor = writeUnsignedLittleEndian(output, cursor, count, 4);
    long code = 0;
    long types = 0;
    long function = 0;
    while (function < count) limit MAX_CLOSURE_FUNCTIONS {
      long forward = rows[20480 + function];
      long inverse = rows[28672 + function];
      long inverseStart = NO_INVERSE;
      if (0 < inverse) {
        inverseStart = code + forward;
      }

      cursor = writeFunctionDescriptor(
        output,
        cursor,
        function,
        names[function],
        code,
        forward,
        rows[8192 + function],
        inverseStart,
        inverse,
        rows[32768 + function],
        rows[36864 + function],
        types
      );
      code += forward + inverse;
      types += rows[45056 + function];
      function += 1;
    }

    return cursor;
  }

  /// Emits the complete function section at a caller-selected offset.
  public long emitLinkedFunctionSectionAt(
    long functionCount,
    borrow mut words closureFunctionRows,
    long stringCount,
    borrow mut words functionNameIds,
    long linkedTypeCount,
    borrow mut words linkedTypes,
    long linkedCodeBytes,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(-1 < outputStart);
    assert(outputStart < bufferLength(output) + 1);
    assert(0 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(bufferLength(closureFunctionRows) == CLOSURE_FUNCTION_ROWS);
    assert(0 < stringCount);
    assert(stringCount < 16385);
    assert(bufferLength(functionNameIds) == MAX_CLOSURE_FUNCTIONS);
    assert(-1 < linkedCodeBytes);
    assert(linkedCodeBytes < MAX_LINKED_CODE_BYTES + 1);

    // The executable linker needs at most one type per four output bytes.
    // Accept a shorter backing only when it covers every serialized word.
    assert(-1 < linkedTypeCount);
    assert(linkedTypeCount < bufferLength(linkedTypes) + 1);
    assert(bufferLength(linkedTypes) < MAX_CLOSURE_LOCAL_TYPES + 1);
    requireExtents(
      functionCount,
      closureFunctionRows,
      stringCount,
      functionNameIds,
      linkedTypeCount,
      linkedCodeBytes
    );
    long sectionBytes = 4 + functionCount * DESCRIPTOR_BYTES + linkedTypeCount * 4;
    assert(sectionBytes < bufferLength(output) - outputStart + 1);

    long type = 0;
    while (type < linkedTypeCount) limit MAX_CLOSURE_LOCAL_TYPES {
      assert(-1 < linkedTypes[type]);
      assert(linkedTypes[type] < 4294967296);
      type += 1;
    }

    long cursor = writeDescriptors(
      functionCount,
      closureFunctionRows,
      functionNameIds,
      output,
      outputStart
    );
    type = 0;
    while (type < linkedTypeCount) limit MAX_CLOSURE_LOCAL_TYPES {
      cursor = writeUnsignedLittleEndian(output, cursor, linkedTypes[type], 4);
      type += 1;
    }

    assert(cursor == outputStart + sectionBytes);
    return sectionBytes;
  }

  /// Emits into a full-size standalone section buffer.
  public long emitLinkedFunctionSection(
    long functionCount,
    borrow mut words closureFunctionRows,
    long stringCount,
    borrow mut words functionNameIds,
    long linkedTypeCount,
    borrow mut words linkedTypes,
    long linkedCodeBytes,
    borrow mut bytes output
  ) {
    assert(bufferLength(output) == FUNCTION_SECTION_BYTES);
    return emitLinkedFunctionSectionAt(
      functionCount,
      closureFunctionRows,
      stringCount,
      functionNameIds,
      linkedTypeCount,
      linkedTypes,
      linkedCodeBytes,
      output,
      /* outputStart= */ 0
    );
  }
}
