//! Compiles one source against its closed local and imported signatures.

module wheeler.compiler.closure.structured_source_module_compiler;

import wheeler.compiler.closure.callable_source_composition;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_product_artifact;
import wheeler.compiler.closure.structured_artifact_directions;
import wheeler.compiler.closure.structured_bindings;
import wheeler.compiler.closure.structured_emission;
import wheeler.compiler.closure.structured_frames;
import wheeler.compiler.closure.structured_source_targets;

classical class StructuredSourceModuleCompiler {
  private const long LOWER_BYTES = 1040384 + SOURCE_CALL_ARGUMENT_ROWS * 16;
  private const long COMPILE_BYTES = 713216 + SOURCE_PROOF_NAMES + SOURCE_PROOF_ROWS * 8;
  private const long MAX_CALLABLES = 64;

  // The frame pass owns the last source lookups. Both writers then use
  // the same statement bases and widths, including the five header locals.
  private CallableSourceCompositionPlan lower(
    StructuredModule unit,
    BoundSource bound,
    borrow mut words globals,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words bodyStarts,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words effects,
    borrow mut words blocks,
    borrow mut words statements,
    borrow mut words sourceConditions,
    borrow mut words sourceLoops,
    borrow mut words localCounts,
    borrow mut words composedCallables,
    borrow mut words composedTypes,
    borrow mut bytes composedCode,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut words results,
    borrow mut bytes identities,
    borrow mut words relocations,
    borrow mut bytes relocationKeys
  ) {
    region arena = new region(/* bytes= */ LOWER_BYTES, /* allocations= */ 18);
    words widths = allocate(arena, 4096);
    words physical = allocate(arena, 4096);
    words bodyRows = allocate(arena, 20480);
    words nestedRows = allocate(arena, 20480);
    words resolvedConditions = allocate(arena, 1536);
    words resolvedLoops = allocate(arena, 2304);
    words loopBases = allocate(arena, 256);
    words positions = allocate(arena, 1024);
    words argumentStarts = allocate(arena, 256);
    words argumentCounts = allocate(arena, 256);
    words arguments = allocate(arena, SOURCE_CALL_ARGUMENT_ROWS);
    words operands = allocate(arena, SOURCE_CALL_ARGUMENT_ROWS);
    words resolvedCalls = allocate(arena, 1024);
    words callWidths = allocate(arena, 256);
    words destinations = allocate(arena, 256);
    words directRows = allocate(arena, 28672);
    words directTypes = allocate(arena, 12288);
    bytes directCode = allocateBytes(arena, 262144);

    StructuredFramePlan frames = planStructuredFrames(
      unit,
      bound,
      globals,
      source,
      symbolNames,
      constantNames,
      constants,
      bodyStarts,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      parameterCounts,
      declaredResults,
      strings,
      effects,
      statements,
      sourceConditions,
      sourceLoops,
      localCounts,
      bodyRows,
      nestedRows,
      widths,
      physical,
      resolvedConditions,
      resolvedLoops,
      loopBases,
      directRows,
      directTypes,
      directCode,
      calls,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      operands,
      resolvedCalls,
      callWidths,
      destinations,
      positions,
      parameterStarts,
      arities,
      parameterTypes,
      results
    );

    CallableSourceCompositionPlan composition = emitStructuredBodies(
      unit,
      bound,
      frames,
      signatureTypes,
      declaredResults,
      blocks,
      statements,
      bodyRows,
      nestedRows,
      widths,
      physical,
      resolvedConditions,
      resolvedLoops,
      loopBases,
      directRows,
      directTypes,
      directCode,
      composedCallables,
      composedTypes,
      composedCode,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      operands,
      resolvedCalls,
      callWidths,
      destinations,
      positions,
      parameterStarts,
      arities,
      parameterTypes,
      identities,
      relocations,
      relocationKeys
    );

    drop(directCode);
    drop(directTypes);
    drop(directRows);
    drop(destinations);
    drop(callWidths);
    drop(resolvedCalls);
    drop(operands);
    drop(arguments);
    drop(argumentCounts);
    drop(argumentStarts);
    drop(positions);
    drop(loopBases);
    drop(resolvedLoops);
    drop(resolvedConditions);
    drop(nestedRows);
    drop(bodyRows);
    drop(physical);
    drop(widths);
    drop(arena);
    return composition;
  }

  // Verification can still reject a result or an inverse. Keep relocations
  // private until artifact publication has checked every direction.
  private SourceProductArtifactPlan publish(
    StructuredModule unit,
    BoundSource bound,
    CallableSourceCompositionPlan composition,
    borrow mut words globals,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words publishedRelocations,
    borrow mut words publishedOwners,
    borrow mut bytes publishedKeys,
    borrow mut bytes output,
    borrow mut bytes identity,
    borrow mut bytes proofNames,
    borrow mut words proofs,
    borrow mut words effects,
    borrow mut words statements,
    borrow mut words composedCallables,
    borrow mut words composedTypes,
    borrow mut bytes composedCode,
    borrow mut words callStatements,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut words results,
    borrow mut words relocations,
    borrow mut bytes relocationKeys
  ) {
    SourceProductArtifactPlan result = publishStructuredArtifactDirections(
      unit.entryCallable,
      bound.calls,
      unit.classNameId,
      unit.globalCount,
      unit.globalProductStart,
      globals,
      unit.callableCount,
      bound.reversible,
      bound.imports,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      effects,
      composedCallables,
      parameterCounts,
      declaredResults,
      functionNameIds,
      composition.typeCount,
      composedTypes,
      composedCode,
      composition.length,
      strings,
      unit.stringBytes,
      unit.stringCount,
      stringStarts,
      stringLengths,
      bound.proofs,
      proofNames,
      proofs,
      output,
      identity
    );

    publishStructuredCallRelocations(
      bound.calls,
      statements,
      callStatements,
      relocations,
      relocationKeys,
      publishedRelocations,
      publishedOwners,
      publishedKeys
    );
    return result;
  }

  private SourceProductArtifactPlan compileBodies(
    StructuredModule unit,
    BoundSource bound,
    borrow mut words globals,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words bodyStarts,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words publishedRelocations,
    borrow mut words publishedOwners,
    borrow mut bytes publishedKeys,
    borrow mut bytes output,
    borrow mut bytes identity,
    borrow mut bytes proofNames,
    borrow mut words proofs,
    borrow mut words effects,
    borrow mut words blocks,
    borrow mut words statements,
    borrow mut words sourceConditions,
    borrow mut words sourceLoops,
    borrow mut words localCounts,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut words results,
    borrow mut bytes identities
  ) {
    region arena = new region(/* bytes= */ 377344, /* allocations= */ 5);
    words composedCallables = allocate(arena, 320);
    words composedTypes = allocate(arena, 12288);
    bytes composedCode = allocateBytes(arena, 262144);
    words relocations = allocate(arena, 768);
    bytes relocationKeys = allocateBytes(arena, 8192);

    CallableSourceCompositionPlan composition = lower(
      unit,
      bound,
      globals,
      source,
      symbolNames,
      constantNames,
      constants,
      bodyStarts,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      signatureTypes,
      parameterCounts,
      declaredResults,
      strings,
      effects,
      blocks,
      statements,
      sourceConditions,
      sourceLoops,
      localCounts,
      composedCallables,
      composedTypes,
      composedCode,
      calls,
      callStatements,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      identities,
      relocations,
      relocationKeys
    );

    SourceProductArtifactPlan result = publish(
      unit,
      bound,
      composition,
      globals,
      parameterCounts,
      declaredResults,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      publishedRelocations,
      publishedOwners,
      publishedKeys,
      output,
      identity,
      proofNames,
      proofs,
      effects,
      statements,
      composedCallables,
      composedTypes,
      composedCode,
      callStatements,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      relocations,
      relocationKeys
    );

    drop(relocationKeys);
    drop(relocations);
    drop(composedCode);
    drop(composedTypes);
    drop(composedCallables);
    drop(arena);
    return result;
  }

  // Keep the compact signature and source rows alive across both passes.
  // The full dependency name table expires before body allocation.
  private SourceProductArtifactPlan compile(
    StructuredModule unit,
    borrow mut words globals,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words callableEffects,
    borrow mut words imports,
    borrow mut words importParameters,
    borrow byteview importNames,
    borrow byteview importIdentities,
    borrow byteview qualifierNames,
    borrow mut words qualifierStarts,
    borrow mut words qualifierLengths,
    borrow mut words qualifierRanks,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words publishedRelocations,
    borrow mut words publishedOwners,
    borrow mut bytes publishedKeys,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    region arena = new region(/* bytes= */ COMPILE_BYTES, /* allocations= */ 15);
    bytes proofNames = allocateBytes(arena, SOURCE_PROOF_NAMES);
    words proofs = allocate(arena, SOURCE_PROOF_ROWS);
    words localCounts = allocate(arena, 64);
    words blocks = allocate(arena, 6144);
    words statements = allocate(arena, 28672);
    words sourceConditions = allocate(arena, 1536);
    words sourceLoops = allocate(arena, 2304);
    words calls = allocate(arena, 1024);
    words callStatements = allocate(arena, 256);
    words parameterStarts = allocate(arena, 4096);
    words arities = allocate(arena, 4096);
    words parameterTypes = allocate(arena, 16384);
    words results = allocate(arena, 4096);
    words effects = allocate(arena, 4096);
    bytes identities = allocateBytes(arena, 131072);

    BoundSource bound = bindStructuredSource(
      unit,
      source,
      constantNames,
      constants,
      callableEffects,
      imports,
      importParameters,
      importNames,
      importIdentities,
      qualifierNames,
      qualifierStarts,
      qualifierLengths,
      qualifierRanks,
      bodyStarts,
      bodyLengths,
      signatureTypes,
      parameterCounts,
      declaredResults,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      proofNames,
      proofs,
      effects,
      blocks,
      statements,
      sourceConditions,
      sourceLoops,
      localCounts,
      calls,
      callStatements,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      identities
    );

    SourceProductArtifactPlan result = compileBodies(
      unit,
      bound,
      globals,
      source,
      symbolNames,
      constantNames,
      constants,
      bodyStarts,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      signatureTypes,
      parameterCounts,
      declaredResults,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      publishedRelocations,
      publishedOwners,
      publishedKeys,
      output,
      identity,
      proofNames,
      proofs,
      effects,
      blocks,
      statements,
      sourceConditions,
      sourceLoops,
      localCounts,
      calls,
      callStatements,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      identities
    );

    drop(identities);
    drop(effects);
    drop(results);
    drop(parameterTypes);
    drop(arities);
    drop(parameterStarts);
    drop(callStatements);
    drop(calls);
    drop(sourceLoops);
    drop(sourceConditions);
    drop(statements);
    drop(blocks);
    drop(localCounts);
    drop(proofs);
    drop(proofNames);
    drop(arena);
    return result;
  }

  private void requireSource(
    StructuredModule unit,
    borrow mut words callableEffects,
    borrow mut words imports,
    borrow mut words importParameters,
    borrow byteview importNames,
    borrow byteview importIdentities,
    borrow byteview qualifierNames,
    borrow mut words qualifierStarts,
    borrow mut words qualifierLengths,
    borrow mut words qualifierRanks,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths
  ) {
    assert(-1 < unit.archiveSourceStart);
    assert(-1 < unit.moduleOwner);
    assert(unit.moduleOwner < 512);
    assert(-1 < unit.firstCallable);
    assert(0 < unit.callableCount);
    assert(unit.callableCount < MAX_CALLABLES + 1);

    assert(unit.firstCallable < 4096 - unit.callableCount + 1);

    assert(bufferLength(callableEffects) == 4096);
    assert(-1 < unit.importedTargetCount);
    assert(unit.importedTargetCount < 4097);
    assert(unit.importedTargetCount < 4096 - unit.callableCount + 1);
    if (0 < unit.importedTargetCount) {
      requireStructuredImportedTargetBuffers(
        imports,
        importParameters,
        importNames,
        importIdentities,
        qualifierNames,
        qualifierStarts,
        qualifierLengths,
        qualifierRanks
      );
    }

    assert(bufferLength(bodyStarts) == 4096);
    assert(bufferLength(bodyLengths) == 4096);
  }

  private void requireColumns(
    StructuredModule unit,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words publishedRelocations,
    borrow mut words publishedOwners,
    borrow mut bytes publishedKeys,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    assert(-1 < unit.symbolCount);
    assert(unit.symbolCount < 16385);
    assert(bufferLength(symbolOwners) == 16384);
    assert(bufferLength(symbolStarts) == 16384);
    assert(bufferLength(symbolLengths) == 16384);
    assert(bufferLength(symbolTypes) == 16384);
    assert(bufferLength(symbolValues) == 16384);
    assert(bufferLength(symbolResolved) == 16384);
    assert(-1 < unit.signatureTypeCount);
    assert(unit.signatureTypeCount < 4097);
    assert(bufferLength(signatureTypes) == 12288);
    assert(bufferLength(parameterCounts) == 64);
    requireStructuredResultTypes(unit.callableCount, declaredResults);

    assert(bufferLength(stringStarts) == 256);
    assert(bufferLength(stringLengths) == 256);
    assert(bufferLength(functionNameIds) == 64);
    assert(bufferLength(publishedRelocations) == 768);
    assert(bufferLength(publishedOwners) == 256);
    assert(bufferLength(publishedKeys) == 8192);
    assert(bufferLength(output) == 32768);
    assert(bufferLength(identity) == 32);
  }

  /// Check all borrowed input and publication windows before the first
  /// scratch allocation. A bad signature cannot publish a partial module.
  public SourceProductArtifactPlan compileStructuredSourceModuleWithTargets(
    long entryCallable,
    long classNameId,
    long globalCount,
    long globalProductStart,
    borrow mut words globals,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview constantNames,
    borrow mut words constants,
    long archiveSourceStart,
    long moduleOwner,
    long firstCallable,
    long callableCount,
    borrow mut words callableEffects,
    long importedTargetCount,
    borrow mut words importedTargetRows,
    borrow mut words importedTargetParameterRows,
    borrow byteview importedTargetNames,
    borrow byteview importedTargetIdentities,
    borrow byteview importedTargetQualifierNames,
    borrow mut words importedTargetQualifierNameStarts,
    borrow mut words importedTargetQualifierNameLengths,
    borrow mut words importedTargetQualifierDependencyRanks,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    long signatureTypeCount,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResultTypes,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut words publishedRelocations,
    borrow mut words publishedRelocationOwners,
    borrow mut bytes publishedRelocationIdentities,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    StructuredModule unit = new StructuredModule(
      entryCallable,
      classNameId,
      globalCount,
      globalProductStart,
      archiveSourceStart,
      moduleOwner,
      firstCallable,
      callableCount,
      importedTargetCount,
      symbolCount,
      signatureTypeCount,
      stringBytes,
      stringCount
    );

    requireSource(
      unit,
      callableEffects,
      importedTargetRows,
      importedTargetParameterRows,
      importedTargetNames,
      importedTargetIdentities,
      importedTargetQualifierNames,
      importedTargetQualifierNameStarts,
      importedTargetQualifierNameLengths,
      importedTargetQualifierDependencyRanks,
      bodyStarts,
      bodyLengths
    );
    requireColumns(
      unit,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      signatureTypes,
      parameterCounts,
      declaredResultTypes,
      stringStarts,
      stringLengths,
      functionNameIds,
      publishedRelocations,
      publishedRelocationOwners,
      publishedRelocationIdentities,
      output,
      identity
    );

    return compile(
      unit,
      globals,
      source,
      symbolNames,
      constantNames,
      constants,
      callableEffects,
      importedTargetRows,
      importedTargetParameterRows,
      importedTargetNames,
      importedTargetIdentities,
      importedTargetQualifierNames,
      importedTargetQualifierNameStarts,
      importedTargetQualifierNameLengths,
      importedTargetQualifierDependencyRanks,
      bodyStarts,
      bodyLengths,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      signatureTypes,
      parameterCounts,
      declaredResultTypes,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      publishedRelocations,
      publishedRelocationOwners,
      publishedRelocationIdentities,
      output,
      identity
    );
  }
}
