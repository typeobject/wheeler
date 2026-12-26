//! Compiles one source in the bootstrap profile to canonical Wheeler bytecode.

module wheeler.compiler.compiler_core;

import wheeler.compiler.closure.aggregate_constructor_targets;
import wheeler.compiler.closure.aggregate_expression_projection;
import wheeler.compiler.closure.aggregate_expression_temporaries;
import wheeler.compiler.closure.aggregate_frontend_bindings;
import wheeler.compiler.closure.aggregate_instruction_composition;
import wheeler.compiler.closure.aggregate_instruction_products;
import wheeler.compiler.closure.aggregate_placeholder_placements;
import wheeler.compiler.closure.aggregate_projection_targets;
import wheeler.compiler.closure.aggregate_resolved_operands;
import wheeler.compiler.closure.aggregate_source_owners;
import wheeler.compiler.closure.callable_coordinate_products;
import wheeler.compiler.closure.callable_instruction_prefixes;
import wheeler.compiler.closure.callable_return_products;
import wheeler.compiler.closure.counted_local_nominal_carriers;
import wheeler.compiler.closure.local_nominal_carrier_projections;
import wheeler.compiler.closure.local_nominal_carriers;
import wheeler.compiler.closure.local_nominal_references;
import wheeler.compiler.closure.loop_back_edge_products;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.loop_call_products;
import wheeler.compiler.closure.loop_instruction_products;
import wheeler.compiler.closure.loop_local_type_products;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.closure.ownership_checked_body_archive;
import wheeler.compiler.closure.primitive_placeholder_projection;
import wheeler.compiler.closure.resolved_aggregate_operations;
import wheeler.compiler.closure.resolved_loop_body_products;
import wheeler.compiler.closure.resolved_loop_products;
import wheeler.compiler.closure.source_call_argument_products;
import wheeler.compiler.closure.source_call_instruction_products;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.closure.source_callable_type_products;
import wheeler.compiler.closure.source_loop_products;
import wheeler.compiler.closure.source_module_call_products;
import wheeler.compiler.closure.source_ownership_products;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.core_local_types;
import wheeler.compiler.core_parsing;
import wheeler.compiler.encoding;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.fixed_array_types;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_owners;
import wheeler.compiler.helper_signatures;
import wheeler.compiler.helper_source_types;
import wheeler.compiler.ir;
import wheeler.compiler.library_strings;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.local_type_encoding;
import wheeler.compiler.module_headers;
import wheeler.compiler.named_return_arithmetic_kinds;
import wheeler.compiler.opcodes;
import wheeler.compiler.parser;
import wheeler.compiler.program_codegen;
import wheeler.compiler.resolved_long_operations;
import wheeler.compiler.result_slot_codegen;
import wheeler.compiler.statement_opcodes;
import wheeler.compiler.string_table;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;
import wheeler.compiler.verifier;
import wheeler.lexer.scanner;

