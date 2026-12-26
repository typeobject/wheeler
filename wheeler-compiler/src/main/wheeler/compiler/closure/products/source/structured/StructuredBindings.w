//! Binds source claims and compacts the call targets before frame planning.

module wheeler.compiler.closure.structured_bindings;

import wheeler.compiler.closure.referenced_source_call_targets;
import wheeler.compiler.closure.source_call_target_table;
import wheeler.compiler.closure.source_classical_coverage;
import wheeler.compiler.closure.source_loop_products;
import wheeler.compiler.closure.source_module_call_products;
import wheeler.compiler.closure.source_statement_products;
import wheeler.compiler.closure.structured_source_targets;

classical class StructuredBindings {
  private const long MAX_CALLABLES = 64;

  /// Scalar coordinates for one module. All borrowed columns stay with their owners.
  public record StructuredModule(
    long entryCallable,
    long classNameId,
    long globalCount,
    long globalProductStart,
    long archiveSourceStart,
    long moduleOwner,
    long firstCallable,
    long callableCount,
    long importedTargetCount,
    long symbolCount,
    long signatureTypeCount,
    long stringBytes,
    long stringCount
  ) {}

  /// Counts in the private tables after binding claims, statements and calls.
  public record BoundSource(
    long blocks,
    long statements,
    long loops,
    long calls,
    long imports,
    long reversible,
    long proofs
  ) {}

  private SourceClassicalCoveragePlan joinTargets(
    StructuredModule unit,
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words callableEffects,
    borrow mut words imports,
    borrow mut words importParameters,
    borrow byteview importNames,
    borrow byteview importIdentities,
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut bytes proofNames,
    borrow mut words proofs,
    borrow mut words targetEffects,
    borrow mut words localCounts,
    borrow mut words dependencies,
    borrow mut bytes targetNames,
    borrow mut words targetNameStarts,
    borrow mut words targetNameLengths,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words targetResultTypes,
    borrow mut bytes targetIdentities
  ) {
    region arena = new region(/* bytes= */ 458752, /* allocations= */ 8);
    words callableNameStarts = allocate(arena, 4096);
    words callableNameLengths = allocate(arena, 4096);
    words localTargetParameterStarts = allocate(arena, 4096);
    words localTargetParameterCounts = allocate(arena, 4096);
    words localTargetParameterTypes = allocate(arena, 16384);
    words localTargetResultTypes = allocate(arena, 4096);
    words localTargetEffects = allocate(arena, 4096);
    bytes localTargetIdentities = allocateBytes(arena, 131072);

    // Proof scanning borrows three columns before the target pass
    // fills them. The module range uses two cells of the count table.
    SourceClassicalCoveragePlan coverage = materializeSourceClassicalCoverage(
      unit.entryCallable,
      source,
      unit.firstCallable,
      unit.callableCount,
      callableEffects,
      strings,
      unit.stringBytes,
      unit.stringCount,
      stringStarts,
      stringLengths,
      functionNameIds,
      constantNames,
      constants,
      callableNameLengths,
      localTargetParameterStarts,
      callableNameStarts,
      localCounts,
      proofNames,
      proofs
    );
    assert(coverage.valid);

    LocalStructuredTargetPlan localTargets = materializeLocalStructuredTargets(
      unit.firstCallable,
      unit.callableCount,
      strings,
      unit.stringBytes,
      unit.stringCount,
      stringStarts,
      stringLengths,
      functionNameIds,
      parameterCounts,
      callableEffects,
      unit.signatureTypeCount,
      signatureTypes,
      callableNameStarts,
      callableNameLengths,
      localTargetParameterStarts,
      localTargetParameterCounts,
      localTargetParameterTypes,
      localTargetEffects,
      localTargetIdentities
    );
    assert(localTargets.valid);

    long resultTarget = 0;
    while (resultTarget < unit.callableCount) limit MAX_CALLABLES {
      long resultType = declaredResults[resultTarget];
      set(localTargetResultTypes, resultTarget, resultType);
      resultTarget += 1;
    }

    SourceCallTargetTablePlan targetTablePlan = materializeSourceCallTargetTable(
      unit.callableCount,
      strings,
      callableNameStarts,
      callableNameLengths,
      localTargetParameterStarts,
      localTargetParameterCounts,
      localTargetParameterTypes,
      localTargetResultTypes,
      localTargetEffects,
      localTargetIdentities,
      unit.importedTargetCount,
      imports,
      importParameters,
      importNames,
      importIdentities,
      targetNames,
      targetNameStarts,
      targetNameLengths,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      targetResultTypes,
      targetEffects,
      targetIdentities,
      dependencies
    );
    assert(targetTablePlan.valid);

    drop(localTargetIdentities);
    drop(localTargetEffects);
    drop(localTargetResultTypes);
    drop(localTargetParameterTypes);
    drop(localTargetParameterCounts);
    drop(localTargetParameterStarts);
    drop(callableNameLengths);
    drop(callableNameStarts);
    drop(arena);
    return coverage;
  }

  private long discover(
    StructuredModule unit,
    long statementCount,
    borrow utf8 source,
    borrow byteview qualifierNames,
    borrow mut words qualifierStarts,
    borrow mut words qualifierLengths,
    borrow mut words qualifierRanks,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words statements,
    borrow mut words discoveredCalls,
    borrow mut words dependencies,
    borrow mut words callStatements,
    borrow mut bytes targetNames,
    borrow mut words targetNameStarts,
    borrow mut words targetNameLengths,
    borrow mut words targetParameterCounts
  ) {
    SourceModuleCallPlan callPlan = materializeSourceModuleCallProducts(
      source,
      unit.archiveSourceStart,
      unit.firstCallable,
      unit.callableCount,
      bodyStarts,
      bodyLengths,
      targetNames,
      targetNameStarts,
      targetNameLengths,
      targetParameterCounts,
      unit.importedTargetCount,
      dependencies,
      statementCount,
      statements,
      discoveredCalls,
      callStatements
    );
    assert(callPlan.valid);
    long callCount = callPlan.callCount;
    if (0 < unit.importedTargetCount) {
      SourceModuleCallPlan qualifiedCallPlan = appendQualifiedSourceModuleCallProducts(
        source,
        unit.archiveSourceStart,
        unit.firstCallable,
        unit.callableCount,
        bodyStarts,
        bodyLengths,
        targetNames,
        targetNameStarts,
        targetNameLengths,
        targetParameterCounts,
        unit.callableCount,
        unit.importedTargetCount,
        qualifierNames,
        qualifierStarts,
        qualifierLengths,
        qualifierRanks,
        dependencies,
        statementCount,
        statements,
        callPlan.callCount,
        discoveredCalls,
        callStatements
      );
      assert(qualifiedCallPlan.valid);
      callCount = qualifiedCallPlan.callCount;
    }

    return callCount;
  }

  /// Resolve calls against the full name table. Only the local prefix and
  /// referenced imports survive the join, in their original target order.
  public BoundSource bindStructuredSource(
    StructuredModule unit,
    borrow utf8 source,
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
    borrow mut words signatureTypes,
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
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
    region arena = new region(/* bytes= */ 1581056, /* allocations= */ 11);
    bytes targetNames = allocateBytes(arena, 1048576);
    words targetNameStarts = allocate(arena, 4096);
    words targetNameLengths = allocate(arena, 4096);
    words targetParameterStarts = allocate(arena, 4096);
    words targetParameterCounts = allocate(arena, 4096);
    words targetParameterTypes = allocate(arena, 16384);
    words targetResultTypes = allocate(arena, 4096);
    words targetEffects = allocate(arena, 4096);
    bytes targetIdentities = allocateBytes(arena, 131072);
    words dependencies = allocate(arena, 8192);
    words discoveredCalls = allocate(arena, 1024);

    SourceClassicalCoveragePlan coverage = joinTargets(
      unit,
      source,
      constantNames,
      constants,
      callableEffects,
      imports,
      importParameters,
      importNames,
      importIdentities,
      signatureTypes,
      parameterCounts,
      declaredResults,
      strings,
      stringStarts,
      stringLengths,
      functionNameIds,
      proofNames,
      proofs,
      targetEffects,
      localCounts,
      dependencies,
      targetNames,
      targetNameStarts,
      targetNameLengths,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      targetResultTypes,
      targetIdentities
    );

    SourceBlockProductPlan blockPlan = materializeSourceBlockProducts(
      source,
      unit.archiveSourceStart,
      unit.firstCallable,
      unit.callableCount,
      bodyStarts,
      bodyLengths,
      blocks
    );
    assert(blockPlan.valid);

    SourceLoopProductPlan loopPlan = materializeSourceLoopProducts(
      source,
      blockPlan.blockCount,
      blocks,
      statements,
      sourceConditions,
      sourceLoops
    );
    assert(loopPlan.valid);

    long callCount = discover(
      unit,
      loopPlan.statementCount,
      source,
      qualifierNames,
      qualifierStarts,
      qualifierLengths,
      qualifierRanks,
      bodyStarts,
      bodyLengths,
      statements,
      discoveredCalls,
      dependencies,
      callStatements,
      targetNames,
      targetNameStarts,
      targetNameLengths,
      targetParameterCounts
    );

    ReferencedSourceCallTargetPlan referencedTargetPlan = materializeReferencedSourceCallTargets(
      unit.callableCount,
      unit.importedTargetCount,
      callCount,
      discoveredCalls,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      targetResultTypes,
      targetEffects,
      targetIdentities,
      calls,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      effects,
      identities
    );
    assert(referencedTargetPlan.valid);

    BoundSource result = new BoundSource(
      blockPlan.blockCount,
      loopPlan.statementCount,
      loopPlan.loopCount,
      callCount,
      referencedTargetPlan.importedCount,
      coverage.reversibleCallableCount,
      coverage.proofCount
    );

    drop(discoveredCalls);
    drop(dependencies);
    drop(targetIdentities);
    drop(targetEffects);
    drop(targetResultTypes);
    drop(targetParameterTypes);
    drop(targetParameterCounts);
    drop(targetParameterStarts);
    drop(targetNameLengths);
    drop(targetNameStarts);
    drop(targetNames);
    drop(arena);
    return result;
  }
}
