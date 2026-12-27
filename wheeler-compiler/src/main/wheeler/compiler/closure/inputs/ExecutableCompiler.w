//! Binds the complete package before appending any executable bodies.

module wheeler.compiler.closure.executable_compiler;

import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.callable_inputs;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.executable_bodies;
import wheeler.compiler.closure.executable_products;
import wheeler.compiler.closure.imported_constant_values;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.package_frames;
import wheeler.compiler.closure.plan;
import wheeler.compiler.closure.scoped_constant_products;
import wheeler.compiler.closure.source_entry_products;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.constant_product_schema;
import wheeler.compiler.packages.manifest_kinds;

classical class ExecutableCompiler {
  private const long MODULES = 512;
  private const long FUNCTIONS = MAX_CLOSURE_FUNCTIONS;
  private const long PARAMETERS = 16384;
  private const long STRINGS = 16384;
  private const long INDEX_BYTES = 8 * (BODY_CATALOG_ROWS + MODULES + CONSTANT_PRODUCT_ROWS);
  private const long LAYOUT_BYTES = (MODULES + 36864 + 32768 + 65536 + 4096) * 8;
  private const long SIGNATURE_BYTES = 8 * (11 * FUNCTIONS + 2 * PARAMETERS);
  private const long LINK_WORK_BYTES = CONSTANT_PRODUCT_NAME_BYTES + 131072 + 2 * 8192 * 8;
  private const long PRODUCT_BYTES = 8 * (
    3 * MODULES + 49152 + FUNCTIONS + 2 * STRINGS + 20480 + CLASSICAL_PROOF_ROWS
  ) + LINKED_TYPE_BYTES + MAX_LINKED_CODE_BYTES + CONSTANT_PRODUCT_NAME_BYTES;

  // State initializers and claims share the scoped constant evaluator. Put
  // its spellings after the callable prefix so neither can overwrite it.
  private void constantsFor(
    long owner,
    borrow byteview archive,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words targets,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words visibility,
    borrow mut words types,
    borrow mut words values,
    borrow mut words resolved,
    long firstByte,
    borrow mut bytes names,
    borrow mut words constants
  ) {
    region scratch = new region(/* bytes= */ 917512, /* allocations= */ 1);
    words rows = allocate(scratch, CONSTANT_PRODUCT_ROWS);
    long imported = writeDirectImportedValues(
      firstImports[owner],
      directCounts[owner],
      targets,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      symbolNames,
      symbolSizes,
      visibility,
      types,
      values,
      resolved,
      rows
    );
    assert(-1 < imported);
    long count = appendDirectLocalValues(
      owner,
      imported,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      symbolNames,
      symbolSizes,
      types,
      values,
      resolved,
      rows
    );

    ScopedConstantProductPlan scoped = copyScopedConstantProducts(
      archive,
      archive,
      count,
      rows,
      firstByte,
      names,
      constants
    );
    assert(scoped.productCount == count);
    drop(rows);
    drop(scratch);
  }

  private void selectEntries(
    boolean library,
    CountedClosurePlan plan,
    borrow mut words first,
    borrow mut words counts,
    borrow byteview names,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words effects,
    borrow mut words firstParameters,
    borrow mut words parameterCounts,
    borrow mut words results,
    borrow mut words parameters,
    borrow mut words modes,
    borrow mut words entries
  ) {
    long owner = 0;
    while (owner < plan.moduleCount) limit MODULES {
      long kind = PACKAGE_TARGET_LIBRARY;
      if (owner == plan.rootModule) {
        if (library == false) {
          kind = PACKAGE_TARGET_TOOL;
        }
      }

      SourceEntryPlan entry = bindSourceEntry(
        kind,
        first[owner],
        counts[owner],
        names,
        nameStarts,
        nameLengths,
        effects,
        firstParameters,
        parameterCounts,
        results,
        parameters,
        modes
      );
      assert(entry.valid);
      set(entries, owner, entry.entryCallable);
      owner += 1;
    }
  }

  private ExecutableWindow stream(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words order,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words classStarts,
    borrow mut words classLengths,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words symbolVisibility,
    borrow mut words symbolTypes,
    borrow mut words values,
    borrow mut words resolved,
    CallableInputsPlan signatures,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words entries,
    borrow mut words table,
    borrow mut words constants,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words effects,
    borrow mut bytes names,
    borrow mut words descriptors,
    borrow mut words functionNames,
    borrow mut bytes types,
    borrow mut bytes code,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut words globals,
    borrow mut words proofs
  ) {
    boolean packed = packedCompilerInput(archive);
    ExecutableWindow window = emptyExecutableWindow(signatures.layouts);
    long rank = 0;
    while (rank < plan.moduleCount) limit MODULES {
      long owner = order[rank];
      rank += 1;
      assert(first[owner] == window.functions);

      // Even a type-only root owns the manifest and class name.
      boolean root = owner == plan.rootModule;
      if (root == false) {
        if (counts[owner] == 0) {
          continue;
        }
      }

      enterBodyScope(table, owner, firstImports[owner], directCounts[owner], targets);
      constantsFor(
        owner,
        archive,
        firstImports,
        directCounts,
        targets,
        firstSymbols,
        symbolCounts,
        moduleStarts,
        moduleLengths,
        symbolNames,
        symbolSizes,
        symbolVisibility,
        symbolTypes,
        values,
        resolved,
        signatures.nameBytes,
        names,
        constants
      );

      BodySource input = new BodySource(
        owner,
        plan.moduleCount,
        starts[owner],
        lengths[owner],
        moduleStarts[owner],
        moduleLengths[owner],
        classStarts[owner],
        classLengths[owner],
        first[owner],
        counts[owner],
        entries[owner],
        root,
        packed
      );
      window = appendTypedModule(
        input,
        window,
        archive,
        table,
        moduleStarts,
        moduleLengths,
        names,
        nameStarts,
        nameLengths,
        bodyStarts,
        bodyLengths,
        effects,
        constants,
        descriptors,
        functionNames,
        types,
        code,
        stringStarts,
        stringLengths,
        strings,
        globals,
        proofs
      );
    }

    assert(window.functions == signatures.count);
    return window;
  }

  private ExecutableWindow linkModules(
    boolean library,
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words order,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words classStarts,
    borrow mut words classLengths,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words symbolVisibility,
    borrow mut words symbolTypes,
    borrow mut words values,
    borrow mut words resolved,
    CallableInputsPlan signatures,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words firstParameters,
    borrow mut words parameterCounts,
    borrow mut words effects,
    borrow mut words results,
    borrow mut words parameters,
    borrow mut words modes,
    borrow mut bytes names,
    borrow mut words descriptors,
    borrow mut words functionNames,
    borrow mut bytes types,
    borrow mut bytes code,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut words globals,
    borrow mut words proofs,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words typeIds
  ) {
    // Host eligibility uses the original loan modes. Expressions use their
    // converted frame types and the final descriptor namespace instead.
    region catalog = new region(/* bytes= */ INDEX_BYTES, /* allocations= */ 3);
    words table = allocate(catalog, BODY_CATALOG_ROWS);
    words entries = allocate(catalog, MODULES);
    words constants = allocate(catalog, CONSTANT_PRODUCT_ROWS);
    selectEntries(
      library,
      plan,
      first,
      counts,
      names,
      nameStarts,
      nameLengths,
      effects,
      firstParameters,
      parameterCounts,
      results,
      parameters,
      modes,
      entries
    );
    indexBodyLayouts(
      table,
      signatures.layouts.aggregates,
      moduleLengths,
      strings,
      stringStarts,
      stringLengths,
      bases,
      aggregates,
      cases,
      members,
      typeIds
    );
    indexBodyCalls(
      table,
      signatures.count,
      names,
      owners,
      visibility,
      nameStarts,
      nameLengths,
      firstParameters,
      parameterCounts,
      effects,
      results,
      parameters,
      modes
    );
    indexBodyConstants(
      table,
      archive,
      plan.moduleCount,
      firstSymbols,
      symbolCounts,
      symbolNames,
      symbolSizes,
      symbolVisibility,
      symbolTypes,
      values
    );

    ExecutableWindow window = stream(
      archive,
      plan,
      targets,
      firstImports,
      directCounts,
      order,
      starts,
      lengths,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      classStarts,
      classLengths,
      symbolNames,
      symbolSizes,
      symbolVisibility,
      symbolTypes,
      values,
      resolved,
      signatures,
      first,
      counts,
      entries,
      table,
      constants,
      nameStarts,
      nameLengths,
      bodyStarts,
      bodyLengths,
      effects,
      names,
      descriptors,
      functionNames,
      types,
      code,
      stringStarts,
      stringLengths,
      strings,
      globals,
      proofs
    );
    drop(constants);
    drop(entries);
    drop(table);
    drop(catalog);
    return window;
  }

  private ExecutableWindow compileBodies(
    boolean library,
    borrow byteview archive,
    borrow byteview packages,
    long localModules,
    CountedClosurePlan plan,
    borrow mut words identityStarts,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words order,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words classStarts,
    borrow mut words classLengths,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words symbolVisibility,
    borrow mut words symbolTypes,
    borrow mut words values,
    borrow mut words resolved,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words nominals,
    borrow mut words descriptors,
    borrow mut words functionNames,
    borrow mut bytes types,
    borrow mut bytes code,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut words globals,
    borrow mut words proofs,
    borrow mut bytes names,
    borrow mut bytes identities,
    borrow mut words slots,
    borrow mut words functions,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words typeIds
  ) {
    region arena = new region(/* bytes= */ SIGNATURE_BYTES, /* allocations= */ 13);
    words owners = allocate(arena, FUNCTIONS);
    words visibility = allocate(arena, FUNCTIONS);
    words nameStarts = allocate(arena, FUNCTIONS);
    words nameLengths = allocate(arena, FUNCTIONS);
    words bodyStarts = allocate(arena, FUNCTIONS);
    words bodyLengths = allocate(arena, FUNCTIONS);
    words firstParameters = allocate(arena, FUNCTIONS);
    words parameterCounts = allocate(arena, FUNCTIONS);
    words effects = allocate(arena, FUNCTIONS);
    words results = allocate(arena, FUNCTIONS);
    words available = allocate(arena, FUNCTIONS);
    words parameters = allocate(arena, PARAMETERS);
    words modes = allocate(arena, PARAMETERS);

    CallableInputsPlan signatures = indexExecutableCallables(
      archive,
      packages,
      localModules,
      plan,
      identityStarts,
      targets,
      firstImports,
      directCounts,
      order,
      starts,
      lengths,
      first,
      counts,
      nominals,
      owners,
      visibility,
      nameStarts,
      nameLengths,
      bodyStarts,
      bodyLengths,
      firstParameters,
      parameterCounts,
      effects,
      results,
      parameters,
      modes,
      available,
      names,
      identities,
      slots,
      functions,
      moduleStarts,
      moduleLengths,
      stringStarts,
      stringLengths,
      strings,
      bases,
      aggregates,
      cases,
      members,
      typeIds
    );
    drop(available);

    ExecutableWindow window = linkModules(
      library,
      archive,
      plan,
      targets,
      firstImports,
      directCounts,
      order,
      starts,
      lengths,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      classStarts,
      classLengths,
      symbolNames,
      symbolSizes,
      symbolVisibility,
      symbolTypes,
      values,
      resolved,
      signatures,
      first,
      counts,
      owners,
      visibility,
      nameStarts,
      nameLengths,
      bodyStarts,
      bodyLengths,
      firstParameters,
      parameterCounts,
      effects,
      results,
      parameters,
      modes,
      names,
      descriptors,
      functionNames,
      types,
      code,
      stringStarts,
      stringLengths,
      strings,
      globals,
      proofs,
      bases,
      aggregates,
      cases,
      members,
      typeIds
    );
    drop(modes);
    drop(parameters);
    drop(results);
    drop(effects);
    drop(parameterCounts);
    drop(firstParameters);
    drop(bodyLengths);
    drop(bodyStarts);
    drop(nameLengths);
    drop(nameStarts);
    drop(visibility);
    drop(owners);
    drop(arena);
    return window;
  }

  private long capacity(long bytesAvailable, long maximum) {
    if (bytesAvailable < maximum) {
      return bytesAvailable;
    }

    return maximum;
  }

  /// Compiles all leaf-first bodies and publishes only a verified executable.
  public long compileExecutableArchive(
    boolean library,
    borrow byteview archive,
    borrow byteview packages,
    long localModules,
    CountedClosurePlan plan,
    borrow mut words identityStarts,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words order,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words classStarts,
    borrow mut words classLengths,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words symbolVisibility,
    borrow mut words symbolTypes,
    borrow mut words values,
    borrow mut words resolved,
    borrow mut bytes output
  ) {
    // Code and serialized type words must fit in the caller's file. Only
    // the source names can exceed it, since the final table drops dead rows.
    long available = bufferLength(output);
    assert(0 < available);
    region arena = new region(/* bytes= */ PRODUCT_BYTES, /* allocations= */ 12);
    words first = allocate(arena, MODULES);
    words counts = allocate(arena, MODULES);
    words nominals = allocate(arena, MODULES);
    words descriptors = allocate(arena, /* length= */ 49152);
    words functionNames = allocate(arena, FUNCTIONS);
    bytes types = allocateBytes(arena, 2 * capacity(available / 4, MAX_CLOSURE_LOCAL_TYPES));
    bytes code = allocateBytes(arena, capacity(available, MAX_LINKED_CODE_BYTES));
    words stringStarts = allocate(arena, STRINGS);
    words stringLengths = allocate(arena, STRINGS);
    bytes strings = allocateBytes(arena, CONSTANT_PRODUCT_NAME_BYTES);
    words globals = allocate(arena, /* length= */ 20480);
    words proofs = allocate(arena, CLASSICAL_PROOF_ROWS);

    // Signatures and the final sections share one set of descriptor IDs.
    // Keep the layout rows until the publisher has written their fields.
    region layout = new region(/* bytes= */ LAYOUT_BYTES, /* allocations= */ 5);
    words bases = allocate(layout, MODULES);
    words aggregates = allocate(layout, /* length= */ 36864);
    words cases = allocate(layout, /* length= */ 32768);
    words members = allocate(layout, /* length= */ 65536);
    words typeIds = allocate(layout, /* length= */ 4096);

    // The callable index proves that each identity names its frozen row.
    // The writer can then use that row directly at every call site.
    region work = new region(/* bytes= */ LINK_WORK_BYTES, /* allocations= */ 4);
    bytes names = allocateBytes(work, CONSTANT_PRODUCT_NAME_BYTES);
    bytes identities = allocateBytes(work, /* length= */ 131072);
    words slots = allocate(work, /* length= */ 8192);
    words functions = allocate(work, /* length= */ 8192);
    ExecutableWindow window = compileBodies(
      library,
      archive,
      packages,
      localModules,
      plan,
      identityStarts,
      targets,
      firstImports,
      directCounts,
      order,
      starts,
      lengths,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      classStarts,
      classLengths,
      symbolNames,
      symbolSizes,
      symbolVisibility,
      symbolTypes,
      values,
      resolved,
      first,
      counts,
      nominals,
      descriptors,
      functionNames,
      types,
      code,
      stringStarts,
      stringLengths,
      strings,
      globals,
      proofs,
      names,
      identities,
      slots,
      functions,
      bases,
      aggregates,
      cases,
      members,
      typeIds
    );
    drop(functions);
    drop(slots);
    drop(identities);
    drop(names);
    drop(work);

    if (library) {
      window = appendLibraryEntry(window, plan.rootModule, counts, descriptors, code);
    }

    long length = publishExecutableProducts(
      window,
      bases,
      aggregates,
      cases,
      members,
      typeIds,
      plan.rootModule,
      first,
      counts,
      descriptors,
      functionNames,
      types,
      code,
      stringStarts,
      stringLengths,
      strings,
      globals,
      proofs,
      output
    );
    drop(typeIds);
    drop(members);
    drop(cases);
    drop(aggregates);
    drop(bases);
    drop(layout);

    drop(proofs);
    drop(globals);
    drop(strings);
    drop(stringLengths);
    drop(stringStarts);
    drop(code);
    drop(types);
    drop(functionNames);
    drop(descriptors);
    drop(nominals);
    drop(counts);
    drop(first);
    drop(arena);
    return length;
  }
}