classical class CompilerCore {
  // The entry reuses the statement table after each helper has moved its
  // rows into the IR. The last two words hold the module name range.
  private const long MAX_PROGRAM_RESOLUTION_STARTS = MAX_MINIMAL_STATEMENTS
    + MAX_SCALAR_HELPER_PARAMETERS;
  private const long COMPILER_PARSE_ARENA_BYTES = 3 * MAX_COMPILER_TOKENS * 8
    + MAX_PROGRAM_RESOLUTION_STARTS * 8 + 16;
  private const long NO_INVERSE = 4294967295;

  /// The caller needs the final byte count and the start of the code section.
  public record CoreCompilation(long length, long codeStart) {}

  /// Compile a single source with no imported helpers.
  public CoreCompilation compileMinimalCore(borrow utf8 source, borrow mut bytes output) {
    return compileMinimalCoreWithHelperOwners(source, output, noHelperOwners());
  }

  /// All imported helpers in this source come from the same module.
  public CoreCompilation compileMinimalCoreWithHelperOwner(
    borrow utf8 source,
    borrow mut bytes output,
    long ownerStart,
    long ownerLength,
    long helperCount
  ) {
    HelperOwner owner = importedHelperOwner(ownerStart, ownerLength, helperCount);
    return compileMinimalCoreWithHelperOwners(source, output, oneHelperOwner(owner));
  }

  /// Resolve helper names against their original modules after flattening.
  public CoreCompilation compileMinimalCoreWithHelperOwners(
    borrow utf8 source,
    borrow mut bytes output,
    HelperOwners owners
  ) {
    assert(helperOwnerRangesValid(owners, bufferLength(source)));

    region arena = new region(/* bytes= */ COMPILER_PARSE_ARENA_BYTES, /* allocations= */ 5);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words starts = allocate(arena, MAX_COMPILER_TOKENS);
    words lengths = allocate(arena, MAX_COMPILER_TOKENS);
    words statementStarts = allocate(arena, MAX_PROGRAM_RESOLUTION_STARTS);
    words moduleRange = allocate(arena, 2);

    MinimalProgramResult parsed = parseSource(
      source,
      kinds,
      starts,
      lengths,
      statementStarts,
      moduleRange
    );
    SourceRange moduleName = new SourceRange(moduleRange[0], moduleRange[1]);

    // The parser records byte ranges in the source. Once we have the module
    // name, the writer can use those ranges without keeping any token columns.
    drop(moduleRange);
    drop(statementStarts);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(arena);

    match (parsed) {
      case MinimalProgramResult.Error(long offset) {
        assert(false);
        return new CoreCompilation(0, 0);
      }
      case MinimalProgramResult.Value(MinimalProgram program) {
        return emitProgram(source, output, owners, moduleName, program);
      }
    }
  }

  // The parser expects the class at token zero. Move the tokens past the
  // module header, keeping their byte offsets relative to the original source.
  private MinimalProgramResult parseSource(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words statementStarts,
    borrow mut words moduleRange
  ) {
    ScanResult scanned = scan(source, kinds, starts, lengths);
    match (scanned) {
      case ScanResult.Error(ScanDiagnostic diagnostic) {
        return new MinimalProgramResult.Error(diagnostic.offset);
      }
      case ScanResult.Value(long count) {
        long tokens = compactCompilerTokens(kinds, starts, lengths, count);
        long body = moduleBodyStart(source, kinds, starts, lengths, moduleRange, tokens);
        if (body < 0) {
          return new MinimalProgramResult.Error(0);
        }

        long remaining = discardLeadingTokens(kinds, starts, lengths, body, tokens);
        return parseMinimalProgram(source, kinds, starts, lengths, statementStarts, remaining);
      }
    }
  }

  // A result type precedes the locals in the type table. It occupies one
  // word there even when the function returns through a pair of local slots.
  private record HelperLayout(
    long locals,
    long forwardLength,
    long inverseLength,
    long flags,
    long resultTypes
  ) {}

  private long resultSlotLength(long opcode) {
    if (returnLocalBinaryStatement(opcode)) {
      return RESULT_SLOT_BINARY_BODY_LENGTH;
    }

    if (returnLocalPairStatement(opcode)) {
      return RESULT_SLOT_BINARY_BODY_LENGTH;
    }

    if (resolvedLocalLongBinary(opcode)) {
      return RESULT_SLOT_BINARY_BODY_LENGTH;
    }

    if (resolvedLocalLongPair(opcode)) {
      return RESULT_SLOT_BINARY_BODY_LENGTH;
    }

    return RESULT_SLOT_BODY_LENGTH;
  }

  private HelperLayout measureHelper(HelperBody body) {
    // Each reversible helper has a second body of the same size. A void
    // helper updates state directly. A value helper fills a tag and payload.
    if (body.kind == HELPER_REVERSIBLE) {
      long updateLength = 8 + body.statementCount * 24;
      return new HelperLayout(0, updateLength, updateLength, HELPER_REVERSIBLE, 0);
    }

    if (resultSlotHelper(body.kind)) {
      long slotLength = resultSlotLength(body.opcodes[body.resultStatement]);
      long slotLocals = body.parameterCount + RESULT_SLOT_LOCAL_COUNT;
      return new HelperLayout(
        slotLocals,
        slotLength,
        slotLength,
        RESULT_SLOT_FUNCTION_FLAGS,
        1
      );
    }

    long locals = body.parameterCount;
    long length = 0;
    long statement = 0;
    while (statement < body.statementCount) limit MAX_MINIMAL_STATEMENTS {
      long opcode = body.opcodes[statement];
      locals += statementLocalCount(opcode);
      length += statementCodeLength(opcode);
      statement += 1;
    }

    // A value return already has an opcode in the statement sequence.
    // Only a void helper needs a trailing return instruction.
    if (body.kind == HELPER_VOID) {
      return new HelperLayout(locals, length + 8, 0, 0, 0);
    }

    return new HelperLayout(locals, length, 0, 4, 1);
  }

  private record FunctionLayout(
    long entryLocals,
    long entryLength,
    long functionsLength,
    long codeLength,
    boolean resultSlot
  ) {}

  private FunctionLayout measureFunctions(MinimalProgram program) {
    HelperBody first = helperAt(program, 0);
    boolean resultSlot = resultSlotHelper(first.kind);

    // Every entry ends with HALT. A reversible call has a matching inverse
    // call. Result-slot calls already appear in the statement sequence.
    long entryLength = 8;
    if (resultSlot == false) {
      entryLength += program.helperCallCount * 16;
      if (first.kind == HELPER_REVERSIBLE) {
        entryLength += program.helperCallCount * 16;
      }
    }

    long entryLocals = 0;
    long statement = 0;
    while (statement < program.statementCount) limit MAX_MINIMAL_STATEMENTS {
      long opcode = program.statementOpcodes[statement];
      if (resultSlot) {
        entryLocals += resultSlotEntryLocalCount(opcode);
        entryLength += resultSlotEntryCodeLength(opcode);
      } else {
        entryLocals += statementLocalCount(opcode);
        entryLength += statementCodeLength(opcode);
      }

      statement += 1;
    }

    long types = entryLocals;
    long codeLength = entryLength;
    long helper = 0;
    while (helper < program.helperCount) limit MAX_SCALAR_HELPERS {
      HelperLayout layout = measureHelper(helperAt(program, helper));
      types += layout.locals + layout.resultTypes;
      codeLength += layout.forwardLength + layout.inverseLength;
      helper += 1;
    }

    // The function count precedes one descriptor per helper and the entry.
    // The type table follows all the descriptors in the same order.
    long functionsLength = 4 + (program.helperCount + 1) * 40 + types * 4;
    return new FunctionLayout(
      entryLocals,
      entryLength,
      functionsLength,
      codeLength,
      resultSlot
    );
  }

  private record Sections(
    long count,
    long manifest,
    long strings,
    long types,
    long typesLength,
    long variants,
    long functions,
    long code,
    long proof,
    long fileLength
  ) {}

  // The directory records unpadded lengths. Round up only when finding
  // the start of the next section or the end of the file.
  private Sections planSections(
    MinimalProgram program,
    long stringsLength,
    long arrayTypeCount,
    FunctionLayout layout
  ) {
    long count = 6 + program.proofCount;
    long manifest = align8(40 + count * 32);
    long strings = align8(manifest + 24);
    long types = align8(strings + stringsLength);
    long typesLength = 16 + program.globalCount * 16 + arrayTypeCount * 12;
    long variants = align8(types + typesLength);
    long functions = align8(variants + 4);
    long code = align8(functions + layout.functionsLength);
    long proof = align8(code + layout.codeLength);

    long fileLength = proof;
    if (program.proofCount == 1) {
      fileLength = align8(proof + 28);
    }

    return new Sections(
      count,
      manifest,
      strings,
      types,
      typesLength,
      variants,
      functions,
      code,
      proof,
      fileLength
    );
  }

  private void writeHeader(
    borrow mut bytes output,
    Sections sections,
    long stringsLength,
    FunctionLayout layout
  ) {
    writeAscii(output, 0, "WHEELBC");
    long cursor = 8;
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, ENCODING_WIDTH_U16);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U16);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, sections.fileLength, ENCODING_WIDTH_U64);
    cursor = writeUnsignedLittleEndian(output, cursor, sections.count, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 32, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 40, ENCODING_WIDTH_U64);

    cursor = writeDirectoryEntry(output, cursor, 1, sections.manifest, 24);
    cursor = writeDirectoryEntry(output, cursor, 2, sections.strings, stringsLength);
    cursor = writeDirectoryEntry(output, cursor, 3, sections.types, sections.typesLength);
    cursor = writeDirectoryEntry(output, cursor, 4, sections.variants, 4);
    cursor = writeDirectoryEntry(output, cursor, 5, sections.functions, layout.functionsLength);
    cursor = writeDirectoryEntry(output, cursor, 6, sections.code, layout.codeLength);
    if (sections.count == 7) {
      cursor = writeDirectoryEntry(output, cursor, 10, sections.proof, 28);
    }

    assert(align8(cursor) == sections.manifest);
  }

  private long writeManifest(borrow mut bytes output, long cursor, long name, long entry) {
    cursor = writeUnsignedLittleEndian(output, cursor, name, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, entry, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 4000000, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U32);
    return writeUnsignedLittleEndian(output, cursor, /* value= */ 4000000, ENCODING_WIDTH_U64);
  }

  private long writeTypes(
    borrow mut bytes output,
    long cursor,
    MinimalProgram program,
    long globalIndex,
    long arrayTypeCount
  ) {
    cursor = writeUnsignedLittleEndian(output, cursor, program.globalCount, ENCODING_WIDTH_U32);
    if (program.globalCount == 1) {
      cursor = writeUnsignedLittleEndian(output, cursor, globalIndex, ENCODING_WIDTH_U32);
      cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, ENCODING_WIDTH_U32);
      cursor = writeSignedLittleEndian(output, cursor, program.initialValue, ENCODING_WIDTH_U64);
    }

    cursor = writeUnsignedLittleEndian(output, cursor, /* recordCount= */ 0, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, arrayTypeCount, ENCODING_WIDTH_U32);
    long arrayType = 0;
    while (arrayType < arrayTypeCount) limit MAX_NATIVE_FIXED_ARRAY_TYPES {
      cursor = writeUnsignedLittleEndian(output, cursor, arrayType, ENCODING_WIDTH_U32);
      cursor = writeUnsignedLittleEndian(output, cursor, TYPE_SIGNED, ENCODING_WIDTH_U32);
      cursor = writeUnsignedLittleEndian(
        output,
        cursor,
        programArrayTypeLength(program, arrayType),
        ENCODING_WIDTH_U32
      );
      arrayType += 1;
    }

    cursor = writeUnsignedLittleEndian(output, cursor, /* sliceCount= */ 0, ENCODING_WIDTH_U32);
    cursor = align8(cursor);
    cursor = writeUnsignedLittleEndian(
      output,
      cursor,
      /* variantCount= */ 0,
      ENCODING_WIDTH_U32
    );
    return align8(cursor);
  }

  // Code offsets count bytes. Type offsets count words. Advance both as
  // we write each helper so the entry starts just after the last helper.
  private long writeDescriptors(
    borrow mut bytes output,
    long cursor,
    MinimalProgram program,
    FunctionLayout layout,
    StringTablePlan names,
    LibraryStringPlan library
  ) {
    cursor = writeUnsignedLittleEndian(
      output,
      cursor,
      1 + program.helperCount,
      ENCODING_WIDTH_U32
    );

    long code = 0;
    long types = 0;
    long index = 0;
    while (index < program.helperCount) limit MAX_SCALAR_HELPERS {
      HelperBody body = helperAt(program, index);
      HelperLayout helper = measureHelper(body);
      long name = names.helperIndex;
      if (1 < program.helperCount) {
        name = library.helperIndices[index];
      }

      long inverse = NO_INVERSE;
      if (0 < helper.inverseLength) {
        inverse = code + helper.forwardLength;
      }

      cursor = writeFunctionDescriptor(
        output,
        cursor,
        index,
        name,
        code,
        helper.forwardLength,
        helper.flags,
        inverse,
        helper.inverseLength,
        body.parameterCount,
        helper.locals,
        types
      );
      code += helper.forwardLength + helper.inverseLength;
      types += helper.locals + helper.resultTypes;
      index += 1;
    }

    return writeFunctionDescriptor(
      output,
      cursor,
      program.helperCount,
      names.mainIndex,
      code,
      layout.entryLength,
      0,
      NO_INVERSE,
      0,
      0,
      layout.entryLocals,
      types
    );
  }

  private long writeHelperTypes(
    borrow mut bytes output,
    long cursor,
    MinimalProgram program,
    HelperBody body
  ) {
    if (HELPER_REVERSIBLE < body.kind) {
      if (booleanResultHelper(body.kind)) {
        cursor = writeBooleanLocalType(output, cursor);
      } else {
        if (utf8ResultHelper(body.kind)) {
          cursor = writeLocalType(output, cursor, TYPE_UTF8);
        } else {
          cursor = writeSignedLocalType(output, cursor);
        }
      }
    }

    long parameter = 0;
    while (parameter < body.parameterCount) limit MAX_SCALAR_HELPER_PARAMETERS {
      cursor = writeLocalType(
        output,
        cursor,
        canonicalProgramType(program, body.parameterTypes[parameter])
      );
      parameter += 1;
    }

    if (body.kind == HELPER_REVERSIBLE) {
      return cursor;
    }

    if (resultSlotHelper(body.kind)) {
      cursor = writeBooleanLocalType(output, cursor);
      return writeSignedLocalType(output, cursor);
    }

    return writeHelperSequenceLocalTypes(output, cursor, program, body);
  }

  private long writeFunctionTypes(
    borrow mut bytes output,
    long cursor,
    MinimalProgram program,
    boolean resultSlot
  ) {
    long helper = 0;
    while (helper < program.helperCount) limit MAX_SCALAR_HELPERS {
      cursor = writeHelperTypes(output, cursor, program, helperAt(program, helper));
      helper += 1;
    }

    if (resultSlot == false) {
      return writeSequenceLocalTypes(output, cursor, program);
    }

    long statement = 0;
    while (statement < program.statementCount) limit MAX_MINIMAL_STATEMENTS {
      cursor = writeResultSlotEntryLocalTypes(
        output,
        cursor,
        program.statementOpcodes[statement]
      );
      statement += 1;
    }

    return cursor;
  }

  private long writeProof(borrow mut bytes output, long cursor, long proofIndex) {
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, proofIndex, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 1, ENCODING_WIDTH_U32);
    cursor = writeUnsignedLittleEndian(output, cursor, /* value= */ 0, ENCODING_WIDTH_U32);
    cursor = writeSignedLittleEndian(output, cursor, /* value= */ -1, ENCODING_WIDTH_U64);
    return align8(cursor);
  }

  private CoreCompilation emitProgram(
    borrow utf8 source,
    borrow mut bytes output,
    HelperOwners owners,
    SourceRange moduleName,
    MinimalProgram program
  ) {
    // Imported helpers need qualified names even when there is only one.
    // Give both string writers the same view of the indices used elsewhere.
    boolean useLibrary = 1 < program.helperCount;
    if (0 < owners.ownerCount) {
      useLibrary = true;
    }

    LibraryStringPlan library = planLibraryStrings(source, program, moduleName, owners);
    StringTablePlan names = planStringTable(source, program, moduleName);
    if (useLibrary) {
      names = new StringTablePlan(
        library.nameIndex,
        library.globalIndex,
        library.helperIndices[0],
        library.proofIndex,
        library.entryIndex,
        library.stringCount,
        library.encodedLength,
        library.valid
      );
    }

    assert(names.valid == 1);
    FunctionLayout layout = measureFunctions(program);
    long arrayTypes = programArrayTypeCount(program);
    Sections sections = planSections(program, names.encodedLength, arrayTypes, layout);
    assert(sections.fileLength < bufferLength(output) + 1);

    writeHeader(output, sections, names.encodedLength, layout);
    long cursor = writeManifest(output, sections.manifest, names.nameIndex, program.helperCount);
    if (useLibrary) {
      cursor = writeLibraryStrings(
        output,
        cursor,
        source,
        program,
        moduleName,
        owners,
        library
      );
    } else {
      cursor = writeStringTable(output, cursor, source, program, moduleName, names);
    }

    cursor = writeTypes(output, align8(cursor), program, names.globalIndex, arrayTypes);
    cursor = writeDescriptors(output, cursor, program, layout, names, library);
    cursor = writeFunctionTypes(output, cursor, program, layout.resultSlot);
    cursor = align8(cursor);
    assert(cursor == sections.code);

    long localBase = helperAt(program, 0).parameterCount;
    cursor = writeProgramCode(output, cursor, program, localBase, layout.resultSlot);
    cursor = writeInstructionHeader(output, cursor, OPCODE_HALT, INSTRUCTION_FORM_NULLARY);
    if (program.proofCount == 1) {
      cursor = writeProof(output, align8(cursor), names.proofIndex);
    }

    assert(cursor == sections.fileLength);
    assert(verifyArtifact(output, cursor) == 1);
    return new CoreCompilation(cursor, sections.code);
  }
}
