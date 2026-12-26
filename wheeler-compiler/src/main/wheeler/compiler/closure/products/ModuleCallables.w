//! Publishes counted callable signatures and body ranges from staged closure sources.

module wheeler.compiler.closure.module_callables;

import wheeler.compiler.closure.active_source_slots;
import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.declaration_inputs;
import wheeler.compiler.closure.plan;
import wheeler.compiler.closure.source_callable_front_products;
import wheeler.compiler.compiler_token_limits;

classical class CountedModuleCallables {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_CALLABLE_NAME_BYTES = 1048576;
  private const long MAX_CALLABLE_NAME_LENGTH = 256;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long WORD_BYTES = 8;
  private const long TOKEN_COLUMNS = 3;
  private const long MODULE_PRODUCT_COLUMNS = 4;
  private const long CALLABLE_PRODUCT_COLUMNS = 14;
  private const long PARAMETER_PRODUCT_COLUMNS = 3;
  private const long MODULE_RANGE_WORDS = 2;
  private const long PARAMETER_TOTAL_WORDS = 1;
  private const long INDEX_BYTES = WORD_BYTES * (
    MAX_LOCAL_MODULES * MODULE_PRODUCT_COLUMNS + MAX_IMPORTS + MAX_CLOSURE_PARAMETERS
      * PARAMETER_PRODUCT_COLUMNS
  );
  private const long DECLARATION_BYTES = WORD_BYTES * MAX_CALLABLES * CALLABLE_PRODUCT_COLUMNS;
  private const long TOKEN_ARENA_BYTES = MAX_COMPILER_TOKENS * TOKEN_COLUMNS * WORD_BYTES;
  private const long WORK_BYTES = WORD_BYTES * (
    PARAMETER_TOTAL_WORDS + MAX_LOCAL_MODULES + MODULE_RANGE_WORDS
  );

  /// Describes one completely published closure-wide callable table.
  public record CountedModuleCallablePlan(
    long moduleCount,
    long callableCount,
    long parameterCount,
    long peakActiveSources,
    long finalGeneration,
    boolean executable
  ) {}

  private boolean executableMemberSet(SourceCallableStage local, long module, long root) {
    assert(-1 < local.count);
    if (local.rootOnly) {
      if (module != root) {
        return false;
      }
    }

    return local.executable;
  }

  private CountedModuleCallablePlan stageCallables(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words scratchFirstCallables,
    borrow mut words scratchCallableCounts,
    borrow mut words scratchImportedCounts,
    borrow mut words scratchEdgeCounts,
    borrow mut words scratchNominals,
    borrow mut words scratchOwners,
    borrow mut words scratchVisibilities,
    borrow mut words scratchNameStarts,
    borrow mut words scratchNameLengths,
    borrow mut words scratchSignatureStarts,
    borrow mut words scratchSignatureLengths,
    borrow mut words scratchBodyStarts,
    borrow mut words scratchBodyLengths,
    borrow mut words scratchParameterCounts,
    borrow mut words scratchFirstParameters,
    borrow mut words scratchResultTypeStarts,
    borrow mut words scratchResultTypeLengths,
    borrow mut words scratchEffects,
    borrow mut words scratchResultSlotWidths,
    borrow mut words scratchParameterTypeStarts,
    borrow mut words scratchParameterTypeLengths,
    borrow mut words scratchParameterModes
  ) {
    region slotArena = new region(
      /* bytes= */ ACTIVE_SOURCE_SLOT_ARENA_BYTES,
      /* allocations= */ ACTIVE_SOURCE_SLOT_BUFFERS
    );
    bytes storage = allocateBytes(slotArena, ACTIVE_SOURCE_SLOT_BYTES);
    words owners = allocate(slotArena, ACTIVE_SOURCE_SLOT_COUNT);
    words generations = allocate(slotArena, ACTIVE_SOURCE_SLOT_COUNT);
    words activeLengths = allocate(slotArena, ACTIVE_SOURCE_SLOT_COUNT);
    words live = allocate(slotArena, ACTIVE_SOURCE_SLOT_COUNT);
    assert(initializeActiveSourceSlots(storage, owners, generations, activeLengths, live));

    region work = new region(/* bytes= */ WORK_BYTES, /* allocations= */ 3);
    words parameterTotal = allocate(work, PARAMETER_TOTAL_WORDS);
    words processed = allocate(work, MAX_LOCAL_MODULES);
    words moduleRangeScratch = allocate(work, MODULE_RANGE_WORDS);

    // Each scan overwrites its active token prefix. Keep those columns for
    // the whole pass so a long chain needs only one set of buffer IDs.
    region tokenArena = new region(
      /* bytes= */ TOKEN_ARENA_BYTES,
      /* allocations= */ TOKEN_COLUMNS
    );
    words tokenKinds = allocate(tokenArena, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(tokenArena, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(tokenArena, MAX_COMPILER_TOKENS);

    boolean executable = true;
    long callableCount = 0;
    long finalGeneration = 0;
    long position = 0;
    while (position < plan.moduleCount) limit MAX_LOCAL_MODULES {
      long module = leafFirstOrder[position];
      long importedCount = countVisibleDeclarations(
        plan,
        module,
        processed,
        firstImports,
        directImportCounts,
        edgeTargets,
        scratchFirstCallables,
        scratchCallableCounts,
        scratchVisibilities,
        scratchEdgeCounts
      );

      long sourceStart = sourceStarts[module];
      long sourceLength = sourceLengths[module];
      region sourceArena = new region(/* bytes= */ MAX_SOURCE_BYTES, /* allocations= */ 1);
      bytes activeBytes = allocateBytes(sourceArena, sourceLength);
      ActiveSourceHandle selected = stageDeclarationSource(
        archive,
        module,
        sourceStart,
        storage,
        owners,
        generations,
        activeLengths,
        live,
        activeBytes
      );
      utf8 activeSource = freezeUtf8(activeBytes);

      set(scratchFirstCallables, module, callableCount);
      SourceCallableStage local = stageSourceCallableProducts(
        activeSource,
        sourceStart,
        module,
        callableCount,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        moduleRangeScratch,
        scratchOwners,
        scratchVisibilities,
        scratchNameStarts,
        scratchNameLengths,
        scratchSignatureStarts,
        scratchSignatureLengths,
        scratchBodyStarts,
        scratchBodyLengths,
        scratchParameterCounts,
        scratchFirstParameters,
        scratchResultTypeStarts,
        scratchResultTypeLengths,
        scratchEffects,
        scratchResultSlotWidths,
        scratchParameterTypeStarts,
        scratchParameterTypeLengths,
        scratchParameterModes,
        parameterTotal
      );
      if (executableMemberSet(local, module, plan.rootModule) == false) {
        executable = false;
      }

      // stageCallable checks the full destination row before each append.
      callableCount += local.count;
      set(scratchNominals, module, local.nominals);
      set(scratchCallableCounts, module, local.count);
      set(scratchImportedCounts, module, importedCount);
      set(processed, module, 1);

      finalGeneration = selected.generation;
      assert(
        releaseActiveSource(selected, storage, owners, generations, activeLengths, live)
      );
      drop(activeSource);
      drop(sourceArena);
      position += 1;
    }

    CountedModuleCallablePlan result = new CountedModuleCallablePlan(
      plan.moduleCount,
      callableCount,
      parameterTotal[0],
      /* peakActiveSources= */ 1,
      finalGeneration,
      executable
    );

    drop(tokenLengths);
    drop(tokenStarts);
    drop(tokenKinds);
    drop(tokenArena);

    drop(moduleRangeScratch);
    drop(processed);
    drop(parameterTotal);
    drop(work);

    drop(live);
    drop(activeLengths);
    drop(generations);
    drop(owners);
    drop(storage);
    drop(slotArena);
    return result;
  }

  // Keep the declaration columns private until every dependency and source
  // passes. The caller then publishes the module and import windows.
  private CountedModuleCallablePlan indexCallableRows(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words scratchFirstCallables,
    borrow mut words scratchCallableCounts,
    borrow mut words scratchImportedCounts,
    borrow mut words scratchEdgeCounts,
    borrow mut words scratchNominals,
    borrow mut words callableOwners,
    borrow mut words callableVisibilities,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableSignatureStarts,
    borrow mut words callableSignatureLengths,
    borrow mut words callableBodyStarts,
    borrow mut words callableBodyLengths,
    borrow mut words callableParameterCounts,
    borrow mut words callableFirstParameters,
    borrow mut words callableResultTypeStarts,
    borrow mut words callableResultTypeLengths,
    borrow mut words callableEffects,
    borrow mut words callableResultSlotWidths,
    borrow mut words scratchParameterTypeStarts,
    borrow mut words scratchParameterTypeLengths,
    borrow mut words scratchParameterModes
  ) {
    assert(bufferLength(callableOwners) == MAX_CALLABLES);
    assert(bufferLength(callableVisibilities) == MAX_CALLABLES);
    assert(bufferLength(callableNameStarts) == MAX_CALLABLES);
    assert(bufferLength(callableNameLengths) == MAX_CALLABLES);
    assert(bufferLength(callableSignatureStarts) == MAX_CALLABLES);
    assert(bufferLength(callableSignatureLengths) == MAX_CALLABLES);
    assert(bufferLength(callableBodyStarts) == MAX_CALLABLES);
    assert(bufferLength(callableBodyLengths) == MAX_CALLABLES);
    assert(bufferLength(callableResultTypeStarts) == MAX_CALLABLES);
    assert(bufferLength(callableResultTypeLengths) == MAX_CALLABLES);
    assert(bufferLength(callableEffects) == MAX_CALLABLES);
    assert(bufferLength(callableResultSlotWidths) == MAX_CALLABLES);

    region arena = new region(/* bytes= */ DECLARATION_BYTES, /* allocations= */ 14);
    words scratchOwners = allocate(arena, MAX_CALLABLES);
    words scratchVisibilities = allocate(arena, MAX_CALLABLES);
    words scratchNameStarts = allocate(arena, MAX_CALLABLES);
    words scratchNameLengths = allocate(arena, MAX_CALLABLES);
    words scratchSignatureStarts = allocate(arena, MAX_CALLABLES);
    words scratchSignatureLengths = allocate(arena, MAX_CALLABLES);
    words scratchBodyStarts = allocate(arena, MAX_CALLABLES);
    words scratchBodyLengths = allocate(arena, MAX_CALLABLES);
    words scratchParameterCounts = allocate(arena, MAX_CALLABLES);
    words scratchFirstParameters = allocate(arena, MAX_CALLABLES);
    words scratchResultTypeStarts = allocate(arena, MAX_CALLABLES);
    words scratchResultTypeLengths = allocate(arena, MAX_CALLABLES);
    words scratchEffects = allocate(arena, MAX_CALLABLES);
    words scratchResultSlotWidths = allocate(arena, MAX_CALLABLES);

    CountedModuleCallablePlan result = stageCallables(
      archive,
      plan,
      edgeTargets,
      firstImports,
      directImportCounts,
      leafFirstOrder,
      sourceStarts,
      sourceLengths,
      scratchFirstCallables,
      scratchCallableCounts,
      scratchImportedCounts,
      scratchEdgeCounts,
      scratchNominals,
      scratchOwners,
      scratchVisibilities,
      scratchNameStarts,
      scratchNameLengths,
      scratchSignatureStarts,
      scratchSignatureLengths,
      scratchBodyStarts,
      scratchBodyLengths,
      scratchParameterCounts,
      scratchFirstParameters,
      scratchResultTypeStarts,
      scratchResultTypeLengths,
      scratchEffects,
      scratchResultSlotWidths,
      scratchParameterTypeStarts,
      scratchParameterTypeLengths,
      scratchParameterModes
    );

    publishDeclarationColumn(scratchOwners, callableOwners, result.callableCount);
    publishDeclarationColumn(scratchVisibilities, callableVisibilities, result.callableCount);
    publishDeclarationColumn(scratchNameStarts, callableNameStarts, result.callableCount);
    publishDeclarationColumn(scratchNameLengths, callableNameLengths, result.callableCount);
    publishDeclarationColumn(
      scratchSignatureStarts,
      callableSignatureStarts,
      result.callableCount
    );
    publishDeclarationColumn(
      scratchSignatureLengths,
      callableSignatureLengths,
      result.callableCount
    );
    publishDeclarationColumn(scratchBodyStarts, callableBodyStarts, result.callableCount);
    publishDeclarationColumn(scratchBodyLengths, callableBodyLengths, result.callableCount);
    publishDeclarationColumn(
      scratchParameterCounts,
      callableParameterCounts,
      result.callableCount
    );
    publishDeclarationColumn(
      scratchFirstParameters,
      callableFirstParameters,
      result.callableCount
    );
    publishDeclarationColumn(
      scratchResultTypeStarts,
      callableResultTypeStarts,
      result.callableCount
    );
    publishDeclarationColumn(
      scratchResultTypeLengths,
      callableResultTypeLengths,
      result.callableCount
    );
    publishDeclarationColumn(scratchEffects, callableEffects, result.callableCount);
    publishDeclarationColumn(
      scratchResultSlotWidths,
      callableResultSlotWidths,
      result.callableCount
    );

    drop(arena);
    return result;
  }

  /// Stages each source once and publishes callable products after the complete pass.
  public CountedModuleCallablePlan indexCountedModuleCallables(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleFirstCallables,
    borrow mut words moduleCallableCounts,
    borrow mut words moduleImportedCallableCounts,
    borrow mut words edgeCallableCounts,
    borrow mut words moduleNominalCounts,
    borrow mut words callableOwners,
    borrow mut words callableVisibilities,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableSignatureStarts,
    borrow mut words callableSignatureLengths,
    borrow mut words callableBodyStarts,
    borrow mut words callableBodyLengths,
    borrow mut words callableParameterCounts,
    borrow mut words callableFirstParameters,
    borrow mut words callableResultTypeStarts,
    borrow mut words callableResultTypeLengths,
    borrow mut words callableEffects,
    borrow mut words callableResultSlotWidths,
    borrow mut words parameterTypeStarts,
    borrow mut words parameterTypeLengths,
    borrow mut words parameterModes
  ) {
    assert(0 < plan.moduleCount);
    assert(plan.moduleCount < MAX_LOCAL_MODULES + 1);
    assert(-1 < plan.importCount);
    assert(plan.importCount < MAX_IMPORTS + 1);

    assert(bufferLength(moduleFirstCallables) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleCallableCounts) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleImportedCallableCounts) == MAX_LOCAL_MODULES);
    assert(bufferLength(edgeCallableCounts) == MAX_IMPORTS);
    assert(bufferLength(moduleNominalCounts) == MAX_LOCAL_MODULES);

    // Each callable points to one ordered parameter window.
    assert(bufferLength(callableParameterCounts) == MAX_CALLABLES);
    assert(bufferLength(callableFirstParameters) == MAX_CALLABLES);
    assert(bufferLength(parameterTypeStarts) == MAX_CLOSURE_PARAMETERS);
    assert(bufferLength(parameterTypeLengths) == MAX_CLOSURE_PARAMETERS);
    assert(bufferLength(parameterModes) == MAX_CLOSURE_PARAMETERS);

    region arena = new region(/* bytes= */ INDEX_BYTES, /* allocations= */ 8);
    words scratchFirstCallables = allocate(arena, MAX_LOCAL_MODULES);
    words scratchCallableCounts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchImportedCounts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchEdgeCounts = allocate(arena, MAX_IMPORTS);
    words scratchNominals = allocate(arena, MAX_LOCAL_MODULES);
    words scratchParameterTypeStarts = allocate(arena, MAX_CLOSURE_PARAMETERS);
    words scratchParameterTypeLengths = allocate(arena, MAX_CLOSURE_PARAMETERS);
    words scratchParameterModes = allocate(arena, MAX_CLOSURE_PARAMETERS);

    CountedModuleCallablePlan result = indexCallableRows(
      archive,
      plan,
      edgeTargets,
      firstImports,
      directImportCounts,
      leafFirstOrder,
      sourceStarts,
      sourceLengths,
      scratchFirstCallables,
      scratchCallableCounts,
      scratchImportedCounts,
      scratchEdgeCounts,
      scratchNominals,
      callableOwners,
      callableVisibilities,
      callableNameStarts,
      callableNameLengths,
      callableSignatureStarts,
      callableSignatureLengths,
      callableBodyStarts,
      callableBodyLengths,
      callableParameterCounts,
      callableFirstParameters,
      callableResultTypeStarts,
      callableResultTypeLengths,
      callableEffects,
      callableResultSlotWidths,
      scratchParameterTypeStarts,
      scratchParameterTypeLengths,
      scratchParameterModes
    );

    publishDeclarationColumn(scratchFirstCallables, moduleFirstCallables, plan.moduleCount);
    publishDeclarationColumn(scratchCallableCounts, moduleCallableCounts, plan.moduleCount);
    publishDeclarationColumn(
      scratchImportedCounts,
      moduleImportedCallableCounts,
      plan.moduleCount
    );

    publishDeclarationColumn(scratchEdgeCounts, edgeCallableCounts, plan.importCount);
    publishDeclarationColumn(scratchNominals, moduleNominalCounts, plan.moduleCount);

    publishDeclarationColumn(
      scratchParameterTypeStarts,
      parameterTypeStarts,
      result.parameterCount
    );
    publishDeclarationColumn(
      scratchParameterTypeLengths,
      parameterTypeLengths,
      result.parameterCount
    );
    publishDeclarationColumn(scratchParameterModes, parameterModes, result.parameterCount);

    drop(arena);
    return result;
  }

  /// Copies validated callable names into a source-independent counted product.
  public long copyCallableNameProducts(
    borrow byteview archive,
    long callableCount,
    borrow mut words sourceNameStarts,
    borrow mut words nameLengths,
    borrow mut words productNameStarts,
    borrow mut bytes productNames
  ) {
    assert(-1 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(sourceNameStarts) == MAX_CALLABLES);
    assert(bufferLength(nameLengths) == MAX_CALLABLES);
    assert(bufferLength(productNameStarts) == MAX_CALLABLES);
    assert(bufferLength(productNames) == MAX_CALLABLE_NAME_BYTES);
    long total = 0;
    long callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      long sourceStart = sourceNameStarts[callable];
      long length = nameLengths[callable];
      assert(-1 < sourceStart);
      assert(0 < length);
      assert(length < MAX_CALLABLE_NAME_LENGTH + 1);
      assert(length < bufferLength(archive) - sourceStart + 1);
      assert(length < MAX_CALLABLE_NAME_BYTES - total + 1);
      total += length;
      callable += 1;
    }

    long written = 0;
    callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      set(productNameStarts, callable, written);
      long copiedSourceStart = sourceNameStarts[callable];
      long copiedLength = nameLengths[callable];
      long offset = 0;
      while (offset < copiedLength) limit MAX_CALLABLE_NAME_LENGTH {
        setByte(productNames, written + offset, archive[copiedSourceStart + offset]);
        offset += 1;
      }

      written += copiedLength;
      callable += 1;
    }

    assert(written == total);
    return total;
  }
}
