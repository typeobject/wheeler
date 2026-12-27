//! Appends nonexecuted recursive stubs from imported callable signature products.

module wheeler.compiler.closure.imported_callable_stubs;

import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.source_parameter_modes;
import wheeler.compiler.type_codes;

classical class ImportedCallableStubs {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_CALLS = 256;
  private const long MAX_PARAMETERS = 64;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long PARAMETER_ROWS = 16384;
  private const long PREFIX = 17;

  /// Reports the complete generated source extent and distinct stub count.
  public record ImportedCallableStubPlan(long length, long stubCount) {}

  /// Reports the local prefix after synthetic compile functions are excluded.
  public record RetainedFunctionProduct(
    long functionCount,
    long instructionCount,
    long excludedFunctionCount
  ) {}

  /// Checks the local instruction prefix before discarding synthetic functions.
  public RetainedFunctionProduct retainLocalFunctionProduct(
    long localFunctionCount,
    long compiledFunctionCount,
    long compiledInstructionCount,
    borrow mut words instructionRows
  ) {
    assert(aggregateWindow(0, compiledFunctionCount, 64));
    assert(0 < localFunctionCount);
    assert(localFunctionCount < compiledFunctionCount + 1);
    assert(aggregateWindow(0, compiledInstructionCount, 4096));
    assert(bufferLength(instructionRows) == 24576);

    long local = 0;
    long instruction = 0;
    while (instruction < compiledInstructionCount) limit 4096 {
      long owner = instructionRows[instruction];
      assert(aggregateWindow(owner, 1, compiledFunctionCount));
      if (owner < localFunctionCount) {
        assert(local == instruction);
        local += 1;
      }

      instruction += 1;
    }

    return new RetainedFunctionProduct(
      localFunctionCount,
      local,
      compiledFunctionCount - localFunctionCount
    );
  }

  // A user declaration with the generated prefix could capture a rewritten
  // call. Check the whole input window, including ranges we will replace.
  private void requireNamespace(borrow byteview source, long first, long length) {
    long[17] prefix = new long[17](
      95,
      95,
      119,
      104,
      101,
      101,
      108,
      101,
      114,
      95,
      105,
      109,
      112,
      111,
      114,
      116,
      95
    );
    long offset = 0;
    while (offset + PREFIX < length + 1) limit MAX_SOURCE_BYTES {
      if (source[first + offset] == 95) {
        long matched = 1;
        while (matched < PREFIX) limit PREFIX {
          if (source[first + offset + matched] != prefix[matched]) {
            break;
          }

          matched += 1;
        }

        assert(matched < PREFIX);
      }

      offset += 1;
    }
  }

  /// Counts the suffix shared by generated callable and nominal names.
  public long importedTargetDigits(long target) {
    assert(aggregateWindow(target, 1, MAX_CALLABLES));
    long digits = 1;
    while (9 < target) limit 3 {
      target = target / 10;
      digits += 1;
    }

    return digits;
  }

  /// Fills the digit window backwards so row zero also has one digit.
  public long writeImportedTarget(long target, borrow mut bytes output, long cursor) {
    long width = importedTargetDigits(target);
    assert(aggregateWindow(cursor, width, bufferLength(output)));
    long end = cursor + width;
    while (0 < width) limit 4 {
      width -= 1;
      setByte(output, cursor + width, target % 10 + 48);
      target = target / 10;
    }

    return end;
  }

  /// Gives both source writers the exact replacement width for one call.
  public long importedCallWidth(long target) {
    return PREFIX + importedTargetDigits(target);
  }

  private long writeStubName(long target, borrow mut bytes output, long cursor) {
    assert(aggregateWindow(cursor, importedCallWidth(target), bufferLength(output)));
    writeAscii(output, cursor, "__wheeler_import_");
    return writeImportedTarget(target, output, cursor + PREFIX);
  }

  /// Checks source-relative call coordinates before adding any archive base.
  public long importedCallEnd(long previous, long start, long width, long length) {
    assert(-1 < previous);
    assert((start < previous) == false);
    assert(0 < width);
    assert(aggregateWindow(start, width, length));
    return start + width;
  }

  /// Copies one unchanged source run inside the 32 KiB rewrite window.
  public long copyImportedSource(
    borrow byteview source,
    long start,
    long length,
    borrow mut bytes output,
    long cursor
  ) {
    assert(aggregateWindow(start, length, bufferLength(source)));
    assert(bufferLength(output) < MAX_SOURCE_BYTES + 1);
    assert(aggregateWindow(cursor, length, bufferLength(output)));
    long offset = 0;
    while (offset < length) limit MAX_SOURCE_BYTES {
      setByte(output, cursor + offset, source[start + offset]);
      offset += 1;
    }

    return cursor + length;
  }

  // Consume each range once in source order. The bitmap collects repeated
  // calls to the same target for a single declaration in product order.
  private long rewrite(
    borrow byteview source,
    long base,
    long length,
    long count,
    borrow mut words calls,
    borrow mut bytes selected,
    borrow mut bytes staged
  ) {
    long end = 0;
    long cursor = 0;
    long row = 0;
    while (row < count) limit MAX_CALLS {
      long start = calls[row];
      long next = importedCallEnd(end, start, calls[256 + row], length);
      long target = calls[768 + row];
      cursor = copyImportedSource(source, base + end, start - end, staged, cursor);
      cursor = writeStubName(target, staged, cursor);
      setByte(selected, target, 1);
      end = next;
      row += 1;
    }

    cursor = copyImportedSource(source, base + end, length - end, staged, cursor);
    while (0 < cursor) limit MAX_SOURCE_BYTES {
      cursor -= 1;
      if (staged[cursor] == 125) {
        return cursor;
      }
    }

    assert(false);
    return 0;
  }

  private long writeStorage(long type, borrow mut bytes output, long cursor) {
    if (type == TYPE_REGION) {
      writeAscii(output, cursor, "region");
      return cursor + 6;
    }

    if (type == TYPE_WORDS) {
      writeAscii(output, cursor, "words");
      return cursor + 5;
    }

    if (type == TYPE_BYTES) {
      writeAscii(output, cursor, "bytes");
      return cursor + 5;
    }

    if (type == TYPE_LONG_MAP) {
      writeAscii(output, cursor, "longmap");
      return cursor + 7;
    }

    if (type == TYPE_UTF8) {
      writeAscii(output, cursor, "utf8");
      return cursor + 4;
    }

    assert(type == TYPE_BYTE_VIEW);
    writeAscii(output, cursor, "byteview");
    return cursor + 8;
  }

  private long writeType(long type, long mode, borrow mut bytes output, long cursor) {
    assert(sourceParameterModeValid(type, /* compound= */ false, mode));
    if (mode == 1) {
      writeAscii(output, cursor, "borrow ");
      cursor += 7;
    }

    if (mode == 2) {
      writeAscii(output, cursor, "borrow mut ");
      cursor += 11;
    }

    if (type == 0) {
      writeAscii(output, cursor, "void");
      return cursor + 4;
    }

    if (type == TYPE_SIGNED) {
      writeAscii(output, cursor, "long");
      return cursor + 4;
    }

    if (type == TYPE_BOOLEAN) {
      writeAscii(output, cursor, "boolean");
      return cursor + 7;
    }

    if (type == TYPE_DONE) {
      writeAscii(output, cursor, "Done");
      return cursor + 4;
    }

    return writeStorage(type, output, cursor);
  }

  // Both lists must use identical ordinals. Only the declaration includes
  // types. Void belongs to a result and cannot occupy an argument slot.
  private long parameters(
    boolean declaration,
    long first,
    long count,
    borrow mut words types,
    borrow mut words modes,
    borrow mut bytes output,
    long cursor
  ) {
    setByte(output, cursor, 40);
    cursor += 1;
    long index = 0;
    while (index < count) limit MAX_PARAMETERS {
      if (0 < index) {
        writeAscii(output, cursor, ", ");
        cursor += 2;
      }

      if (declaration) {
        long row = first + index;
        assert(0 < types[row]);
        cursor = writeType(types[row], modes[row], output, cursor);
        setByte(output, cursor, 32);
        cursor += 1;
      }

      setByte(output, cursor, 112);
      cursor = writeImportedTarget(index, output, cursor + 1);
      index += 1;
    }

    setByte(output, cursor, 41);
    return cursor + 1;
  }

  private long declaration(
    long target,
    long effect,
    long first,
    long count,
    long result,
    borrow mut words types,
    borrow mut words modes,
    borrow mut bytes output,
    long cursor
  ) {
    assert(aggregateWindow(first, count, PARAMETER_ROWS));
    assert(count < MAX_PARAMETERS + 1);
    writeAscii(output, cursor, " private ");
    cursor += 9;
    if (effect == 2) {
      writeAscii(output, cursor, "rev ");
      cursor += 4;
    } else {
      if (effect == 4) {
        writeAscii(output, cursor, "coherent ");
        cursor += 9;
      } else {
        assert(effect == 0);
      }
    }

    cursor = writeType(result, /* mode= */ 0, output, cursor);
    setByte(output, cursor, 32);
    cursor = writeStubName(target, output, cursor + 1);
    cursor = parameters(true, first, count, types, modes, output, cursor);
    writeAscii(output, cursor, " { ");
    cursor += 3;
    if (result != 0) {
      writeAscii(output, cursor, "return ");
      cursor += 7;
    }

    cursor = writeStubName(target, output, cursor);
    cursor = parameters(false, first, count, types, modes, output, cursor);
    writeAscii(output, cursor, "; }");
    return cursor + 3;
  }

  /// Copies one local class and appends one signature-only stub per imported target.
  public ImportedCallableStubPlan writeImportedCallableStubs(
    borrow byteview sourceArchive,
    long sourceStart,
    long sourceLength,
    long callCount,
    borrow mut words callRows,
    borrow mut words callableEffects,
    borrow mut words callableFirstParameters,
    borrow mut words callableParameterCounts,
    borrow mut words callableResultTypes,
    borrow mut words parameterTypes,
    borrow mut words parameterModes,
    borrow mut bytes output
  ) {
    assert(aggregateWindow(sourceStart, sourceLength, bufferLength(sourceArchive)));
    assert(0 < sourceLength);
    assert(sourceLength < MAX_SOURCE_BYTES + 1);
    assert(aggregateWindow(0, callCount, MAX_CALLS));
    assert(bufferLength(callRows) == 4 * MAX_CALLS);
    assert(bufferLength(callableEffects) == MAX_CALLABLES);
    assert(bufferLength(callableFirstParameters) == MAX_CALLABLES);
    assert(bufferLength(callableParameterCounts) == MAX_CALLABLES);
    assert(bufferLength(callableResultTypes) == MAX_CALLABLES);
    assert(bufferLength(parameterTypes) == PARAMETER_ROWS);
    assert(bufferLength(parameterModes) == PARAMETER_ROWS);
    assert(bufferLength(output) == MAX_SOURCE_BYTES);
    requireNamespace(sourceArchive, sourceStart, sourceLength);

    region scratch = new region(/* bytes= */ 36864, /* allocations= */ 2);
    bytes staged = allocateBytes(scratch, MAX_SOURCE_BYTES);
    bytes selected = allocateBytes(scratch, MAX_CALLABLES);
    long cursor = rewrite(
      sourceArchive,
      sourceStart,
      sourceLength,
      callCount,
      callRows,
      selected,
      staged
    );
    long count = 0;
    long target = 0;
    while (target < MAX_CALLABLES) limit MAX_CALLABLES {
      if (selected[target] == 1) {
        cursor = declaration(
          target,
          callableEffects[target],
          callableFirstParameters[target],
          callableParameterCounts[target],
          callableResultTypes[target],
          parameterTypes,
          parameterModes,
          staged,
          cursor
        );
        count += 1;
      }

      target += 1;
    }

    assert(cursor < MAX_SOURCE_BYTES - 2);
    writeAscii(staged, cursor, " } ");
    cursor = copyImportedSource(staged, 0, cursor + 3, output, 0);
    drop(selected);
    drop(staged);
    drop(scratch);
    return new ImportedCallableStubPlan(cursor, count);
  }
}
