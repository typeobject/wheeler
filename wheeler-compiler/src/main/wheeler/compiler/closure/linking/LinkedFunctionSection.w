//! Emits canonical function descriptors and final local-type rows.

module wheeler.compiler.closure.linked_function_section;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.type_codes;

classical class LinkedFunctionSection {
  private const long CLOSURE_FUNCTION_ROWS = 49152;
  private const long FUNCTION_SECTION_BYTES = 4358152;
  private const long DESCRIPTOR_BYTES = 40;
  private const long NO_INVERSE = 4294967295;

  /// The linker needs twelve bits for a descriptor ID and four for its
  /// kind. Keep the full type count without reserving eight bytes per row.
  public const long LINKED_TYPE_BYTES = 2 * MAX_CLOSURE_LOCAL_TYPES;

  // Reject high descriptor bits before packing. A truncated ID could
  // otherwise turn a missing descriptor into an unrelated valid type.
  private long compactType(long code) {
    assert(0 < code);
    if (code < TYPE_DONE + 1) {
      return code;
    }

    assert(TYPE_RECORD - 1 < code);
    assert(code < TYPE_SLICE + MAX_AGGREGATES);
    long id = code & TYPE_DESCRIPTOR_MASK;
    assert(id < MAX_AGGREGATES);
    return code / TYPE_RECORD * MAX_AGGREGATES + id;
  }

  /// The carrier pass visits each type twice. Check every code on the
  /// first walk so a failure leaves the entire destination unchanged.
  public void storeLinkedType(borrow mut bytes types, long row, long code, boolean publish) {
    assert(-1 < row);
    assert(row < bufferLength(types) / 2);
    long value = compactType(code);
    if (publish) {
      long offset = row * 2;
      setByte(types, offset, value % 256);
      setByte(types, offset + 1, value / 256);
    }
  }

  /// Restore the canonical type word before writing the function section.
  public long readLinkedType(borrow byteview types, long row) {
    long offset = row * 2;
    long value = types[offset] + types[offset + 1] * 256;
    long kind = value / MAX_AGGREGATES;
    long code = kind * TYPE_RECORD + value % MAX_AGGREGATES;
    assert(compactType(code) == value);
    return code;
  }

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
    borrow byteview linkedTypes,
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
    assert(linkedTypeCount < bufferLength(linkedTypes) / 2 + 1);
    assert(bufferLength(linkedTypes) < LINKED_TYPE_BYTES + 1);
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
      assert(0 < readLinkedType(linkedTypes, type));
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
      cursor = writeUnsignedLittleEndian(output, cursor, readLinkedType(linkedTypes, type), 4);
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
    borrow byteview linkedTypes,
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
