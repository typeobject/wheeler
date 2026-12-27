//! Freezes signatures in the same dependency order used to emit function bodies.

module wheeler.compiler.closure.callable_inputs;

import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.callable_identities;
import wheeler.compiler.closure.executable_layouts;
import wheeler.compiler.closure.executable_types;
import wheeler.compiler.closure.module_callables;
import wheeler.compiler.closure.plan;
import wheeler.compiler.compiler_program_limits;

classical class CallableInputs {
  private const long MAX_PARAMETERS = 16384;
  private const long TYPE_USE_BYTES = 8 * TYPE_USE_ROWS;
  private const long SCRATCH_BYTES = 8 * (
    512 + 3072 + 8 * MAX_CLOSURE_FUNCTIONS + 2 * MAX_PARAMETERS
  );

  /// The scalar names for each subsequent module start after the callable names.
  public record CallableInputsPlan(long count, long nameBytes, ExecutableLayoutPlan layouts) {}

  private record Headers(long count, long parameters, long nameBytes) {}

  // No synthetic library entry or imported stub receives a final row. The
  // declaration pass visits each dependency first, so the signature order
  // is already the final descriptor order. Check uniqueness before use.
  private void indexIdentities(
    long count,
    borrow byteview identities,
    borrow mut words slots,
    borrow mut words functions
  ) {
    region scratch = new region(/* bytes= */ 65536, /* allocations= */ 2);
    words mapped = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words published = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    mapCallableFunctionRows(
      count,
      identities,
      count,
      identities,
      slots,
      functions,
      mapped,
      published
    );

    long row = 0;
    while (row < count) limit MAX_CLOSURE_FUNCTIONS {
      assert(published[row] == 1);
      assert(mapped[row] == row);
      row += 1;
    }

    drop(published);
    drop(mapped);
    drop(scratch);
  }

  // Finish all identity hashing before releasing the original spellings.
  // Only nonprimitive types need a source range during layout.
  private Headers stageHeaders(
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
    borrow mut words first,
    borrow mut words counts,
    borrow mut words nominals,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words firstParameters,
    borrow mut words parameterCounts,
    borrow mut words effects,
    borrow mut words resultTypes,
    borrow mut words parameterTypes,
    borrow mut words modes,
    borrow mut words uses,
    borrow mut bytes names,
    borrow mut bytes identities,
    borrow mut words slots,
    borrow mut words functions
  ) {
    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 10);
    words imports = allocate(scratch, /* length= */ 512);
    words edges = allocate(scratch, /* length= */ 3072);
    words sourceNames = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words signatures = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words signatureSizes = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words resultStarts = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words resultLengths = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words resultSlots = allocate(scratch, MAX_CLOSURE_FUNCTIONS);
    words parameterStarts = allocate(scratch, MAX_PARAMETERS);
    words parameterLengths = allocate(scratch, MAX_PARAMETERS);
    CountedModuleCallablePlan index = indexCountedModuleCallables(
      archive,
      plan,
      targets,
      firstImports,
      directCounts,
      order,
      starts,
      lengths,
      first,
      counts,
      imports,
      edges,
      nominals,
      owners,
      visibility,
      sourceNames,
      nameLengths,
      signatures,
      signatureSizes,
      bodyStarts,
      bodyLengths,
      parameterCounts,
      firstParameters,
      resultStarts,
      resultLengths,
      effects,
      resultSlots,
      parameterStarts,
      parameterLengths,
      modes
    );
    assert(index.executable);
    drop(resultSlots);
    drop(signatureSizes);
    drop(signatures);
    drop(edges);
    drop(imports);

    // A library may have no callables at all. Entry binding checks
    // the root contract after every module has its final type IDs.
    long count = index.callableCount;
    stageExecutableTypes(
      archive,
      count,
      owners,
      visibility,
      resultStarts,
      resultLengths,
      firstParameters,
      parameterCounts,
      parameterStarts,
      parameterLengths,
      modes,
      resultTypes,
      parameterTypes,
      uses
    );

    // Both WPK and graph ranges address the same immutable input.
    assert(
      publishCallableIdentities(
        archive,
        archive,
        plan.moduleCount,
        localModules,
        count,
        identityStarts,
        owners,
        visibility,
        sourceNames,
        nameLengths,
        resultStarts,
        resultLengths,
        effects,
        firstParameters,
        parameterCounts,
        parameterStarts,
        parameterLengths,
        modes,
        packages,
        identities
      )
    );
    drop(parameterLengths);
    drop(parameterStarts);
    drop(resultLengths);
    drop(resultStarts);

    long bytesUsed = copyCallableNameProducts(
      archive,
      count,
      sourceNames,
      nameLengths,
      nameStarts,
      names
    );
    drop(sourceNames);
    drop(scratch);

    indexIdentities(count, identities, slots, functions);
    return new Headers(count, index.parameterCount, bytesUsed);
  }

  /// Resolve the callable index and declaration layouts together. None
  /// of these private columns reaches body compilation on a failed lookup.
  public CallableInputsPlan indexExecutableCallables(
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
    borrow mut words first,
    borrow mut words counts,
    borrow mut words nominals,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words firstParameters,
    borrow mut words parameterCounts,
    borrow mut words effects,
    borrow mut words resultTypes,
    borrow mut words parameterTypes,
    borrow mut words modes,
    borrow mut words available,
    borrow mut bytes names,
    borrow mut bytes identities,
    borrow mut words slots,
    borrow mut words functions,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut words bases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words descriptors
  ) {
    region arena = new region(/* bytes= */ TYPE_USE_BYTES, /* allocations= */ 1);
    words uses = allocate(arena, TYPE_USE_ROWS);
    Headers headers = stageHeaders(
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
      resultTypes,
      parameterTypes,
      modes,
      uses,
      names,
      identities,
      slots,
      functions
    );

    ExecutableLayoutPlan layouts = linkExecutableLayouts(
      archive,
      plan.moduleCount,
      order,
      targets,
      firstImports,
      directCounts,
      starts,
      lengths,
      moduleStarts,
      moduleLengths,
      nominals,
      uses,
      stringStarts,
      stringLengths,
      strings,
      bases,
      aggregates,
      cases,
      members,
      descriptors
    );
    finishExecutableTypes(
      headers.count,
      /* results= */ true,
      resultTypes,
      uses,
      layouts.aggregates,
      aggregates,
      descriptors
    );
    finishExecutableTypes(
      headers.parameters,
      /* results= */ false,
      parameterTypes,
      uses,
      layouts.aggregates,
      aggregates,
      descriptors
    );
    drop(uses);
    drop(arena);

    long row = 0;
    while (row < headers.count) limit MAX_CLOSURE_FUNCTIONS {
      set(available, row, 1);
      row += 1;
    }

    return new CallableInputsPlan(headers.count, headers.nameBytes, layouts);
  }
}
