//! Freezes signatures in the same dependency order used to emit function bodies.

module wheeler.compiler.closure.callable_inputs;

import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.callable_identities;
import wheeler.compiler.closure.callable_type_products;
import wheeler.compiler.closure.module_callables;
import wheeler.compiler.closure.plan;
import wheeler.compiler.compiler_program_limits;
import wheeler.crypto.sha256;

classical class CallableInputs {
  private const long MAX_PARAMETERS = 16384;
  private const long SCRATCH_BYTES = 8 * (
    512 + 3072 + 8 * MAX_CLOSURE_FUNCTIONS + 2 * MAX_PARAMETERS
  ) + 32;

  /// The scalar names for each subsequent module start after the callable names.
  public record CallableInputsPlan(long count, long nameBytes) {}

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

  /// Keeps source ranges private until every signature has a type and identity.
  public CallableInputsPlan indexExecutableCallables(
    borrow byteview archive,
    borrow byteview manifest,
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
    borrow mut words functions
  ) {
    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 11);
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

    long count = index.callableCount;
    assert(0 < count);
    AvailablePrimitiveCallableTypePlan types = materializeAvailablePrimitiveCallableTypes(
      archive,
      count,
      index.parameterCount,
      resultStarts,
      resultLengths,
      firstParameters,
      parameterCounts,
      parameterStarts,
      parameterLengths,
      modes,
      resultTypes,
      parameterTypes,
      available
    );
    assert(types.validCount == count);

    bytes packageId = allocateBytes(scratch, /* length= */ 32);
    region hash = new region(/* bytes= */ 1200, /* allocations= */ 3);
    hashSha256(archive, packageId, hash);
    drop(hash);
    assert(
      publishCallableIdentities(
        archive,
        manifest,
        plan.moduleCount,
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
        packageId,
        identities
      )
    );
    drop(packageId);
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
    return new CallableInputsPlan(count, bytesUsed);
  }
}
