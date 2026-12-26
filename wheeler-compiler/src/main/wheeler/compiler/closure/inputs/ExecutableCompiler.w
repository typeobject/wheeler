//! Compiles executable packages from scalar, callable and type products.

module wheeler.compiler.closure.executable_compiler;

import wheeler.compiler.closure.callable_dependency_products;
import wheeler.compiler.closure.callable_inputs;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.executable_products;
import wheeler.compiler.closure.imported_constant_values;
import wheeler.compiler.closure.imported_structured_archive_module_compiler;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.plan;
import wheeler.compiler.closure.scoped_constant_products;
import wheeler.compiler.closure.source_product_artifact;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.constant_product_schema;
import wheeler.compiler.packages.manifest_kinds;

classical class ExecutableCompiler {
  private const long MODULES = 512;
  private const long FUNCTIONS = MAX_CLOSURE_FUNCTIONS;
  private const long PARAMETERS = 16384;
  private const long STRINGS = 16384;
  private const long MODULE_BYTES = 32768;
  private const long LAYOUT_BYTES = (MODULES + 36864 + 32768 + 65536 + 4096) * 8;
  private const long SIGNATURE_BYTES = 8 * (11 * FUNCTIONS + 2 * PARAMETERS);
  private const long LINK_WORK_BYTES = CONSTANT_PRODUCT_NAME_BYTES + 131072 + 2 * 8192 * 8
    + MODULE_BYTES + 4096 * 8;
  private const long MODULE_SCRATCH = 8 * (
    CONSTANT_PRODUCT_ROWS + MAX_CONSTANT_PRODUCTS + 8192 + 768 + 256
  ) + 8192 + 32;
  private const long PRODUCT_BYTES = 8 * (
    3 * MODULES + 49152 + FUNCTIONS + 2 * STRINGS + 20480 + CLASSICAL_PROOF_ROWS
  ) + LINKED_TYPE_BYTES + MAX_LINKED_CODE_BYTES + CONSTANT_PRODUCT_NAME_BYTES;

  private long constantsFor(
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
    borrow mut words constants,
    borrow mut words offsets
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

    long index = 0;
    while (index < count) limit MAX_CONSTANT_PRODUCTS {
      long row = CONSTANT_PRODUCT_HEADER_ROWS + index * CONSTANT_PRODUCT_COLUMNS;
      set(offsets, index, constants[row + CONSTANT_NAME_START]);
      index += 1;
    }

    return count;
  }

  private long dependenciesFor(
    CountedClosurePlan plan,
    long owner,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words targets,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words visibility,
    borrow mut words available,
    borrow mut words dependencies
  ) {
    // The package join has already bound every external edge to a
    // declaration window. A negative rank here would bypass that check.
    assert(plan.externalCount == 0);
    region external = new region(/* bytes= */ 66560, /* allocations= */ 4);
    words externalFirst = allocate(external, /* length= */ 64);
    words externalCounts = allocate(external, /* length= */ 64);
    words externalVisibility = allocate(external, FUNCTIONS);
    words externalAvailable = allocate(external, FUNCTIONS);
    long count = packCallableDependencyProducts(
      plan.moduleCount,
      plan.externalCount,
      owner,
      firstImports,
      directCounts,
      targets,
      first,
      counts,
      visibility,
      available,
      externalFirst,
      externalCounts,
      externalVisibility,
      externalAvailable,
      dependencies
    );
    drop(externalAvailable);
    drop(externalVisibility);
    drop(externalCounts);
    drop(externalFirst);
    drop(external);
    return count;
  }

  private long compileModule(
    CountedClosurePlan plan,
    long owner,
    borrow byteview archive,
    long start,
    long length,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words targets,
    borrow mut words firstSymbols,
    borrow mut words symbolCounts,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    long classStart,
    long classLength,
    borrow mut words symbolNames,
    borrow mut words symbolSizes,
    borrow mut words symbolVisibility,
    borrow mut words types,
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
    borrow mut words available,
    borrow mut bytes names,
    borrow byteview identities,
    borrow mut words slots,
    borrow mut words functions,
    borrow mut words instructionTargets,
    borrow mut bytes artifact
  ) {
    region scratch = new region(/* bytes= */ MODULE_SCRATCH, /* allocations= */ 7);
    words constants = allocate(scratch, CONSTANT_PRODUCT_ROWS);
    words offsets = allocate(scratch, MAX_CONSTANT_PRODUCTS);
    long constantCount = constantsFor(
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
      types,
      values,
      resolved,
      signatures.nameBytes,
      names,
      constants,
      offsets
    );

    words dependencies = allocate(scratch, /* length= */ 8192);
    long dependencyCount = dependenciesFor(
      plan,
      owner,
      firstImports,
      directCounts,
      targets,
      first,
      counts,
      visibility,
      available,
      dependencies
    );
    long kind = PACKAGE_TARGET_LIBRARY;
    if (owner == plan.rootModule) {
      kind = PACKAGE_TARGET_TOOL;
    }

    words relocations = allocate(scratch, /* length= */ 768);
    words callers = allocate(scratch, /* length= */ 256);
    bytes imports = allocateBytes(scratch, /* length= */ 8192);
    bytes identity = allocateBytes(scratch, /* length= */ 32);
    SourceProductArtifactPlan product = compileStructuredArchiveModuleWithImportedTargets(
      kind,
      archive,
      start,
      length,
      owner,
      classStart,
      classLength,
      first[owner],
      counts[owner],
      bodyStarts,
      bodyLengths,
      constantCount,
      constants,
      names,
      offsets,
      dependencyCount,
      dependencies,
      firstParameters,
      parameterCounts,
      results,
      effects,
      parameters,
      modes,
      names,
      nameStarts,
      nameLengths,
      identities,
      owners,
      archive,
      moduleStarts,
      moduleLengths,
      signatures.count,
      identities,
      slots,
      functions,
      relocations,
      callers,
      imports,
      instructionTargets,
      artifact,
      identity
    );
    drop(identity);
    drop(imports);
    drop(callers);
    drop(relocations);
    drop(dependencies);
    drop(offsets);
    drop(constants);
    drop(scratch);
    return product.length;
  }

  private ExecutableWindow compileBodies(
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
    borrow mut bytes artifact,
    borrow mut words instructionTargets,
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

    ExecutableWindow window = linkModules(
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
      available,
      names,
      identities,
      slots,
      functions,
      artifact,
      instructionTargets,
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
    drop(modes);
    drop(parameters);
    drop(available);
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

  private ExecutableWindow linkModules(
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
    borrow mut words available,
    borrow mut bytes names,
    borrow byteview identities,
    borrow mut words slots,
    borrow mut words functions,
    borrow mut bytes artifact,
    borrow mut words instructionTargets,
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
    // The final name, code and descriptor columns outlive this loop. The
    // module artifact and its stub-to-function map are overwritten together.
    ExecutableWindow window = emptyExecutableWindow(signatures.layouts);
    long rank = 0;
    while (rank < plan.moduleCount) limit MODULES {
      long owner = order[rank];
      assert(first[owner] == window.functions);
      if (0 < counts[owner]) {
        long length = compileModule(
          plan,
          owner,
          archive,
          starts[owner],
          lengths[owner],
          firstImports,
          directCounts,
          targets,
          firstSymbols,
          symbolCounts,
          moduleStarts,
          moduleLengths,
          classStarts[owner],
          classLengths[owner],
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
          available,
          names,
          identities,
          slots,
          functions,
          instructionTargets,
          artifact
        );
        window = appendExecutableProduct(
          window,
          archive,
          moduleStarts[owner],
          moduleLengths[owner],
          owner,
          owner == plan.rootModule,
          counts[owner],
          artifact,
          length,
          instructionTargets,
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

      rank += 1;
    }

    assert(window.functions == signatures.count);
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

    // The call index and the current module live only until the last
    // relocation. Return their storage before allocating the final sections.
    region work = new region(/* bytes= */ LINK_WORK_BYTES, /* allocations= */ 6);
    bytes names = allocateBytes(work, CONSTANT_PRODUCT_NAME_BYTES);
    bytes identities = allocateBytes(work, /* length= */ 131072);
    words slots = allocate(work, /* length= */ 8192);
    words functions = allocate(work, /* length= */ 8192);
    bytes artifact = allocateBytes(work, MODULE_BYTES);
    words instructionTargets = allocate(work, /* length= */ 4096);
    ExecutableWindow window = compileBodies(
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
      artifact,
      instructionTargets,
      bases,
      aggregates,
      cases,
      members,
      typeIds
    );
    drop(instructionTargets);
    drop(artifact);
    drop(functions);
    drop(slots);
    drop(identities);
    drop(names);
    drop(work);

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
