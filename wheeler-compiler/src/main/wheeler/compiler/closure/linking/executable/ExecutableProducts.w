//! Closes one source-local function window before the next module reuses its storage.

module wheeler.compiler.closure.executable_products;

import wheeler.compiler.closure.canonical_product_emitter;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.compiled_function_names;
import wheeler.compiler.closure.compiled_function_products;
import wheeler.compiler.closure.compiled_global_products;
import wheeler.compiler.closure.compiled_proof_products;
import wheeler.compiler.closure.compiled_string_products;
import wheeler.compiler.closure.counted_function_products;
import wheeler.compiler.closure.executable_layouts;
import wheeler.compiler.closure.imported_callable_stubs;
import wheeler.compiler.closure.linked_container;
import wheeler.compiler.closure.linked_instruction_code;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class ExecutableProducts {
  private const long MAX_STRINGS = 16384;
  private const long MAX_NAME_BYTES = 1048576;
  private const long MODULE_BYTES = 32768;
  private const long DECODE_BYTES = (640 + 24576) * 8;
  private const long RANK_BYTES = MAX_STRINGS * 8;
  private const long LAYOUT_BYTES = (512 + 36864 + 32768 + 65536 + 4096) * 8;

  /// A module contributes only its own functions. A library entry or a
  /// verifier stub at the end of its artifact never occupies a final ID.
  public record ExecutableWindow(
    long functions,
    long instructions,
    long codeBytes,
    long typeCount,
    long strings,
    long nameBytes,
    long sourceBytes,
    long globals,
    long proofs,
    ModuleManifestProduct root,
    long rootBase,
    long rootStrings
  ) {}

  /// The last module binds the root manifest and entry.
  public ExecutableWindow emptyExecutableWindow() {
    ModuleManifestProduct missing = new ModuleManifestProduct(0, -1, 0, 0, 0, 0);
    return new ExecutableWindow(0, 0, 0, 0, 0, 0, 0, 0, 0, missing, 0, 0);
  }

  // The string reader gives offsets into the local artifact. Rebase each
  // range as we copy it, while keeping the original string ordinal intact.
  private long copyNames(
    borrow byteview artifact,
    CompiledStringPlan strings,
    borrow mut words starts,
    borrow mut words lengths,
    long cursor,
    borrow mut bytes names
  ) {
    long row = strings.firstString;
    while (row < strings.closureStringCount) limit MAX_STRINGS {
      long start = starts[row];
      long length = lengths[row];
      assert(length < MAX_NAME_BYTES - cursor + 1);
      long offset = 0;
      while (offset < length) limit 4096 {
        setByte(names, cursor + offset, artifact[start + offset]);
        offset += 1;
      }

      set(starts, row, cursor);
      cursor += length;
      row += 1;
    }

    return cursor;
  }

  // Primitive frames have no descriptor IDs to relocate. Keep the result
  // prefix with its frame, including the two locals of a result slot.
  private long copyTypes(
    borrow byteview artifact,
    long count,
    borrow mut words functions,
    long cursor,
    borrow mut words types
  ) {
    long function = 0;
    while (function < count) limit 64 {
      long start = functions[512 + function];
      long width = functions[576 + function];
      assert(width < bufferLength(types) - cursor + 1);
      long index = 0;
      while (index < width) limit 257 {
        long code = readUnsigned(artifact, start + index * 4, 4);
        assert(0 < code);
        assert(code < TYPE_DONE + 1);
        set(types, cursor, code);
        cursor += 1;
        index += 1;
      }

      function += 1;
    }

    return cursor;
  }

  // Close the code and type windows together. The next phase needs only
  // the new ends, so it can reuse the decoder's scratch for string ranks.
  private record BodyEnds(long instructions, long code, long types) {}

  private BodyEnds appendBodies(
    ExecutableWindow before,
    long owner,
    long count,
    borrow byteview artifact,
    long length,
    borrow mut words targets,
    borrow mut words functions,
    borrow mut words types,
    borrow mut bytes code
  ) {
    region decoded = new region(/* bytes= */ DECODE_BYTES, /* allocations= */ 2);
    words local = allocate(decoded, /* length= */ 640);
    words instructions = allocate(decoded, /* length= */ 24576);
    CompiledFunctionPlan plan = indexCompiledFunctionProducts(
      artifact,
      length,
      local,
      instructions
    );
    RetainedFunctionProduct prefix = retainLocalFunctionProduct(
      count,
      plan.functionCount,
      plan.instructionCount,
      instructions
    );
    assert(prefix.instructionCount < MAX_CLOSURE_INSTRUCTIONS - before.instructions + 1);

    appendFunctionDescriptors(owner, owner, before.functions, count, local, functions);
    long typeCount = copyTypes(artifact, count, local, before.typeCount, types);
    long codeBytes = appendModuleCode(
      artifact,
      length,
      before.functions,
      count,
      prefix.instructionCount,
      instructions,
      targets,
      code,
      before.codeBytes
    );
    drop(instructions);
    drop(local);
    drop(decoded);
    return new BodyEnds(before.instructions + prefix.instructionCount, codeBytes, typeCount);
  }

  private record NameWindow(long count, long bytesUsed) {}

  // A dependency's local artifact has bare proof names. Append qualified
  // copies so another use of the same string keeps its original spelling.
  private NameWindow qualifyProofs(
    borrow byteview archive,
    long moduleStart,
    long moduleLength,
    long first,
    long end,
    borrow mut words proofs,
    NameWindow before,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names
  ) {
    assert(end - first < MAX_STRINGS - before.count + 1);

    long row = before.count;
    long cursor = before.bytesUsed;
    long proof = first;
    while (proof < end) limit MAX_CLASSICAL_PROOFS {
      long local = proofs[PROOF_NAME_ROW + proof];
      assert(-1 < local);
      assert(local < before.count);
      cursor = qualifyExecutableName(
        archive,
        moduleStart,
        moduleLength,
        local,
        row,
        cursor,
        starts,
        lengths,
        names
      );
      set(proofs, PROOF_NAME_ROW + proof, row);
      row += 1;
      proof += 1;
    }

    return new NameWindow(row, cursor);
  }

  /// Links a private module artifact. All dependency functions already
  /// have final IDs. Claims follow their subjects in module order.
  public ExecutableWindow appendExecutableProduct(
    ExecutableWindow before,
    borrow byteview archive,
    long moduleStart,
    long moduleLength,
    long owner,
    boolean root,
    long count,
    borrow byteview artifact,
    long length,
    borrow mut words targets,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow mut words types,
    borrow mut bytes code,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words globals,
    borrow mut words proofs
  ) {
    assert(before.root.entryFunction == -1);
    assert(0 < length);
    assert(length < MODULE_BYTES + 1);
    assert(length < CANONICAL_CONTAINER_BYTE_LIMIT - before.sourceBytes + 1);

    BodyEnds ends = appendBodies(
      before,
      owner,
      count,
      artifact,
      length,
      targets,
      functions,
      types,
      code
    );

    region decoded = new region(/* bytes= */ RANK_BYTES, /* allocations= */ 1);
    words ranks = allocate(decoded, MAX_STRINGS);
    CompiledStringPlan strings = appendCompiledStringProducts(
      artifact,
      length,
      /* artifactBase= */ 0,
      owner,
      before.strings,
      ranks,
      starts,
      lengths
    );
    drop(ranks);
    drop(decoded);
    appendRetainedCompiledFunctionNames(
      artifact,
      length,
      strings.firstString,
      strings.stringCount,
      before.functions,
      count,
      functionNames
    );
    long nameBytes = copyNames(artifact, strings, starts, lengths, before.nameBytes, names);

    long globalCount = appendCompiledGlobalProducts(
      artifact,
      length,
      owner,
      strings.firstString,
      strings.stringCount,
      /* closureGlobalCount= */ 0,
      globals
    );
    long proofCount = appendCompiledProofProducts(
      artifact,
      length,
      owner,
      strings.firstString,
      strings.stringCount,
      before.functions,
      count,
      before.proofs,
      proofs
    );

    NameWindow linked = new NameWindow(strings.closureStringCount, nameBytes);
    ModuleManifestProduct manifest = before.root;
    if (root) {
      manifest = readCompiledModuleManifest(artifact, length);
      assert(-1 < manifest.entryFunction);
      assert(manifest.entryFunction < count);
    } else {
      assert(globalCount == 0);
      linked = qualifyProofs(
        archive,
        moduleStart,
        moduleLength,
        before.proofs,
        proofCount,
        proofs,
        linked,
        starts,
        lengths,
        names
      );
    }

    return new ExecutableWindow(
      before.functions + count,
      ends.instructions,
      ends.code,
      ends.types,
      linked.count,
      linked.bytesUsed,
      before.sourceBytes + length,
      globalCount,
      proofCount,
      manifest,
      strings.firstString,
      strings.stringCount
    );
  }

  // The layout tables replace the released callable index. Read the
  // original declarations even for modules without compiled bodies.
  private CanonicalProductSections executableSections(
    ExecutableWindow window,
    borrow byteview archive,
    long moduleCount,
    borrow mut words order,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words nominals,
    long root,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow mut words types,
    borrow byteview code,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words globals,
    borrow mut words proofs,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes sections
  ) {
    region layout = new region(/* bytes= */ LAYOUT_BYTES, /* allocations= */ 5);
    words bases = allocate(layout, /* length= */ 512);
    words aggregates = allocate(layout, /* length= */ 36864);
    words cases = allocate(layout, /* length= */ 32768);
    words members = allocate(layout, /* length= */ 65536);
    words descriptors = allocate(layout, /* length= */ 4096);
    ExecutableLayoutPlan linked = linkExecutableLayouts(
      archive,
      moduleCount,
      order,
      targets,
      firstImports,
      directCounts,
      sourceStarts,
      sourceLengths,
      moduleStarts,
      moduleLengths,
      nominals,
      window.nameBytes,
      window.strings,
      starts,
      lengths,
      names,
      bases,
      aggregates,
      cases,
      members,
      descriptors
    );

    region ids = new region(/* bytes= */ 163840, /* allocations= */ 2);
    words finalStrings = allocate(ids, MAX_STRINGS);
    words finalFunctions = allocate(ids, MAX_CLOSURE_FUNCTIONS);
    CanonicalProductSections result = emitCanonicalProductSections(
      window.root,
      root,
      window.rootBase,
      window.rootStrings,
      names,
      linked.nameBytes,
      linked.strings,
      starts,
      lengths,
      finalStrings,
      first,
      counts,
      window.globals,
      globals,
      linked.aggregates,
      linked.cases,
      bases,
      aggregates,
      cases,
      members,
      descriptors,
      window.functions,
      functions,
      functionNames,
      finalFunctions,
      window.typeCount,
      types,
      code,
      window.codeBytes,
      window.proofs,
      proofs,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      sections
    );
    drop(finalFunctions);
    drop(finalStrings);
    drop(ids);

    drop(descriptors);
    drop(members);
    drop(cases);
    drop(aggregates);
    drop(bases);
    drop(layout);
    return result;
  }

  /// Only a complete closure can reach the semantic publisher.
  public long publishExecutableProducts(
    ExecutableWindow window,
    borrow byteview archive,
    long moduleCount,
    borrow mut words order,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words nominals,
    long root,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow mut words types,
    borrow byteview code,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes names,
    borrow mut words globals,
    borrow mut words proofs,
    borrow mut bytes output
  ) {
    assert(-1 < window.root.entryFunction);
    assert(first[root] + counts[root] == window.functions);
    region directory = new region(/* bytes= */ 1536, /* allocations= */ 3);
    words sectionTypes = allocate(directory, /* length= */ 64);
    words sectionStarts = allocate(directory, /* length= */ 64);
    words sectionLengths = allocate(directory, /* length= */ 64);

    region staging = new region(/* bytes= */ CANONICAL_CONTAINER_BYTE_LIMIT, /* allocations= */ 1);
    bytes sections = allocateBytes(staging, bufferLength(output));
    CanonicalProductSections emitted = executableSections(
      window,
      archive,
      moduleCount,
      order,
      targets,
      firstImports,
      directCounts,
      sourceStarts,
      sourceLengths,
      moduleStarts,
      moduleLengths,
      nominals,
      root,
      first,
      counts,
      functions,
      functionNames,
      types,
      code,
      starts,
      lengths,
      names,
      globals,
      proofs,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      sections
    );
    long result = publishCanonicalProductContainer(
      sections,
      emitted,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      output
    );
    drop(sections);
    drop(staging);

    drop(sectionLengths);
    drop(sectionStarts);
    drop(sectionTypes);
    drop(directory);
    return result;
  }
}
