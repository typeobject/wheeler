//! Emits one classical source module from composed callable products.

module wheeler.compiler.closure.source_module_product_artifact;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_global_section;
import wheeler.compiler.closure.source_product_artifact;
import wheeler.compiler.encoding;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.type_codes;

classical class SourceModuleProductArtifact {
  private const long ARTIFACT_BYTES = 32768;
  private const long MAX_CALLABLES = 64;
  private const long MAX_STRINGS = 256;
  private const long SECTION_ROWS = 64;
  private const long SECTION_BYTES = ARTIFACT_BYTES + SECTION_ROWS * 2 * ENCODING_WIDTH_U64;
  private const long NO_INVERSE = 4294967295;

  // Local descriptors precede verifier stubs. A library also needs a final
  // synthetic entry. The linker drops this whole suffix after verification.
  private record Layout(long locals, long targets, long functions, long entry) {}

  private record Cursor(long types, long code) {}

  private Layout layout(long count, long stubs, long entry, borrow mut words results) {
    assert(-1 < count);
    assert(count < MAX_CALLABLES + 1);
    assert(-1 < stubs);
    assert(stubs < MAX_CALLABLES - count + 1);
    assert(-2 < entry);
    assert(entry < count);
    assert(bufferLength(results) == MAX_CALLABLES);

    long targets = count + stubs;
    if (entry < 0) {
      // The synthetic library entry also occupies one local descriptor.
      assert(targets < MAX_CALLABLES);
      return new Layout(count, targets, targets + 1, targets);
    }

    assert(results[entry] == 0);
    return new Layout(count, targets, targets, entry);
  }

  private void word(borrow mut bytes output, long cursor, long value) {
    assert(writeUnsignedLittleEndian(output, cursor, value, 4) == cursor + 4);
  }

  private long hexDigit(long value) {
    if (value < 10) {
      return value + 48;
    }

    return value + 87;
  }

  private long writeStrings(
    borrow byteview strings,
    long bytesUsed,
    long count,
    long stubs,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes output,
    long start
  ) {
    assert(-1 < bytesUsed);
    assert(bytesUsed < bufferLength(strings) + 1);
    assert(0 < count);
    assert(count < MAX_STRINGS - stubs + 1);
    assert(bufferLength(starts) == MAX_STRINGS);
    assert(bufferLength(lengths) == MAX_STRINGS);

    word(output, start, count + stubs);
    long cursor = start + 4;
    long row = 0;
    while (row < count) limit MAX_STRINGS {
      long offset = starts[row];
      long length = lengths[row];
      assert(artifactRange(offset, length, bytesUsed));
      word(output, cursor, length);
      cursor += 4;

      long index = 0;
      while (index < length) limit ARTIFACT_BYTES {
        setByte(output, cursor, strings[offset + index]);
        cursor += 1;
        index += 1;
      }

      row += 1;
    }

    // The stub suffix ~00 through ~3f sorts after all source identifiers.
    long stub = 0;
    while (stub < stubs) limit MAX_CALLABLES {
      word(output, cursor, 3);
      setByte(output, cursor + 4, 126);
      setByte(output, cursor + 5, hexDigit(stub / 16));
      setByte(output, cursor + 6, hexDigit(stub % 16));
      cursor += 7;
      stub += 1;
    }

    return cursor - start;
  }

  private long preamble(
    Layout plan,
    long name,
    long globalCount,
    long firstGlobal,
    borrow mut words globals,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes output,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    assert(-1 < name);
    assert(name < stringCount);
    ModuleManifestProduct manifest = new ModuleManifestProduct(
      name,
      plan.entry,
      /* maxHistory= */ 4000000,
      /* kind= */ 0,
      /* maxStepsLow= */ 4000000,
      /* maxStepsHigh= */ 0
    );
    long cursor = writeModuleManifestProduct(manifest, output, 0);
    set(starts, 0, 0);
    set(lengths, 0, cursor);

    long names = writeStrings(
      strings,
      stringBytes,
      stringCount,
      plan.targets - plan.locals,
      stringStarts,
      stringLengths,
      output,
      cursor
    );
    set(starts, 1, cursor);
    set(lengths, 1, names);
    cursor += names;

    long types = writeSourceGlobalTypeSection(
      globalCount,
      firstGlobal,
      globals,
      stringCount,
      output,
      cursor
    );
    set(starts, 2, cursor);
    set(lengths, 2, types);
    cursor += types;

    // This pass handles primitive signatures, so the variant table is empty.
    word(output, cursor, 0);
    set(starts, 3, cursor);
    set(lengths, 3, 4);
    return cursor + 4;
  }

  private long resultFlags(long result, long effect) {
    if (effect != 0) {
      assert(effect == MEMBER_REV);
    }

    if (result == 0) {
      return 0;
    }

    if (result != TYPE_SIGNED) {
      assert(result == TYPE_BOOLEAN);
    }

    // Forward verification sees the result slot first. The inverse pass
    // sets the reversible flag when it inserts the matching inverse body.
    if (effect == MEMBER_REV) {
      return 12;
    }

    return 4;
  }

  private Cursor writeLocals(
    Layout plan,
    long start,
    long stringCount,
    borrow mut words effects,
    borrow mut words callables,
    borrow mut words parameters,
    borrow mut words results,
    borrow mut words names,
    long typeCount,
    borrow mut words types,
    long codeLength,
    borrow mut bytes output
  ) {
    assert(bufferLength(callables) == 5 * MAX_CALLABLES);
    assert(bufferLength(parameters) == MAX_CALLABLES);
    assert(bufferLength(names) == MAX_CALLABLES);
    assert(-1 < typeCount);
    assert(typeCount < 4097);
    assert(bufferLength(types) == 12288);

    long base = start + plan.functions * DESCRIPTOR_BYTES;
    long code = 0;
    long localRow = 0;
    long type = 0;
    long row = 0;
    while (row < plan.locals) limit MAX_CALLABLES {
      long length = callables[64 + row];
      long locals = callables[256 + row];
      assert(callables[row] == code);
      assert(0 < length);
      assert(length < codeLength - code + 1);
      assert(callables[192 + row] == localRow);
      assert(-1 < parameters[row]);
      assert(parameters[row] < locals + 1);
      assert(locals < 257);
      assert(locals < typeCount - localRow + 1);
      assert(-1 < names[row]);
      assert(names[row] < stringCount);

      long result = results[row];
      long flags = resultFlags(result, effects[row]);
      long descriptor = start + row * DESCRIPTOR_BYTES;
      assert(
        writeFunctionDescriptor(
          output,
          descriptor,
          row,
          names[row],
          code,
          length,
          flags,
          NO_INVERSE,
          0,
          parameters[row],
          locals,
          type
        ) == descriptor + DESCRIPTOR_BYTES
      );
      code += length;

      // Results prefix the serialized types. Only frame locals consume
      // source type rows, which are numbered separately in each function.
      if (0 < result) {
        word(output, base + type * 4, result);
        type += 1;
      }

      long local = 0;
      while (local < locals) limit 256 {
        assert(types[localRow] == row);
        assert(types[4096 + localRow] == local);
        word(output, base + type * 4, types[8192 + localRow]);
        type += 1;
        localRow += 1;
        local += 1;
      }

      row += 1;
    }

    assert(code == codeLength);
    assert(localRow == typeCount);
    return new Cursor(type, code);
  }

  // A stub needs a type-correct return. Signed results use one constant.
  // Boolean results compare two constants in three generated locals.
  private long stubLocals(long result) {
    if (result == 0) {
      return 0;
    }

    if (result == TYPE_SIGNED) {
      return 1;
    }

    assert(result == TYPE_BOOLEAN);
    return 3;
  }

  private long stubBytes(long result) {
    if (result == 0) {
      return 8;
    }

    if (result == TYPE_SIGNED) {
      return 24 + 16;
    }

    assert(result == TYPE_BOOLEAN);
    return 24 * 2 + 32 + 16;
  }

  private Cursor writeStub(
    long row,
    long name,
    long first,
    long count,
    borrow mut words types,
    long result,
    long effect,
    Cursor before,
    long start,
    long base,
    borrow mut bytes output
  ) {
    assert(-1 < first);
    assert(-1 < count);
    assert(count < SOURCE_CALL_ARITY_LIMIT + 1);
    assert(count < 16384 - first + 1);

    long flags = resultFlags(result, effect);
    long length = stubBytes(result);
    long generated = stubLocals(result);
    long inverse = NO_INVERSE;
    long inverseBytes = 0;
    if (effect == MEMBER_REV) {
      assert(result == 0);
      flags = 1;
      inverse = before.code + length;
      inverseBytes = length;
    }

    long descriptor = start + row * DESCRIPTOR_BYTES;
    assert(
      writeFunctionDescriptor(
        output,
        descriptor,
        row,
        name,
        before.code,
        length,
        flags,
        inverse,
        inverseBytes,
        count,
        count + generated,
        before.types
      ) == descriptor + DESCRIPTOR_BYTES
    );

    long type = before.types;
    if (0 < result) {
      word(output, base + type * 4, result);
      type += 1;
    }

    long parameter = 0;
    while (parameter < count) limit SOURCE_CALL_ARITY_LIMIT {
      word(output, base + type * 4, types[first + parameter]);
      type += 1;
      parameter += 1;
    }

    long local = 0;
    while (local < generated) limit 3 {
      long code = TYPE_SIGNED;
      if (local == 2) {
        code = TYPE_BOOLEAN;
      }

      word(output, base + type * 4, code);
      type += 1;
      local += 1;
    }

    return new Cursor(type, before.code + length + inverseBytes);
  }

  private Cursor writeSuffix(
    Layout plan,
    Cursor before,
    long start,
    long stringCount,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words parameters,
    borrow mut words results,
    borrow mut words effects,
    borrow mut bytes output
  ) {
    assert(bufferLength(first) == 4096);
    assert(bufferLength(counts) == 4096);
    assert(bufferLength(parameters) == 16384);
    assert(bufferLength(results) == 4096);
    long base = start + plan.functions * DESCRIPTOR_BYTES;
    long row = plan.locals;
    Cursor cursor = before;
    while (row < plan.targets) limit MAX_CALLABLES {
      cursor = writeStub(
        row,
        stringCount + row - plan.locals,
        first[row],
        counts[row],
        parameters,
        results[row],
        effects[row],
        cursor,
        start,
        base,
        output
      );
      row += 1;
    }

    if (plan.targets < plan.functions) {
      long descriptor = start + plan.entry * DESCRIPTOR_BYTES;
      assert(
        writeFunctionDescriptor(
          output,
          descriptor,
          plan.entry,
          /* name= */ 0,
          cursor.code,
          /* forwardLength= */ 8,
          /* flags= */ 0,
          NO_INVERSE,
          /* inverseLength= */ 0,
          /* parameterCount= */ 0,
          /* localCount= */ 0,
          cursor.types
        ) == descriptor + DESCRIPTOR_BYTES
      );
      return new Cursor(cursor.types, cursor.code + 8);
    }

    return cursor;
  }

  private long writeStubCode(borrow mut bytes output, long cursor, long base, long result) {
    if (result == 0) {
      return writeInstructionHeader(output, cursor, OPCODE_RETURN, INSTRUCTION_FORM_NULLARY);
    }

    cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, base, 0);
    if (result == TYPE_BOOLEAN) {
      cursor = writeBinary(output, cursor, OPCODE_LOCAL_CONST, base + 1, 0);
      cursor = writeTernary(output, cursor, OPCODE_LOCAL_EQ, base + 2, base, base + 1);
    }

    return writeUnary(output, cursor, OPCODE_RETURN_VALUE, base + stubLocals(result) - 1);
  }

  private void writeCode(
    Layout plan,
    long start,
    long length,
    borrow byteview code,
    long codeLength,
    borrow mut words counts,
    borrow mut words results,
    borrow mut words effects,
    borrow mut bytes output
  ) {
    assert(artifactRange(start, length, bufferLength(output)));
    long index = 0;
    while (index < codeLength) limit ARTIFACT_BYTES {
      setByte(output, start + index, code[index]);
      index += 1;
    }

    long cursor = start + codeLength;
    long row = plan.locals;
    while (row < plan.targets) limit MAX_CALLABLES {
      long next = writeStubCode(output, cursor, counts[row], results[row]);
      assert(next == cursor + stubBytes(results[row]));
      cursor = next;
      if (effects[row] == MEMBER_REV) {
        cursor = writeStubCode(output, cursor, counts[row], results[row]);
      }

      row += 1;
    }

    if (plan.targets < plan.functions) {
      cursor = writeInstructionHeader(output, cursor, OPCODE_HALT, INSTRUCTION_FORM_NULLARY);
    }

    assert(cursor == start + length);
  }

  /// Builds one local-only canonical artifact.
  public SourceProductArtifactPlan publishClassicalSourceModuleArtifact(
    long entryCallable,
    long classNameId,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long callableCount,
    borrow mut words callableRows,
    borrow mut words parameterCounts,
    borrow mut words functionResultTypes,
    borrow mut words functionNameIds,
    long localTypeCount,
    borrow mut words localTypes,
    borrow byteview code,
    long codeLength,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    region emptyStubs = new region(/* bytes= */ 262144, /* allocations= */ 5);
    words first = allocate(emptyStubs, 4096);
    words counts = allocate(emptyStubs, 4096);
    words types = allocate(emptyStubs, 16384);
    words results = allocate(emptyStubs, 4096);
    words effects = allocate(emptyStubs, 4096);
    SourceProductArtifactPlan result = publishClassicalSourceModuleArtifactWithStubs(
      entryCallable,
      /* relocationCount= */ 0,
      classNameId,
      globalCount,
      globalProductStart,
      globals,
      callableCount,
      /* stubCount= */ 0,
      first,
      counts,
      types,
      results,
      effects,
      callableRows,
      parameterCounts,
      functionResultTypes,
      functionNameIds,
      localTypeCount,
      localTypes,
      code,
      codeLength,
      strings,
      stringBytes,
      stringCount,
      stringStarts,
      stringLengths,
      output,
      identity
    );

    drop(effects);
    drop(results);
    drop(types);
    drop(counts);
    drop(first);
    drop(emptyStubs);
    return result;
  }

  /// Writes the verified forward artifact. The effect table contains the
  /// local prefix followed by the imported targets this module calls.
  public SourceProductArtifactPlan publishClassicalSourceModuleArtifactWithStubs(
    long entryCallable,
    long relocationCount,
    long classNameId,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    long callableCount,
    long stubCount,
    borrow mut words stubParameterStarts,
    borrow mut words stubParameterCounts,
    borrow mut words stubParameterTypes,
    borrow mut words stubResultTypes,
    borrow mut words effects,
    borrow mut words callableRows,
    borrow mut words parameterCounts,
    borrow mut words functionResultTypes,
    borrow mut words functionNameIds,
    long localTypeCount,
    borrow mut words localTypes,
    borrow byteview code,
    long codeLength,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    Layout plan = layout(callableCount, stubCount, entryCallable, functionResultTypes);
    assert(bufferLength(effects) == 4096);
    assert(artifactRange(0, codeLength, bufferLength(code)));
    assert(codeLength < ARTIFACT_BYTES);
    if (-1 < entryCallable) {
      assert(effects[entryCallable] == 0);
    }

    region work = new region(/* bytes= */ SECTION_BYTES, /* allocations= */ 3);
    bytes sections = allocateBytes(work, ARTIFACT_BYTES);
    words starts = allocate(work, SECTION_ROWS);
    words lengths = allocate(work, SECTION_ROWS);
    long start = preamble(
      plan,
      classNameId,
      globalCount,
      globalProductStart,
      globals,
      strings,
      stringBytes,
      stringCount,
      stringStarts,
      stringLengths,
      sections,
      starts,
      lengths
    );

    word(sections, start, plan.functions);
    Cursor local = writeLocals(
      plan,
      start + 4,
      stringCount,
      effects,
      callableRows,
      parameterCounts,
      functionResultTypes,
      functionNameIds,
      localTypeCount,
      localTypes,
      codeLength,
      sections
    );
    Cursor end = writeSuffix(
      plan,
      local,
      start + 4,
      stringCount,
      stubParameterStarts,
      stubParameterCounts,
      stubParameterTypes,
      stubResultTypes,
      effects,
      sections
    );
    long length = 4 + plan.functions * DESCRIPTOR_BYTES + end.types * 4;
    set(starts, 4, start);
    set(lengths, 4, length);

    start += length;
    writeCode(
      plan,
      start,
      end.code,
      code,
      codeLength,
      stubParameterCounts,
      stubResultTypes,
      effects,
      sections
    );
    set(starts, 5, start);
    set(lengths, 5, end.code);

    SourceProductArtifactPlan result = publishSourceProductArtifact(
      relocationCount,
      sections,
      start + end.code,
      /* sectionCount= */ 6,
      starts,
      lengths,
      output,
      identity
    );
    drop(lengths);
    drop(starts);
    drop(sections);
    drop(work);
    return result;
  }
}
