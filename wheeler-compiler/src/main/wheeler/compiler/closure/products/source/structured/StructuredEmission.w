//! Composes direct code, loop windows and calls in callable order.

module wheeler.compiler.closure.structured_emission;

import wheeler.compiler.closure.callable_instruction_prefixes;
import wheeler.compiler.closure.callable_return_products;
import wheeler.compiler.closure.callable_source_composition;
import wheeler.compiler.closure.loop_call_products;
import wheeler.compiler.closure.loop_instruction_products;
import wheeler.compiler.closure.loop_local_type_products;
import wheeler.compiler.closure.source_call_instruction_products;
import wheeler.compiler.closure.structured_bindings;
import wheeler.compiler.closure.structured_frames;

classical class StructuredEmission {

  // The first pass builds transfers for loop emission. No loop windows
  // exist yet. Include them only when computing the final relocations.
  private long writeCalls(
    long loopCount,
    StructuredModule unit,
    BoundSource bound,
    StructuredFramePlan frames,
    borrow mut words statements,
    borrow mut words widths,
    borrow mut words physical,
    borrow mut words resolvedLoops,
    borrow mut words loopWindowRows,
    borrow mut words directRows,
    borrow mut words callStatements,
    borrow mut words argumentStarts,
    borrow mut words argumentCounts,
    borrow mut words arguments,
    borrow mut words operands,
    borrow mut words resolvedCalls,
    borrow mut words callWidths,
    borrow mut words destinations,
    borrow mut words callInstructions,
    borrow mut words callWindowRows,
    borrow mut words positions,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut bytes identities,
    borrow mut words relocations,
    borrow mut bytes relocationKeys,
    borrow mut words callTypes,
    borrow mut bytes callCode
  ) {
    SourceCallInstructionPlan callInstructionPlan = materializeSourceCallInstructionProducts(
      bound.calls,
      resolvedCalls,
      callStatements,
      argumentCounts,
      bound.statements,
      statements,
      frames.products,
      directRows,
      loopCount,
      resolvedLoops,
      loopWindowRows,
      callInstructions,
      callWindowRows
    );
    assert(callInstructionPlan.valid);

    LoopCallPlan emittedCallPlan = writeLoopCallProducts(
      bound.calls,
      resolvedCalls,
      argumentStarts,
      argumentCounts,
      callStatements,
      callInstructions,
      arguments,
      operands,
      positions,
      unit.callableCount + bound.imports,
      identities,
      parameterStarts,
      arities,
      parameterTypes,
      relocations,
      relocationKeys,
      callTypes,
      callWidths,
      destinations,
      physical,
      widths,
      callCode
    );
    assert(emittedCallPlan.valid);
    return emittedCallPlan.localTypeCount;
  }

  private long writeLoops(
    BoundSource bound,
    StructuredFramePlan frames,
    borrow mut words blocks,
    borrow mut words statements,
    borrow mut words bodyRows,
    borrow mut words nestedRows,
    borrow mut words physical,
    borrow mut words resolvedConditions,
    borrow mut words resolvedLoops,
    borrow mut words loopBases,
    borrow mut words loopWindowRows,
    borrow mut bytes loopCode,
    borrow mut words loopTypes,
    borrow mut words directRows,
    borrow mut words callStatements,
    borrow mut words argumentCounts,
    borrow mut words resolvedCalls,
    borrow mut words callInstructions,
    borrow mut words callWindowRows,
    borrow mut bytes callCode
  ) {
    region arena = new region(/* bytes= */ 2048, /* allocations= */ 1);
    words loopInstructions = allocate(arena, 256);

    CallableInstructionPrefixPlan instructionPrefixPlan = materializeCallableInstructionPrefixes(
      bound.loops,
      resolvedLoops,
      bound.statements,
      statements,
      frames.products,
      directRows,
      bound.calls,
      resolvedCalls,
      callStatements,
      argumentCounts,
      loopInstructions
    );
    assert(instructionPrefixPlan.valid);

    LoopInstructionProductPlan codePlan = writeLoopInstructionProducts(
      true,
      bound.loops,
      resolvedConditions,
      resolvedLoops,
      bound.statements,
      statements,
      bound.blocks,
      blocks,
      frames.bodies,
      bodyRows,
      bound.calls,
      callStatements,
      callWindowRows,
      callInstructions,
      callCode,
      frames.guards,
      nestedRows,
      loopBases,
      loopInstructions,
      loopWindowRows,
      loopCode
    );
    assert(codePlan.valid);

    LoopLocalTypePlan typePlan = materializeLoopLocalTypeProducts(
      bound.loops,
      resolvedLoops,
      bound.statements,
      statements,
      frames.bodies,
      bodyRows,
      bound.calls,
      callStatements,
      frames.guards,
      nestedRows,
      loopBases,
      physical,
      loopTypes
    );
    assert(typePlan.valid);

    drop(loopInstructions);
    drop(arena);
    return typePlan.typeCount;
  }

  private CallableSourceCompositionPlan finish(
    StructuredModule unit,
    BoundSource bound,
    StructuredFramePlan frames,
    borrow mut words signatureTypes,
    borrow mut words declaredResults,
    borrow mut words statements,
    borrow mut words resolvedLoops,
    borrow mut words loopWindowRows,
    borrow mut bytes loopCode,
    borrow mut words loopTypes,
    borrow mut words directRows,
    borrow mut words directTypes,
    borrow mut bytes directCode,
    borrow mut words composedCallables,
    borrow mut words composedTypes,
    borrow mut bytes composedCode,
    borrow mut words callStatements,
    borrow mut words argumentCounts,
    borrow mut words resolvedCalls,
    borrow mut words callWindowRows,
    borrow mut words callTypes,
    borrow mut bytes callCode,
    long callTypesUsed,
    long loopTypesUsed
  ) {
    region arena = new region(/* bytes= */ 1536, /* allocations= */ 1);
    words returnRows = allocate(arena, 192);

    CallableReturnPlan returnPlan = materializeCallableReturnProducts(
      unit.callableCount,
      declaredResults,
      bound.statements,
      statements,
      frames.products,
      directRows,
      bound.calls,
      resolvedCalls,
      callStatements,
      argumentCounts,
      bound.loops,
      resolvedLoops,
      loopWindowRows,
      returnRows
    );
    assert(returnPlan.valid);

    CallableSourceCompositionPlan composition = composeCallableSourceProducts(
      unit.entryCallable,
      unit.callableCount,
      bound.statements,
      statements,
      frames.products,
      directRows,
      directCode,
      bound.calls,
      callStatements,
      callWindowRows,
      callCode,
      bound.loops,
      resolvedLoops,
      loopWindowRows,
      loopCode,
      unit.signatureTypeCount,
      signatureTypes,
      frames.types,
      directTypes,
      callTypesUsed,
      callTypes,
      loopTypesUsed,
      loopTypes,
      declaredResults,
      returnRows,
      composedCallables,
      composedTypes,
      composedCode
    );
    assert(composition.valid);

    drop(returnRows);
    drop(arena);
    return composition;
  }

  /// A call inside a loop contributes to the loop width. A later call uses
  /// that width for its instruction offset. Only the second set of offsets
  /// can reach the caller.
  public CallableSourceCompositionPlan emitStructuredBodies(
    StructuredModule unit,
    BoundSource bound,
    StructuredFramePlan frames,
    borrow mut words signatureTypes,
    borrow mut words declaredResults,
    borrow mut words blocks,
    borrow mut words statements,
    borrow mut words bodyRows,
    borrow mut words nestedRows,
    borrow mut words widths,
    borrow mut words physical,
    borrow mut words resolvedConditions,
    borrow mut words resolvedLoops,
    borrow mut words loopBases,
    borrow mut words directRows,
    borrow mut words directTypes,
    borrow mut bytes directCode,
    borrow mut words composedCallables,
    borrow mut words composedTypes,
    borrow mut bytes composedCode,
    borrow mut words callStatements,
    borrow mut words argumentStarts,
    borrow mut words argumentCounts,
    borrow mut words arguments,
    borrow mut words operands,
    borrow mut words resolvedCalls,
    borrow mut words callWidths,
    borrow mut words destinations,
    borrow mut words positions,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut bytes identities,
    borrow mut words relocations,
    borrow mut bytes relocationKeys
  ) {
    region arena = new region(/* bytes= */ 735232, /* allocations= */ 7);
    words loopWindowRows = allocate(arena, 768);
    bytes loopCode = allocateBytes(arena, 262144);
    words loopTypes = allocate(arena, 12288);
    words callInstructions = allocate(arena, 256);
    words callWindowRows = allocate(arena, 768);
    words callTypes = allocate(arena, 12288);
    bytes callCode = allocateBytes(arena, 262144);

    long preliminaryTypes = writeCalls(
      /* loopCount= */ 0,
      unit,
      bound,
      frames,
      statements,
      widths,
      physical,
      resolvedLoops,
      loopWindowRows,
      directRows,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      operands,
      resolvedCalls,
      callWidths,
      destinations,
      callInstructions,
      callWindowRows,
      positions,
      parameterStarts,
      arities,
      parameterTypes,
      identities,
      relocations,
      relocationKeys,
      callTypes,
      callCode
    );

    long loopTypesUsed = writeLoops(
      bound,
      frames,
      blocks,
      statements,
      bodyRows,
      nestedRows,
      physical,
      resolvedConditions,
      resolvedLoops,
      loopBases,
      loopWindowRows,
      loopCode,
      loopTypes,
      directRows,
      callStatements,
      argumentCounts,
      resolvedCalls,
      callInstructions,
      callWindowRows,
      callCode
    );

    long callTypesUsed = writeCalls(
      bound.loops,
      unit,
      bound,
      frames,
      statements,
      widths,
      physical,
      resolvedLoops,
      loopWindowRows,
      directRows,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      operands,
      resolvedCalls,
      callWidths,
      destinations,
      callInstructions,
      callWindowRows,
      positions,
      parameterStarts,
      arities,
      parameterTypes,
      identities,
      relocations,
      relocationKeys,
      callTypes,
      callCode
    );

    assert(preliminaryTypes == callTypesUsed);

    CallableSourceCompositionPlan composition = finish(
      unit,
      bound,
      frames,
      signatureTypes,
      declaredResults,
      statements,
      resolvedLoops,
      loopWindowRows,
      loopCode,
      loopTypes,
      directRows,
      directTypes,
      directCode,
      composedCallables,
      composedTypes,
      composedCode,
      callStatements,
      argumentCounts,
      resolvedCalls,
      callWindowRows,
      callTypes,
      callCode,
      callTypesUsed,
      loopTypesUsed
    );

    drop(callCode);
    drop(callTypes);
    drop(callWindowRows);
    drop(callInstructions);
    drop(loopTypes);
    drop(loopCode);
    drop(loopWindowRows);
    drop(arena);
    return composition;
  }
}
