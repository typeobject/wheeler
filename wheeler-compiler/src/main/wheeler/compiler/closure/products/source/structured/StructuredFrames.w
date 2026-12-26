//! Places arguments, declarations and loop frames before writing direct statements.

module wheeler.compiler.closure.structured_frames;

import wheeler.compiler.closure.direct_statement_products;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.physical_loop_body_products;
import wheeler.compiler.closure.resolved_loop_body_products;
import wheeler.compiler.closure.resolved_loop_products;
import wheeler.compiler.closure.source_call_argument_products;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.closure.source_callable_coordinate_products;
import wheeler.compiler.closure.source_loop_products;
import wheeler.compiler.closure.source_value_products;
import wheeler.compiler.closure.structured_bindings;
import wheeler.compiler.closure.structured_source_coordinates;

classical class StructuredFrames {
  private const long MAX_STATEMENTS = 4096;
  private const long MAX_CALLABLES = 64;
  private const long MAX_LOOPS = 256;

  /// The loop and direct writers use these exact table prefixes.
  public record StructuredFramePlan(long bodies, long guards, long products, long types) {}

  // Arguments need the declaration order. Seed each width from its logical
  // frame before the call and loop passes replace their own rows.
  private long bindArguments(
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
    borrow byteview strings,
    borrow mut words effects,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words localCounts,
    borrow mut words logical,
    borrow mut words widths,
    borrow mut words calls,
    borrow mut words callStatements,
    borrow mut words argumentStarts,
    borrow mut words argumentCounts,
    borrow mut words arguments,
    borrow mut words operands,
    borrow mut words resolvedCalls,
    borrow mut words callWidths,
    borrow mut words parameterStarts,
    borrow mut words arities,
    borrow mut words parameterTypes,
    borrow mut words results
  ) {
    SourceValueProductPlan valuePlan = materializeSourceValueProductsWithCalls(
      source,
      strings,
      unit.globalCount,
      unit.globalProductStart,
      globals,
      unit.archiveSourceStart,
      unit.firstCallable,
      unit.callableCount,
      effects,
      bodyStarts,
      bound.statements,
      statements,
      LOOP_STATEMENT_START_ROW,
      LOOP_STATEMENT_LENGTH_ROW,
      bound.calls,
      calls,
      callStatements,
      values,
      localCounts,
      logical
    );
    assert(valuePlan.valid);

    SourceCallArgumentPlan callArgumentPlan = materializeSourceCallArgumentProducts(
      source,
      /* callSourceBase= */ 0,
      bound.calls,
      calls,
      callStatements,
      bound.statements,
      statements,
      valuePlan.valueCount,
      values,
      constantNames,
      constants,
      symbolNames,
      unit.moduleOwner,
      unit.symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      strings,
      unit.globalCount,
      unit.globalProductStart,
      globals,
      argumentStarts,
      argumentCounts,
      arguments,
      operands
    );
    assert(callArgumentPlan.valid);

    long measuredStatement = 0;
    while (measuredStatement < bound.statements) limit MAX_STATEMENTS {
      set(widths, measuredStatement, logical[MAX_STATEMENTS + measuredStatement]);
      measuredStatement += 1;
    }

    SourceCallLayoutPlan callLayoutPlan = materializeSourceCallLayoutProducts(
      bound.calls,
      calls,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      unit.callableCount + bound.imports,
      parameterStarts,
      arities,
      parameterTypes,
      results,
      statements,
      widths,
      resolvedCalls,
      callWidths
    );
    assert(callLayoutPlan.valid);
    return valuePlan.valueCount;
  }

  // Place the header locals once. The same map moves guard operands,
  // body operands and call arguments to their final positions.
  private ResolvedLoopBodyPlan placeBodies(
    StructuredModule unit,
    BoundSource bound,
    long valueCount,
    borrow utf8 source,
    borrow mut words parameterCounts,
    borrow mut words statements,
    borrow mut words sourceLoops,
    borrow mut words values,
    borrow mut words logical,
    borrow mut words bodyRows,
    borrow mut words nestedRows,
    borrow mut words widths,
    borrow mut words physical,
    borrow mut words callStatements,
    borrow mut words positions
  ) {
    ResolvedLoopBodyPlan bodyPlan = materializeResolvedLoopBodyProducts(
      source,
      bound.statements,
      statements,
      valueCount,
      values,
      bound.calls,
      callStatements,
      bodyRows,
      nestedRows,
      widths
    );
    assert(bodyPlan.failureStatement == -1);
    assert(bodyPlan.valid);

    boolean frameWidthsValid = materializeLoopFrameWidths(
      bound.loops,
      sourceLoops,
      bound.statements,
      statements,
      widths
    );
    assert(frameWidthsValid);

    SourceCallableCoordinatePlan coordinatePlan = materializeSourceCallableCoordinateProducts(
      unit.callableCount,
      parameterCounts,
      bound.statements,
      statements,
      logical,
      widths,
      physical
    );
    assert(coordinatePlan.valid);

    mapSourceValues(
      bound.statements,
      statements,
      physical,
      widths,
      valueCount,
      values,
      positions
    );

    PhysicalLoopBodyPlan physicalBodyPlan = materializePhysicalLoopBodyProducts(
      bound.statements,
      statements,
      valueCount,
      values,
      positions,
      physical,
      bodyPlan.bodyCount,
      bodyRows,
      bodyPlan.nestedCount,
      nestedRows
    );
    assert(physicalBodyPlan.failureBody == -1);
    assert(physicalBodyPlan.failureNested == -1);
    assert(physicalBodyPlan.failureCode == 0);
    assert(physicalBodyPlan.valid);
    return bodyPlan;
  }

  private void placeHeaders(
    StructuredModule unit,
    BoundSource bound,
    long valueCount,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words statements,
    borrow mut words sourceConditions,
    borrow mut words sourceLoops,
    borrow mut words values,
    borrow mut words physical,
    borrow mut words resolvedConditions,
    borrow mut words resolvedLoops,
    borrow mut words loopBases,
    borrow mut words positions
  ) {
    ResolvedLoopProductPlan resolvedPlan = materializeResolvedLoopProducts(
      source,
      symbolNames,
      unit.moduleOwner,
      bound.loops,
      sourceConditions,
      sourceLoops,
      valueCount,
      values,
      unit.symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      resolvedConditions,
      resolvedLoops
    );
    assert(resolvedPlan.failureLoop == -1);
    assert(resolvedPlan.valid);

    assert(resolvedPlan.loopCount == bound.loops);

    mapLoopConditions(
      bound.loops,
      resolvedLoops,
      resolvedConditions,
      valueCount,
      values,
      positions
    );

    long loop = 0;
    while (loop < bound.loops) limit MAX_LOOPS {
      long owner = resolvedLoops[loop];
      long ordinal = resolvedLoops[512 + loop];
      long loopDepth = resolvedLoops[2048 + loop];
      assert(0 < loopDepth);
      assert(loopDepth < 5);
      long loopStatement = statementAtLoop(owner, ordinal, bound.statements, statements);
      assert(-1 < loopStatement);
      set(loopBases, loop, physical[loopStatement]);
      loop += 1;
    }
  }

  private StructuredFramePlan finishFrames(
    StructuredModule unit,
    BoundSource bound,
    ResolvedLoopBodyPlan bodyPlan,
    long valueCount,
    borrow mut words globals,
    borrow utf8 source,
    borrow byteview symbolNames,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words effects,
    borrow mut words statements,
    borrow mut words values,
    borrow mut words logical,
    borrow mut words widths,
    borrow mut words physical,
    borrow mut words directRows,
    borrow mut words directTypes,
    borrow mut bytes directCode,
    borrow mut words callStatements,
    borrow mut words argumentCounts,
    borrow mut words resolvedCalls,
    borrow mut words callWidths,
    borrow mut words destinations
  ) {
    region arena = new region(/* bytes= */ 512, /* allocations= */ 1);
    words functionResultTypes = allocate(arena, 64);

    // The direct writer may infer an empty result slot. Work on a copy
    // so a mismatch cannot change the declared signature.
    long row = 0;
    while (row < unit.callableCount) limit MAX_CALLABLES {
      set(functionResultTypes, row, declaredResults[row]);
      row += 1;
    }

    DirectStatementPlan directPlan = materializeDirectStatementProducts(
      source,
      constantNames,
      constants,
      symbolNames,
      strings,
      unit.globalCount,
      unit.globalProductStart,
      globals,
      unit.moduleOwner,
      effects,
      unit.callableCount,
      unit.symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      bound.statements,
      statements,
      bound.calls,
      resolvedCalls,
      callStatements,
      argumentCounts,
      callWidths,
      destinations,
      valueCount,
      values,
      logical,
      physical,
      widths,
      directRows,
      functionResultTypes,
      directTypes,
      directCode
    );
    assert(directPlan.failureCode == 0);
    assert(directPlan.failureStatement == -1);
    assert(directPlan.valid);

    long resultCallable = 0;
    while (resultCallable < unit.callableCount) limit MAX_CALLABLES {
      assert(functionResultTypes[resultCallable] == declaredResults[resultCallable]);
      resultCallable += 1;
    }

    drop(functionResultTypes);
    drop(arena);
    return new StructuredFramePlan(
      bodyPlan.bodyCount,
      bodyPlan.nestedCount,
      directPlan.productCount,
      directPlan.typeCount
    );
  }

  /// Bind all operands before releasing the source value rows. The emitted
  /// code uses physical slots and no longer needs declaration spellings.
  public StructuredFramePlan planStructuredFrames(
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
    borrow mut words parameterCounts,
    borrow mut words declaredResults,
    borrow byteview strings,
    borrow mut words effects,
    borrow mut words statements,
    borrow mut words sourceConditions,
    borrow mut words sourceLoops,
    borrow mut words localCounts,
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
    borrow mut words calls,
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
    borrow mut words results
  ) {
    region arena = new region(/* bytes= */ 122880, /* allocations= */ 2);
    words values = allocate(arena, 7168);
    words logical = allocate(arena, 8192);

    long valueCount = bindArguments(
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
      strings,
      effects,
      statements,
      values,
      localCounts,
      logical,
      widths,
      calls,
      callStatements,
      argumentStarts,
      argumentCounts,
      arguments,
      operands,
      resolvedCalls,
      callWidths,
      parameterStarts,
      arities,
      parameterTypes,
      results
    );

    ResolvedLoopBodyPlan bodyPlan = placeBodies(
      unit,
      bound,
      valueCount,
      source,
      parameterCounts,
      statements,
      sourceLoops,
      values,
      logical,
      bodyRows,
      nestedRows,
      widths,
      physical,
      callStatements,
      positions
    );

    placeHeaders(
      unit,
      bound,
      valueCount,
      source,
      symbolNames,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      statements,
      sourceConditions,
      sourceLoops,
      values,
      physical,
      resolvedConditions,
      resolvedLoops,
      loopBases,
      positions
    );

    StructuredFramePlan plan = finishFrames(
      unit,
      bound,
      bodyPlan,
      valueCount,
      globals,
      source,
      symbolNames,
      constantNames,
      constants,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      declaredResults,
      strings,
      effects,
      statements,
      values,
      logical,
      widths,
      physical,
      directRows,
      directTypes,
      directCode,
      callStatements,
      argumentCounts,
      resolvedCalls,
      callWidths,
      destinations
    );

    drop(logical);
    drop(values);
    drop(arena);
    return plan;
  }
}
