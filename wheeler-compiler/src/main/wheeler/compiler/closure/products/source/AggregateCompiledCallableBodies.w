//! Stages the primitive and supplemental products of one aggregate-aware source.

module wheeler.compiler.closure.aggregate_compiled_callable_bodies;

import wheeler.compiler.closure.aggregate_primitive_compiler;
import wheeler.compiler.closure.aggregate_source_bindings;
import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.closure.source_product_artifact;
import wheeler.compiler.compiler_token_limits;

classical class AggregateCompiledCallableBodies {
  private const long SOURCE_BYTES = 32768;
  private const long IDENTITY_BYTES = 32;
  private const long SUPPLEMENTAL_BYTES = 12288;
  private const long FUNCTIONS = 64 * 10;
  private const long INSTRUCTIONS = 4096 * 6;

  // Only the seventeen published word tables and three byte windows span
  // the whole transaction. Binding and projection release their temporary
  // columns before composition holds two indexes and a placement table.
  private const long SOURCE_ROWS = 4096 * 6 + 1024 * 7 + 64 + 512 * 12;
  private const long OPERATION_ROWS = 256 * (2 + 3 + 3 + 4 + 6) + 1024;
  private const long FINAL_ROWS = FUNCTIONS + INSTRUCTIONS + 4096 + 16384 * 7;
  private const long INDEX_ROWS = 2 * (FUNCTIONS + INSTRUCTIONS) + 256 * 3;
  private const long STAGING_BYTES = 8 * (SOURCE_ROWS + OPERATION_ROWS + FINAL_ROWS + INDEX_ROWS)
    + SOURCE_BYTES + SUPPLEMENTAL_BYTES + IDENTITY_BYTES;
  private const long STAGING_BUFFERS = 17 + 3 + 5;

  /// Reports one primitive product and its source-local aggregate code product.
  public record AggregateCompiledCallableBody(
    long length,
    long functionCount,
    long maxLocalCount,
    long supplementalInstructionCount,
    long supplementalLength,
    long composedInstructionCount
  ) {}

  /// Keeps the original archive and class windows together through projection.
  public record AggregateSourceRequest(
    long targetKind,
    long sourceStart,
    long sourceLength,
    long classNameStart,
    long classNameLength,
    long constantCount,
    long moduleOwner
  ) {}

  private record Products(
    BoundAggregateOperations bound,
    SourceProductArtifactPlan primitive,
    long nominalCount,
    long composedCount
  ) {}

  // Validate the class in archive coordinates before subtracting the
  // source base. No allocation, including the count record, precedes this.
  private void requireSource(AggregateSourceRequest request, long length) {
    long start = request.sourceStart;
    long size = request.sourceLength;
    assert(0 < size);
    assert(size < SOURCE_BYTES + 1);
    assert(aggregateWindow(start, size, length));
    assert((request.classNameStart < start) == false);
    assert(0 < request.classNameLength);
    assert(request.classNameLength < MAX_QUALIFIED_NAME_BYTES + 1);
    assert(aggregateWindow(request.classNameStart, request.classNameLength, start + size));
    assert(aggregateWindow(request.moduleOwner, 1, 512));
  }

  private void requireBackings(
    borrow mut words projections,
    borrow mut words carriers,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words locals,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words arguments,
    borrow mut words placements,
    borrow mut words constructors,
    borrow mut words fields,
    borrow mut words resolved,
    borrow mut words functions,
    borrow mut words instructions,
    borrow mut words selectors,
    borrow mut words nominalRows,
    borrow mut words carrierRows,
    borrow mut bytes code,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    assert(bufferLength(projections) == 512 * 8);
    assert(bufferLength(carriers) == 512 * 4);
    assert(bufferLength(statements) == 4096 * 6);
    assert(bufferLength(values) == 1024 * 7);
    assert(bufferLength(locals) == 64);
    assert(bufferLength(destinations) == 256);
    assert(bufferLength(owners) == 256);
    assert(bufferLength(arguments) == 1024);
    assert(bufferLength(placements) == 256 * 3);
    assert(bufferLength(constructors) == 256 * 3);
    assert(bufferLength(fields) == 256 * 4);
    assert(bufferLength(resolved) == 256 * 6);
    assert(bufferLength(functions) == FUNCTIONS);
    assert(bufferLength(instructions) == INSTRUCTIONS);
    assert(bufferLength(selectors) == 4096);
    assert(bufferLength(nominalRows) == 16384 * 3);
    assert(bufferLength(carrierRows) == 16384 * 4);
    assert(bufferLength(code) == SUPPLEMENTAL_BYTES);
    assert(bufferLength(artifact) == SOURCE_BYTES);
    assert(bufferLength(identity) == IDENTITY_BYTES);
  }

  private void requireCounts(
    long aggregates,
    long cases,
    long members,
    long operations,
    long arguments,
    long references,
    long first,
    long callables,
    long imports,
    long calls
  ) {
    assert(aggregateWindow(0, aggregates, 64));
    assert(aggregateWindow(0, cases, 128));
    assert(aggregateWindow(0, members, 256));
    assert(aggregateWindow(0, operations, 256));
    assert(aggregateWindow(0, arguments, 1024));
    assert(aggregateWindow(0, references, 512));
    assert(aggregateWindow(first, callables, 4096));
    assert(callables < 65);
    assert(aggregateWindow(0, imports, 64));
    assert(aggregateWindow(0, calls, 256));
  }

  /// Checks caller storage and source counts before starting a private transaction.
  public AggregateCompiledCallableBody compileAggregateSourceModuleProductWithImports(
    borrow byteview sourceArchive,
    AggregateSourceRequest request,
    borrow mut words constants,
    borrow byteview constantNames,
    borrow mut words constantNameStarts,
    long aggregateCount,
    borrow mut words aggregateRows,
    long localCaseCount,
    borrow mut words localCaseRows,
    long localMemberCount,
    borrow mut words localMemberRows,
    long operationCount,
    borrow mut words operationRows,
    long argumentCount,
    borrow mut words argumentRows,
    long localNominalReferenceCount,
    borrow mut words localNominalReferenceRows,
    borrow mut words localNominalProjectionRows,
    borrow mut words localCarrierRows,
    long firstLocalCallable,
    long localCallableCount,
    borrow mut words localCallableBodyStarts,
    borrow mut words localCallableBodyLengths,
    borrow mut words localStatementRows,
    borrow mut words localValueRows,
    borrow mut words localFunctionLocalCounts,
    borrow mut words localDestinationRows,
    borrow mut words localOwnerRows,
    borrow mut words localArgumentRows,
    borrow mut words localPlacementRows,
    borrow mut words localConstructorTargetRows,
    borrow mut words localProjectionTargetRows,
    borrow mut words localResolvedOperationRows,
    borrow mut bytes supplementalCode,
    borrow mut words localComposedFunctionRows,
    borrow mut words localComposedInstructionRows,
    borrow mut words localArtifactSelectors,
    long firstRecordTypeId,
    long firstVariantTypeId,
    long nominalReferenceCount,
    borrow mut words nominalReferenceRows,
    borrow mut words carrierFunctionRows,
    borrow mut words carrierLocalRows,
    borrow mut words importedAggregateRows,
    borrow mut words nominalProjectionRows,
    borrow mut words carrierProjectionRows,
    long callCount,
    borrow mut words callRows,
    borrow mut words callableEffects,
    borrow mut words callableFirstParameters,
    borrow mut words callableParameterCounts,
    borrow mut words callableResultTypes,
    borrow mut words parameterTypes,
    borrow mut words parameterModes,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    requireSource(request, bufferLength(sourceArchive));
    requireBackings(
      localNominalProjectionRows,
      localCarrierRows,
      localStatementRows,
      localValueRows,
      localFunctionLocalCounts,
      localDestinationRows,
      localOwnerRows,
      localArgumentRows,
      localPlacementRows,
      localConstructorTargetRows,
      localProjectionTargetRows,
      localResolvedOperationRows,
      localComposedFunctionRows,
      localComposedInstructionRows,
      localArtifactSelectors,
      nominalProjectionRows,
      carrierProjectionRows,
      supplementalCode,
      artifact,
      identity
    );
    requireCounts(
      aggregateCount,
      localCaseCount,
      localMemberCount,
      operationCount,
      argumentCount,
      localNominalReferenceCount,
      firstLocalCallable,
      localCallableCount,
      nominalReferenceCount,
      callCount
    );

    AggregateDimensions counts = new AggregateDimensions(
      aggregateCount,
      localCaseCount,
      localMemberCount,
      operationCount,
      argumentCount,
      localNominalReferenceCount,
      firstLocalCallable,
      localCallableCount,
      firstRecordTypeId,
      firstVariantTypeId,
      nominalReferenceCount,
      callCount
    );
    return stage(
      request,
      counts,
      sourceArchive,
      constants,
      constantNames,
      constantNameStarts,
      aggregateRows,
      localCaseRows,
      localMemberRows,
      operationRows,
      argumentRows,
      localNominalReferenceRows,
      localCallableBodyStarts,
      localCallableBodyLengths,
      nominalReferenceRows,
      carrierFunctionRows,
      carrierLocalRows,
      importedAggregateRows,
      callRows,
      callableEffects,
      callableFirstParameters,
      callableParameterCounts,
      callableResultTypes,
      parameterTypes,
      parameterModes,
      localNominalProjectionRows,
      localCarrierRows,
      localStatementRows,
      localValueRows,
      localFunctionLocalCounts,
      localDestinationRows,
      localOwnerRows,
      localArgumentRows,
      localPlacementRows,
      localConstructorTargetRows,
      localProjectionTargetRows,
      localResolvedOperationRows,
      localComposedFunctionRows,
      localComposedInstructionRows,
      localArtifactSelectors,
      nominalProjectionRows,
      carrierProjectionRows,
      supplementalCode,
      artifact,
      identity
    );
  }

  // This frame alone sees both sets of outputs. The producer gets only
  // private buffers. The publisher gets no source or unvalidated counts.
  private AggregateCompiledCallableBody stage(
    AggregateSourceRequest request,
    AggregateDimensions counts,
    borrow byteview source,
    borrow mut words constants,
    borrow byteview names,
    borrow mut words nameStarts,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words operations,
    borrow mut words arguments,
    borrow mut words references,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words imports,
    borrow mut words carrierFunctions,
    borrow mut words carrierLocals,
    borrow mut words importedAggregates,
    borrow mut words calls,
    borrow mut words effects,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words results,
    borrow mut words types,
    borrow mut words modes,
    borrow mut words projections,
    borrow mut words carriers,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words locals,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words operands,
    borrow mut words placements,
    borrow mut words constructors,
    borrow mut words fields,
    borrow mut words resolved,
    borrow mut words functions,
    borrow mut words instructions,
    borrow mut words selectors,
    borrow mut words nominalRows,
    borrow mut words carrierRows,
    borrow mut bytes code,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    region sourceArena = new region(STAGING_BYTES, STAGING_BUFFERS);
    words stagedLocalProjections = allocate(sourceArena, 4096);
    words stagedLocalCarriers = allocate(sourceArena, 2048);
    words stagedStatements = allocate(sourceArena, 24576);
    words stagedValues = allocate(sourceArena, 7168);
    words stagedLocalCounts = allocate(sourceArena, 64);
    words stagedDestinations = allocate(sourceArena, 256);
    words stagedOwners = allocate(sourceArena, 256);
    words stagedArguments = allocate(sourceArena, 1024);
    words stagedPlacements = allocate(sourceArena, 768);
    words stagedConstructorTargets = allocate(sourceArena, 768);
    words stagedProjectionTargets = allocate(sourceArena, 1024);
    words stagedResolvedOperations = allocate(sourceArena, 1536);
    words stagedComposedFunctions = allocate(sourceArena, FUNCTIONS);
    words stagedComposedInstructions = allocate(sourceArena, INSTRUCTIONS);
    words stagedArtifactSelectors = allocate(sourceArena, 4096);
    words stagedProjections = allocate(sourceArena, 49152);
    words stagedCarrierProjections = allocate(sourceArena, 65536);
    bytes stagedSupplementalCode = allocateBytes(sourceArena, SUPPLEMENTAL_BYTES);
    bytes stagedArtifact = allocateBytes(sourceArena, SOURCE_BYTES);
    bytes stagedIdentity = allocateBytes(sourceArena, IDENTITY_BYTES);

    Products plan = produce(
      sourceArena,
      request,
      counts,
      source,
      constants,
      names,
      nameStarts,
      aggregates,
      cases,
      members,
      operations,
      arguments,
      references,
      starts,
      lengths,
      imports,
      carrierFunctions,
      carrierLocals,
      importedAggregates,
      calls,
      effects,
      first,
      arities,
      results,
      types,
      modes,
      stagedLocalProjections,
      stagedLocalCarriers,
      stagedStatements,
      stagedValues,
      stagedLocalCounts,
      stagedDestinations,
      stagedOwners,
      stagedArguments,
      stagedPlacements,
      stagedConstructorTargets,
      stagedProjectionTargets,
      stagedResolvedOperations,
      stagedComposedFunctions,
      stagedComposedInstructions,
      stagedArtifactSelectors,
      stagedProjections,
      stagedCarrierProjections,
      stagedSupplementalCode,
      stagedArtifact,
      stagedIdentity
    );
    AggregateCompiledCallableBody report = publish(
      counts,
      plan,
      stagedLocalProjections,
      stagedLocalCarriers,
      stagedStatements,
      stagedValues,
      stagedLocalCounts,
      stagedDestinations,
      stagedOwners,
      stagedArguments,
      stagedPlacements,
      stagedConstructorTargets,
      stagedProjectionTargets,
      stagedResolvedOperations,
      stagedComposedFunctions,
      stagedComposedInstructions,
      stagedArtifactSelectors,
      stagedProjections,
      stagedCarrierProjections,
      stagedSupplementalCode,
      stagedArtifact,
      stagedIdentity,
      projections,
      carriers,
      statements,
      values,
      locals,
      destinations,
      owners,
      operands,
      placements,
      constructors,
      fields,
      resolved,
      functions,
      instructions,
      selectors,
      nominalRows,
      carrierRows,
      code,
      artifact,
      identity
    );

    drop(stagedIdentity);
    drop(stagedArtifact);
    drop(stagedSupplementalCode);
    drop(stagedCarrierProjections);
    drop(stagedProjections);
    drop(stagedArtifactSelectors);
    drop(stagedComposedInstructions);
    drop(stagedComposedFunctions);
    drop(stagedResolvedOperations);
    drop(stagedProjectionTargets);
    drop(stagedConstructorTargets);
    drop(stagedPlacements);
    drop(stagedArguments);
    drop(stagedOwners);
    drop(stagedDestinations);
    drop(stagedLocalCounts);
    drop(stagedValues);
    drop(stagedStatements);
    drop(stagedLocalCarriers);
    drop(stagedLocalProjections);
    drop(sourceArena);
    return report;
  }

  private Products produce(
    borrow mut region arena,
    AggregateSourceRequest request,
    AggregateDimensions counts,
    borrow byteview source,
    borrow mut words constants,
    borrow byteview names,
    borrow mut words nameStarts,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    borrow mut words operations,
    borrow mut words arguments,
    borrow mut words references,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words imports,
    borrow mut words carrierFunctions,
    borrow mut words carrierLocals,
    borrow mut words importedAggregates,
    borrow mut words calls,
    borrow mut words effects,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words results,
    borrow mut words types,
    borrow mut words modes,
    borrow mut words projections,
    borrow mut words carriers,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words locals,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words operands,
    borrow mut words placements,
    borrow mut words constructors,
    borrow mut words fields,
    borrow mut words resolved,
    borrow mut words functions,
    borrow mut words instructions,
    borrow mut words selectors,
    borrow mut words nominalRows,
    borrow mut words carrierRows,
    borrow mut bytes code,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    BoundAggregateOperations bound = bindAggregateOperations(
      arena,
      counts,
      source,
      request.sourceStart,
      request.sourceLength,
      aggregates,
      cases,
      members,
      operations,
      arguments,
      references,
      starts,
      lengths,
      statements,
      values,
      locals,
      projections,
      destinations,
      owners,
      operands,
      placements,
      constructors,
      fields,
      resolved,
      code
    );

    bytes projected = allocateBytes(arena, SOURCE_BYTES);
    AggregateProjection projection = stageAggregateProjection(
      arena,
      counts,
      source,
      request.sourceStart,
      request.sourceLength,
      request.moduleOwner,
      aggregates,
      operations,
      references,
      projections,
      carriers,
      imports,
      carrierFunctions,
      carrierLocals,
      importedAggregates,
      nominalRows,
      carrierRows,
      calls,
      effects,
      first,
      arities,
      results,
      types,
      modes,
      projected
    );
    SourceProductArtifactPlan primitive = compileAggregatePrimitiveSource(
      request.targetKind,
      projected,
      0,
      projection.length,
      request.classNameStart - request.sourceStart,
      request.classNameLength,
      request.constantCount,
      constants,
      names,
      nameStarts,
      artifact,
      identity
    );
    drop(projected);

    long composed = composeAggregateBody(
      arena,
      artifact,
      primitive,
      counts.operations,
      operations,
      destinations,
      placements,
      code,
      bound.code.length,
      functions,
      instructions,
      selectors
    );
    return new Products(bound, primitive, projection.projectionCount, composed);
  }

  private void copyRows(
    long count,
    long columns,
    borrow mut words source,
    borrow mut words output
  ) {
    long stride = bufferLength(source) / columns;
    long column = 0;
    while (column < columns) limit 10 {
      long row = 0;
      while (row < count) limit 4096 {
        long cell = column * stride + row;
        set(output, cell, source[cell]);
        row += 1;
      }

      column += 1;
    }
  }

  private void copyBytes(long count, borrow byteview source, borrow mut bytes output) {
    long byte = 0;
    while (byte < count) limit SOURCE_BYTES {
      setByte(output, byte, source[byte]);
      byte += 1;
    }
  }

  // Allocate the last record before copying the first caller cell. Nothing
  // after that point allocates storage or performs a new semantic check.
  private AggregateCompiledCallableBody publish(
    AggregateDimensions counts,
    Products plan,
    borrow mut words stagedLocalProjections,
    borrow mut words stagedLocalCarriers,
    borrow mut words stagedStatements,
    borrow mut words stagedValues,
    borrow mut words stagedLocalCounts,
    borrow mut words stagedDestinations,
    borrow mut words stagedOwners,
    borrow mut words stagedArguments,
    borrow mut words stagedPlacements,
    borrow mut words stagedConstructorTargets,
    borrow mut words stagedProjectionTargets,
    borrow mut words stagedResolvedOperations,
    borrow mut words stagedComposedFunctions,
    borrow mut words stagedComposedInstructions,
    borrow mut words stagedArtifactSelectors,
    borrow mut words stagedProjections,
    borrow mut words stagedCarrierProjections,
    borrow mut bytes stagedSupplementalCode,
    borrow mut bytes stagedArtifact,
    borrow mut bytes stagedIdentity,
    borrow mut words projections,
    borrow mut words carriers,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words locals,
    borrow mut words destinations,
    borrow mut words owners,
    borrow mut words operands,
    borrow mut words placements,
    borrow mut words constructors,
    borrow mut words fields,
    borrow mut words resolved,
    borrow mut words functions,
    borrow mut words instructions,
    borrow mut words selectors,
    borrow mut words nominalRows,
    borrow mut words carrierRows,
    borrow mut bytes code,
    borrow mut bytes artifact,
    borrow mut bytes identity
  ) {
    AggregateCompiledCallableBody report = new AggregateCompiledCallableBody(
      plan.primitive.length,
      plan.primitive.functionCount,
      plan.primitive.maxLocalCount,
      plan.bound.code.instructionCount,
      plan.bound.code.length,
      plan.composedCount
    );

    copyRows(plan.bound.values.projectionCount, 8, stagedLocalProjections, projections);
    copyRows(counts.references, 4, stagedLocalCarriers, carriers);
    copyRows(plan.bound.values.statementCount, 6, stagedStatements, statements);
    copyRows(plan.bound.values.valueCount, 7, stagedValues, values);
    copyRows(counts.callables, 1, stagedLocalCounts, locals);
    copyRows(counts.operations, 1, stagedDestinations, destinations);
    copyRows(counts.operations, 1, stagedOwners, owners);
    copyRows(counts.arguments, 1, stagedArguments, operands);
    copyRows(counts.operations, 3, stagedPlacements, placements);
    copyRows(counts.operations, 3, stagedConstructorTargets, constructors);
    copyRows(counts.operations, 4, stagedProjectionTargets, fields);
    copyRows(counts.operations, 6, stagedResolvedOperations, resolved);
    copyRows(report.functionCount, 10, stagedComposedFunctions, functions);
    copyRows(report.composedInstructionCount, 6, stagedComposedInstructions, instructions);
    copyRows(report.composedInstructionCount, 1, stagedArtifactSelectors, selectors);
    copyRows(plan.nominalCount, 3, stagedProjections, nominalRows);
    copyRows(counts.imports, 4, stagedCarrierProjections, carrierRows);
    copyBytes(report.supplementalLength, stagedSupplementalCode, code);
    copyBytes(report.length, stagedArtifact, artifact);
    copyBytes(IDENTITY_BYTES, stagedIdentity, identity);
    return report;
  }
}
