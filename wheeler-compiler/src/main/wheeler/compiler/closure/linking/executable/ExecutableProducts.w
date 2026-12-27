//! Publishes a complete executable after all bodies have final coordinates.

module wheeler.compiler.closure.executable_products;

import wheeler.compiler.closure.canonical_product_emitter;
import wheeler.compiler.closure.executable_layouts;
import wheeler.compiler.closure.linked_container;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.opcodes;

classical class ExecutableProducts {
  private const long MAX_STRINGS = 16384;

  /// A module contributes only its own functions. The linker assigns IDs
  /// before lowering. A library target adds one final entry after lowering.
  public record ExecutableWindow(
    long functions,
    long instructions,
    long codeBytes,
    long typeCount,
    long strings,
    long nameBytes,
    long globals,
    long proofs,
    ModuleManifestProduct root,
    long rootBase,
    long rootStrings,
    ExecutableLayoutPlan layouts,
    QuantumWindow workflow
  ) {}

  /// Type declarations already own the first names. The last module binds
  /// the root manifest and entry after appending the callable names.
  public ExecutableWindow emptyExecutableWindow(ExecutableLayoutPlan layouts) {
    ModuleManifestProduct missing = new ModuleManifestProduct(0, -1, 0, 0, 0, 0);
    return new ExecutableWindow(
      0,
      0,
      0,
      0,
      layouts.strings,
      layouts.nameBytes,
      0,
      0,
      missing,
      0,
      0,
      layouts,
      noWorkflow()
    );
  }

  /// A library still needs a runnable container. Append one halt after
  /// resolving all calls so no source expression can name this entry.
  public ExecutableWindow appendLibraryEntry(
    ExecutableWindow window,
    long root,
    borrow mut words counts,
    borrow mut words functions,
    borrow mut bytes code
  ) {
    long row = window.functions;
    long entry = counts[root];
    assert(window.root.entryFunction == -1);
    assert(row < MAX_CLOSURE_FUNCTIONS);
    assert(window.instructions < MAX_CLOSURE_INSTRUCTIONS);
    long start = window.codeBytes;
    long end = writeInstructionHeader(code, start, OPCODE_HALT, INSTRUCTION_FORM_NULLARY);

    // This fresh descriptor has no parameters, result, locals or inverse.
    // Its empty type range starts just past the last declared function.
    set(functions, row, root);
    set(functions, MAX_CLOSURE_FUNCTIONS + row, entry);
    set(functions, 3 * MAX_CLOSURE_FUNCTIONS + row, root);
    set(functions, 4 * MAX_CLOSURE_FUNCTIONS + row, start);
    set(functions, 5 * MAX_CLOSURE_FUNCTIONS + row, end - start);
    set(functions, 10 * MAX_CLOSURE_FUNCTIONS + row, window.typeCount);
    set(counts, root, entry + 1);

    ModuleManifestProduct manifest = window.root;
    return new ExecutableWindow(
      row + 1,
      window.instructions + 1,
      end,
      window.typeCount,
      window.strings,
      window.nameBytes,
      window.globals,
      window.proofs,
      new ModuleManifestProduct(
        manifest.nameString,
        entry,
        manifest.maxHistory,
        manifest.kind,
        manifest.maxStepsLow,
        manifest.maxStepsHigh
      ),
      window.rootBase,
      window.rootStrings,
      window.layouts,
      window.workflow
    );
  }

  // Use the same descriptors that gave the callable index its type codes.
  private CanonicalProductSections executableSections(
    ExecutableWindow window,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words descriptors,
    long root,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow byteview types,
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
    region ids = new region(/* bytes= */ 163840, /* allocations= */ 2);
    words finalStrings = allocate(ids, MAX_STRINGS);
    words finalFunctions = allocate(ids, MAX_CLOSURE_FUNCTIONS);
    CanonicalProductSections result = emitCanonicalProductSections(
      window.root,
      root,
      window.rootBase,
      window.rootStrings,
      names,
      window.nameBytes,
      window.strings,
      starts,
      lengths,
      finalStrings,
      first,
      counts,
      window.globals,
      globals,
      window.layouts.aggregates,
      window.layouts.cases,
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
      window.workflow,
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
    return result;
  }

  /// Only a complete closure can reach the semantic publisher.
  public long publishExecutableProducts(
    ExecutableWindow window,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words descriptors,
    long root,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow byteview types,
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
      bases,
      aggregates,
      cases,
      members,
      descriptors,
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
