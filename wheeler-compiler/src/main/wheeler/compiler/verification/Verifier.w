//! Verifies canonical Wheeler bytecode before interpretation or publication.

module wheeler.compiler.verifier;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.function_verifier;
import wheeler.compiler.instruction_verifier;
import wheeler.compiler.opcodes;
import wheeler.compiler.proof_verifier;
import wheeler.compiler.quantum_verifier;
import wheeler.compiler.type_codes;
import wheeler.compiler.type_kinds;
import wheeler.core.encoding.binary;

classical class Verifier {
  private const long MANIFEST_BYTES = 24;
  private const long DEFAULT_LIMIT = 4000000;
  private const long OPTIONAL_BYTES = QUANTUM_WORDS * 8;

  private record TypeCounts(
    long globals,
    long records,
    long arrays,
    long slices,
    long arrayTable,
    long members
  ) {}

  private boolean validDirectory(borrow byteview artifact, long length, long count) {
    if (count < 6) {
      return false;
    }

    if (9 < count) {
      return false;
    }

    long next = HEADER_BYTES + count * DIRECTORY_BYTES;
    if (length < next) {
      return false;
    }

    // Workflow and circuit sections come as a pair. Only proofs can
    // add an odd row, always after the last required section.
    long index = 0;
    while (index < count) limit 9 {
      long start = HEADER_BYTES + index * DIRECTORY_BYTES;
      long kind = index + 1;
      if (count % 2 == 1) {
        if (kind == count) {
          kind = 10;
        }
      }

      if (validSectionHeader(artifact, start, kind) == false) {
        return false;
      }

      // Subtract from the checked end before adding an untrusted length.
      // Every section starts with at least one four-byte field.
      Section section = sectionAt(artifact, index);
      if (section.start != next) {
        return false;
      }

      if (section.length < 4) {
        return false;
      }

      if (length - next < section.length) {
        return false;
      }

      next += section.length;
      while (next % 8 != 0) limit 7 {
        if (next == length) {
          return false;
        }

        if (artifact[next] != 0) {
          return false;
        }

        next += 1;
      }

      index += 1;
    }

    return next == length;
  }

  private long verifiedNames(borrow byteview artifact, Section names) {
    long count = readUnsigned(artifact, names.start, 4);
    if (MAX_ARTIFACT_NAMES < count) {
      return 0;
    }

    long end = names.start + names.length;
    long cursor = names.start + 4;
    long previous = -1;
    long index = 0;
    while (index < count) limit MAX_ARTIFACT_NAMES {
      long next = artifactNameEnd(artifact, cursor, end, previous);
      if (next < 0) {
        return 0;
      }

      previous = cursor + 4;
      cursor = next;
      index += 1;
    }

    if (cursor != end) {
      return 0;
    }

    return count;
  }

  private boolean validManifest(
    borrow byteview artifact,
    Section manifest,
    long strings,
    long count
  ) {
    if (manifest.length != MANIFEST_BYTES) {
      return false;
    }

    if (strings < readUnsigned(artifact, manifest.start, 4) + 1) {
      return false;
    }

    if (readUnsigned(artifact, manifest.start + 8, 4) != DEFAULT_LIMIT) {
      return false;
    }

    if (readSigned(artifact, manifest.start + 16) != DEFAULT_LIMIT) {
      return false;
    }

    long kind = readUnsigned(artifact, manifest.start + 12, 4);
    if (count < 8) {
      return kind == 0;
    }

    if (kind == 1) {
      return true;
    }

    return kind == 2;
  }

  private boolean scalar(long code) {
    if (code == TYPE_SIGNED) {
      return true;
    }

    if (code == TYPE_BOOLEAN) {
      return true;
    }

    return code == TYPE_DONE;
  }

  // Sequence elements and individual fields use the same nominal IDs.
  // The caller limits which descriptors a field can see.
  private boolean element(long code, long records, long variants) {
    if ((code & TYPE_KIND_MASK) == TYPE_VARIANT) {
      return typeDescriptor(code) < variants;
    }

    if ((code & TYPE_KIND_MASK) == TYPE_RECORD) {
      return typeDescriptor(code) < records;
    }

    return scalar(code);
  }

  private boolean scalarArray(borrow byteview artifact, long table, long arrays, long code) {
    if ((code & TYPE_KIND_MASK) != TYPE_ARRAY) {
      return false;
    }

    long index = typeDescriptor(code);
    if (arrays < index + 1) {
      return false;
    }

    return scalar(readUnsigned(artifact, table + 8 + index * 12, 4));
  }

  private long skipGlobals(
    borrow byteview artifact,
    long start,
    long end,
    long count,
    long strings
  ) {
    if (MAX_GLOBALS < count) {
      return -1;
    }

    long next = start + count * 16;
    if (end < next + 4) {
      return -1;
    }

    long cursor = start;
    while (cursor < next) limit MAX_GLOBALS {
      if (strings < readUnsigned(artifact, cursor, 4) + 1) {
        return -1;
      }

      if (readUnsigned(artifact, cursor + 4, 4) != TYPE_SIGNED) {
        return -1;
      }

      cursor += 16;
    }

    return next;
  }

  private long skipRecords(
    borrow byteview artifact,
    long start,
    long end,
    long count,
    long strings
  ) {
    if (MAX_AGGREGATES < count) {
      return -1;
    }

    long cursor = start;
    long index = 0;
    while (index < count) limit MAX_AGGREGATES {
      if (end < cursor + 12) {
        return -1;
      }

      if (readUnsigned(artifact, cursor, 4) != index) {
        return -1;
      }

      if (strings < readUnsigned(artifact, cursor + 4, 4) + 1) {
        return -1;
      }

      long fields = readUnsigned(artifact, cursor + 8, 4);
      if (INTERPRETER_LOCAL_WIDTH < fields) {
        return -1;
      }

      cursor += 12 + fields * 8;
      index += 1;
    }

    if (end < cursor + 4) {
      return -1;
    }

    return cursor;
  }

  private boolean validFields(
    borrow byteview artifact,
    long start,
    long count,
    long strings,
    long records,
    long variants,
    long arrayTable,
    long arrays
  ) {
    long field = 0;
    while (field < count) limit INTERPRETER_LOCAL_WIDTH {
      long cursor = start + field * 8;
      if (strings < readUnsigned(artifact, cursor, 4) + 1) {
        return false;
      }

      long code = readUnsigned(artifact, cursor + 4, 4);
      if (element(code, records, variants) == false) {
        if (scalarArray(artifact, arrayTable, arrays, code) == false) {
          return false;
        }
      }

      field += 1;
    }

    return true;
  }

  private boolean validRecords(
    borrow byteview artifact,
    long start,
    long count,
    long strings,
    long arrayTable,
    long arrays,
    long variants,
    boolean linked
  ) {
    // The array table follows the records. Defer all field reads until
    // we know its exact extent, including arrays named by the first record.
    long cursor = start;
    long index = 0;
    while (index < count) limit MAX_AGGREGATES {
      long fields = readUnsigned(artifact, cursor + 8, 4);
      long visibleRecords = index;
      long visibleVariants = 0;
      if (linked) {
        // Linked types use final descriptor IDs. Recursive references do
        // not require following the referenced fields during verification.
        visibleRecords = count;
        visibleVariants = variants;
      }

      if (
        validFields(
          artifact,
          cursor + 12,
          fields,
          strings,
          visibleRecords,
          visibleVariants,
          arrayTable,
          arrays
        ) == false
      ) {
        return false;
      }

      cursor += 12 + fields * 8;
      index += 1;
    }

    return true;
  }

  private long sequenceEnd(
    borrow byteview artifact,
    long start,
    long end,
    long count,
    long records,
    long variants,
    long width
  ) {
    if (MAX_AGGREGATES < count) {
      return -1;
    }

    if (end < start + count * width) {
      return -1;
    }

    long index = 0;
    while (index < count) limit MAX_AGGREGATES {
      long cursor = start + index * width;
      if (readUnsigned(artifact, cursor, 4) != index) {
        return -1;
      }

      if (
        element(readUnsigned(artifact, cursor + 4, 4), records, variants) == false
      ) {
        return -1;
      }

      if (width == 12) {
        long extent = readUnsigned(artifact, cursor + 8, 4);
        if (extent == 0) {
          return -1;
        }

        if (INTERPRETER_AGGREGATE_FIELDS < extent) {
          return -1;
        }
      }

      index += 1;
    }

    return start + count * width;
  }

  private TypeCounts readTypes(
    borrow byteview artifact,
    Section section,
    long strings,
    long variants,
    boolean linked
  ) {
    TypeCounts invalid = new TypeCounts(-1, 0, 0, 0, 0, 0);
    long end = section.start + section.length;
    long globals = readUnsigned(artifact, section.start, 4);
    if (linked == false) {
      if (INTERPRETER_GLOBAL_COUNT < globals) {
        return invalid;
      }
    }

    long table = skipGlobals(artifact, section.start + 4, end, globals, strings);
    if (table < 0) {
      return invalid;
    }

    long records = readUnsigned(artifact, table, 4);
    long arrayTable = skipRecords(artifact, table + 4, end, records, strings);
    if (arrayTable < 0) {
      return invalid;
    }

    long arrays = readUnsigned(artifact, arrayTable, 4);
    long sliceTable = sequenceEnd(
      artifact,
      arrayTable + 4,
      end,
      arrays,
      records,
      variants,
      12
    );
    if (sliceTable < 0) {
      return invalid;
    }

    if (end < sliceTable + 4) {
      return invalid;
    }

    if (
      validRecords(
        artifact,
        table + 4,
        records,
        strings,
        arrayTable,
        arrays,
        variants,
        linked
      ) == false
    ) {
      return invalid;
    }

    long slices = readUnsigned(artifact, sliceTable, 4);
    if (
      sequenceEnd(artifact, sliceTable + 4, end, slices, records, variants, 8) != end
    ) {
      return invalid;
    }

    if (MAX_AGGREGATES < records + arrays + slices + variants) {
      return invalid;
    }

    if (linked == false) {
      if (INTERPRETER_AGGREGATE_COUNT < records) {
        return invalid;
      }

      if (INTERPRETER_AGGREGATE_COUNT < arrays) {
        return invalid;
      }

      if (INTERPRETER_AGGREGATE_COUNT < slices) {
        return invalid;
      }
    }

    long fields = (arrayTable - table - 4 - records * 12) / 8;
    return new TypeCounts(
      globals,
      records,
      arrays,
      slices,
      arrayTable,
      fields + arrays + slices
    );
  }

  private long caseEnd(
    borrow byteview artifact,
    long start,
    long end,
    long count,
    long index,
    long strings,
    TypeCounts types
  ) {
    long cursor = start;
    long tag = 0;
    while (tag < count) limit MAX_CASES {
      if (end < cursor + 8) {
        return -1;
      }

      if (strings < readUnsigned(artifact, cursor, 4) + 1) {
        return -1;
      }

      long fields = readUnsigned(artifact, cursor + 4, 4);
      if (INTERPRETER_LOCAL_WIDTH < fields) {
        return -1;
      }

      cursor += 8;
      if (end < cursor + fields * 8) {
        return -1;
      }

      if (
        validFields(
          artifact,
          cursor,
          fields,
          strings,
          types.records,
          index,
          types.arrayTable,
          types.arrays
        ) == false
      ) {
        return -1;
      }

      cursor += fields * 8;
      tag += 1;
    }

    return cursor;
  }

  private long readVariants(
    borrow byteview artifact,
    Section section,
    long strings,
    TypeCounts types,
    boolean linked
  ) {
    long count = readUnsigned(artifact, section.start, 4);
    if (linked == false) {
      if (INTERPRETER_AGGREGATE_COUNT < count) {
        return -1;
      }
    }

    long cursor = section.start + 4;
    long end = section.start + section.length;
    long index = 0;
    long totalCases = 0;
    while (index < count) limit MAX_AGGREGATES {
      if (end < cursor + 12) {
        return -1;
      }

      if (readUnsigned(artifact, cursor, 4) != index) {
        return -1;
      }

      if (strings < readUnsigned(artifact, cursor + 4, 4) + 1) {
        return -1;
      }

      long cases = readUnsigned(artifact, cursor + 8, 4);
      totalCases += cases;
      if (MAX_CASES < totalCases) {
        return -1;
      }

      long visible = count;
      if (linked == false) {
        if (INTERPRETER_AGGREGATE_COUNT < cases) {
          return -1;
        }

        visible = index;
      }

      cursor = caseEnd(artifact, cursor + 12, end, cases, visible, strings, types);
      if (cursor < 0) {
        return -1;
      }

      index += 1;
    }

    if (cursor != end) {
      return -1;
    }

    long fields = (section.length - 4 - count * 12 - totalCases * 8) / 8;
    if (MAX_MEMBERS < types.members + fields) {
      return -1;
    }

    return count;
  }

  private long verifyPayloads(borrow byteview artifact, long count, boolean linked) {
    Section manifest = sectionAt(artifact, 0);
    Section names = sectionAt(artifact, 1);
    long strings = verifiedNames(artifact, names);
    if (validManifest(artifact, manifest, strings, count) == false) {
      return 0;
    }

    Section functions = sectionAt(artifact, 4);
    long size = readUnsigned(artifact, functions.start, 4);
    if (linked == false) {
      if (INTERPRETER_FUNCTION_COUNT < size) {
        return 0;
      }
    }

    Section types = sectionAt(artifact, 2);
    Section variants = sectionAt(artifact, 3);
    long variantCount = readUnsigned(artifact, variants.start, 4);
    TypeCounts rows = readTypes(artifact, types, strings, variantCount, linked);
    if (rows.globals < 0) {
      return 0;
    }

    long cases = readVariants(artifact, variants, strings, rows, linked);
    if (cases < 0) {
      return 0;
    }

    Section code = sectionAt(artifact, 5);
    long entry = readUnsigned(artifact, manifest.start + 4, 4);
    FunctionTables tables = new FunctionTables(
      functions.start,
      types.start,
      variants.start,
      rows.arrayTable,
      code.start,
      code.length,
      rows.globals,
      rows.records,
      cases,
      rows.arrays,
      rows.slices,
      size,
      entry,
      strings,
      linked
    );
    if (verifyFunctions(artifact, tables, functions.length) == 0) {
      return 0;
    }

    if (count == 6) {
      return 1;
    }

    return verifyOptional(artifact, count, tables);
  }

  private long verifyOptional(borrow byteview artifact, long count, FunctionTables tables) {
    if (count == 7) {
      Section claims = sectionAt(artifact, 6);
      if (tables.linked == false) {
        return verifyClassicalProofs(artifact, claims, tables, DEFAULT_LIMIT);
      }

      // A source-local proof table fits in the same allocation-free pass.
      if (readUnsigned(artifact, claims.start, 4) < 65) {
        return verifyClassicalProofs(artifact, claims, tables, DEFAULT_LIMIT);
      }
    }

    long capacity = tables.strings;
    if (7 < count) {
      capacity = QUANTUM_WORDS;
    }

    region arena = new region(/* bytes= */ OPTIONAL_BYTES, /* allocations= */ 1);
    words scratch = allocate(arena, capacity);
    long circuits = 0;
    if (7 < count) {
      circuits = verifiedCircuitCount(artifact, tables, scratch);
    }

    long valid = 1;
    if (circuits < 0) {
      valid = 0;
    } else {
      if (count % 2 == 1) {
        Section proofs = sectionAt(artifact, count - 1);
        valid = verifyIndexedProofs(
          artifact,
          proofs,
          tables,
          DEFAULT_LIMIT,
          circuits,
          scratch
        );
      }
    }

    drop(scratch);
    drop(arena);
    return valid;
  }

  private long verify(borrow byteview artifact, long length, boolean linked) {
    if (length < 320) {
      return 0;
    }

    if (validHeader(artifact, length) == false) {
      return 0;
    }

    long count = readUnsigned(artifact, 24, 4);
    // The classical interpreter would run the inert entry and skip
    // every effect in the workflow. Only the linker checks this profile.
    if (linked == false) {
      if (7 < count) {
        return 0;
      }
    }

    if (validDirectory(artifact, length, count) == false) {
      return 0;
    }

    return verifyPayloads(artifact, count, linked);
  }

  /// Checks an artifact that must fit the interpreter's function table.
  public long verifyArtifact(borrow byteview artifact, long fileLength) {
    return verify(artifact, fileLength, /* linked= */ false);
  }

  /// Checks linked bytes in place. No function is installed in the interpreter.
  public long verifyLinkedArtifact(borrow byteview artifact, long fileLength) {
    return verify(artifact, fileLength, /* linked= */ true);
  }
}
