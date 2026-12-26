//! Materializes dependency call targets before archive-owned structured compilation.

module wheeler.compiler.closure.imported_structured_archive_module_compiler;

import wheeler.compiler.closure.archive_structured_source_module_compiler;
import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.compiled_function_products;
import wheeler.compiler.closure.imported_call_qualifier_products;
import wheeler.compiler.closure.imported_source_call_targets;
import wheeler.compiler.closure.source_call_relocation_link_products;
import wheeler.compiler.closure.source_product_artifact;

classical class ImportedStructuredArchiveModuleCompiler {
  private const long MAX_CALLS = 256;
  private const long ID_BYTES = 32;
  private const long ARTIFACT_BYTES = 32768;
  private const long RELOCATION_ROWS = 3 * MAX_CALLS;
  private const long RELOCATION_BYTES = MAX_CALLS * ID_BYTES;
  private const long PUBLICATION_BYTES = ARTIFACT_BYTES + ID_BYTES + RELOCATION_BYTES + (
    MAX_CALLS + RELOCATION_ROWS
  ) * 8;

  // A local call already has its module-relative ID. Only a direct import
  // needs an identity lookup. Keep those rows in source order. The write
  // cursor never passes the read cursor, so the private table can shrink in place.
  private long selectImports(
    long count,
    long targetCount,
    borrow byteview targets,
    borrow mut words rows,
    borrow mut words owners,
    borrow mut bytes identities
  ) {
    long used = 0;
    long row = 0;
    while (row < count) limit MAX_CALLS {
      boolean imported = false;
      long target = 0;
      while (target < targetCount) limit 4096 {
        if (sameCallableIdentity(identities, row, targets, target)) {
          assert(imported == false);
          imported = true;
        }

        target += 1;
      }

      if (imported) {
        if (used < row) {
          set(rows, used, rows[row]);
          set(rows, 256 + used, rows[256 + row]);
          set(rows, 512 + used, rows[512 + row]);
          set(owners, used, owners[row]);

          long offset = 0;
          while (offset < ID_BYTES) limit ID_BYTES {
            setByte(identities, used * ID_BYTES + offset, identities[row * ID_BYTES + offset]);
            offset += 1;
          }
        }

        used += 1;
      }

      row += 1;
    }

    return used;
  }

  private void copyBytes(borrow byteview source, long length, borrow mut bytes target) {
    long index = 0;
    while (index < length) limit ARTIFACT_BYTES {
      setByte(target, index, source[index]);
      index += 1;
    }
  }

  // Bind every relocation while the artifact and its identity are private.
  // The decoder also proves that the selected instruction belongs to the
  // local prefix rather than a library entry or an imported verifier stub.
  private SourceProductArtifactPlan publishModule(
    SourceProductArtifactPlan product,
    long callableCount,
    long targetCount,
    borrow byteview targets,
    long finalFunctionCount,
    borrow byteview finalFunctionIdentities,
    borrow mut words hashSlots,
    borrow mut words hashFunctions,
    borrow mut words rows,
    borrow mut words owners,
    borrow mut bytes identities,
    borrow byteview stagedArtifact,
    borrow byteview stagedIdentity,
    borrow mut words relocationRows,
    borrow mut words relocationOwners,
    borrow mut bytes relocationIdentities,
    borrow mut words instructionTargets,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    assert(bufferLength(relocationRows) == RELOCATION_ROWS);
    assert(bufferLength(relocationOwners) == MAX_CALLS);
    assert(bufferLength(relocationIdentities) == RELOCATION_BYTES);
    assert(bufferLength(artifact) == ARTIFACT_BYTES);
    assert(bufferLength(identity) == ID_BYTES);
    assert(0 < product.length);
    assert(product.length < ARTIFACT_BYTES + 1);
    long count = selectImports(
      product.relocationCount,
      targetCount,
      targets,
      rows,
      owners,
      identities
    );

    region decoded = new region(/* bytes= */ 201728, /* allocations= */ 2);
    words functions = allocate(decoded, /* length= */ 640);
    words instructions = allocate(decoded, /* length= */ 24576);
    CompiledFunctionPlan compiled = indexCompiledFunctionProducts(
      stagedArtifact,
      product.length,
      functions,
      instructions
    );
    SourceCallRelocationLinkPlan linked = materializeSourceCallRelocationLinkProducts(
      callableCount,
      compiled.functionCount,
      compiled.instructionCount,
      instructions,
      count,
      rows,
      owners,
      identities,
      finalFunctionCount,
      finalFunctionIdentities,
      hashSlots,
      hashFunctions,
      instructionTargets,
      /* moduleMap= */ true
    );
    drop(instructions);
    drop(functions);
    drop(decoded);

    copyBytes(stagedArtifact, product.length, artifact);
    copyBytes(stagedIdentity, ID_BYTES, identity);
    copyBytes(identities, count * ID_BYTES, relocationIdentities);
    long row = 0;
    while (row < count) limit MAX_CALLS {
      set(relocationRows, row, rows[row]);
      set(relocationRows, 256 + row, rows[256 + row]);
      set(relocationRows, 512 + row, rows[512 + row]);
      set(relocationOwners, row, owners[row]);
      row += 1;
    }

    return new SourceProductArtifactPlan(
      product.length,
      product.codeStart,
      product.functionCount,
      product.maxLocalCount,
      linked.relocationCount
    );
  }

  /// Publishes one archive module from closed value and direct-callable products.
  public SourceProductArtifactPlan compileStructuredArchiveModuleWithImportedTargets(
    long targetKind,
    borrow byteview archive,
    long sourceStart,
    long sourceLength,
    long moduleOwner,
    long classNameStart,
    long classNameLength,
    long firstCallable,
    long callableCount,
    borrow mut words callableBodyStarts,
    borrow mut words callableBodyLengths,
    long importedValueCount,
    borrow mut words importedValueRows,
    borrow byteview importedValueNames,
    borrow mut words importedValueNameStarts,
    long dependencyCount,
    borrow mut words dependencyRows,
    borrow mut words callableFirstParameters,
    borrow mut words callableParameterCounts,
    borrow mut words callableResultTypes,
    borrow mut words callableEffects,
    borrow mut words parameterTypes,
    borrow mut words parameterModes,
    borrow byteview callableNames,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow byteview callableIdentities,
    borrow mut words callableOwners,
    borrow byteview moduleNames,
    borrow mut words moduleNameStarts,
    borrow mut words moduleNameLengths,
    long finalFunctionCount,
    borrow byteview finalFunctionIdentities,
    borrow mut words hashSlots,
    borrow mut words hashFunctions,
    borrow mut words relocationRows,
    borrow mut words relocationOwners,
    borrow mut bytes relocationIdentities,
    borrow mut words instructionTargets,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    region targets = new region(/* bytes= */ 1703936, /* allocations= */ 4);
    words targetRows = allocate(targets, /* length= */ 32768);
    words targetParameterRows = allocate(targets, /* length= */ 32768);
    bytes targetNames = allocateBytes(targets, /* length= */ 1048576);
    bytes targetIdentities = allocateBytes(targets, /* length= */ 131072);
    ImportedSourceCallTargetPlan targetPlan = materializeImportedSourceCallTargets(
      dependencyCount,
      dependencyRows,
      callableNames,
      callableNameStarts,
      callableNameLengths,
      callableFirstParameters,
      callableParameterCounts,
      callableResultTypes,
      callableEffects,
      parameterTypes,
      parameterModes,
      callableIdentities,
      targetRows,
      targetParameterRows,
      targetNames,
      targetIdentities
    );
    assert(targetPlan.valid);

    region qualifiers = new region(/* bytes= */ 1146880, /* allocations= */ 4);
    bytes qualifierNames = allocateBytes(qualifiers, /* length= */ 1048576);
    words qualifierNameStarts = allocate(qualifiers, /* length= */ 4096);
    words qualifierNameLengths = allocate(qualifiers, /* length= */ 4096);
    words qualifierDependencyRanks = allocate(qualifiers, /* length= */ 4096);
    ImportedCallQualifierPlan qualifierPlan = materializeImportedCallQualifierProducts(
      targetPlan.targetCount,
      targetRows,
      callableOwners,
      moduleNames,
      moduleNameStarts,
      moduleNameLengths,
      qualifierNames,
      qualifierNameStarts,
      qualifierNameLengths,
      qualifierDependencyRanks
    );
    assert(qualifierPlan.valid);

    region publication = new region(/* bytes= */ PUBLICATION_BYTES, /* allocations= */ 5);
    bytes stagedArtifact = allocateBytes(publication, ARTIFACT_BYTES);
    bytes stagedIdentity = allocateBytes(publication, ID_BYTES);
    words rows = allocate(publication, RELOCATION_ROWS);
    words owners = allocate(publication, MAX_CALLS);
    bytes identities = allocateBytes(publication, RELOCATION_BYTES);
    SourceProductArtifactPlan product = compileStructuredArchiveModuleWithTargetView(
      targetKind,
      archive,
      sourceStart,
      sourceLength,
      moduleOwner,
      moduleNames,
      moduleNameStarts[moduleOwner],
      moduleNameLengths[moduleOwner],
      classNameStart,
      classNameLength,
      firstCallable,
      callableCount,
      targetPlan.targetCount,
      targetRows,
      targetParameterRows,
      targetNames,
      targetIdentities,
      qualifierNames,
      qualifierNameStarts,
      qualifierNameLengths,
      qualifierDependencyRanks,
      callableBodyStarts,
      callableBodyLengths,
      importedValueCount,
      importedValueRows,
      importedValueNames,
      importedValueNameStarts,
      callableFirstParameters,
      callableParameterCounts,
      callableResultTypes,
      callableEffects,
      parameterTypes,
      parameterModes,
      callableNames,
      callableNameStarts,
      callableNameLengths,
      rows,
      owners,
      identities,
      stagedArtifact,
      stagedIdentity
    );
    drop(qualifierDependencyRanks);
    drop(qualifierNameLengths);
    drop(qualifierNameStarts);
    drop(qualifierNames);
    drop(qualifiers);
    drop(targetNames);
    drop(targetParameterRows);
    drop(targetRows);

    SourceProductArtifactPlan result = publishModule(
      product,
      callableCount,
      targetPlan.targetCount,
      targetIdentities,
      finalFunctionCount,
      finalFunctionIdentities,
      hashSlots,
      hashFunctions,
      rows,
      owners,
      identities,
      stagedArtifact,
      stagedIdentity,
      relocationRows,
      relocationOwners,
      relocationIdentities,
      instructionTargets,
      artifact,
      identity
    );
    drop(identities);
    drop(owners);
    drop(rows);
    drop(stagedIdentity);
    drop(stagedArtifact);
    drop(publication);
    drop(targetIdentities);
    drop(targets);
    return result;
  }
}
