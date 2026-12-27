//! Materializes counted scalar-symbol products from staged closure sources.

module wheeler.compiler.closure.module_symbols;

import wheeler.compiler.closure.active_source_slots;
import wheeler.compiler.closure.declaration_inputs;
import wheeler.compiler.closure.imported_constant_values;
import wheeler.compiler.closure.plan;
import wheeler.compiler.closure.symbol_identities;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_declarations;
import wheeler.compiler.constant_expressions;
import wheeler.compiler.constant_product_schema;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class CountedModuleSymbols {
  private const long MAX_CLOSURE_SYMBOLS = 16384;
  private const long MAX_IMPORTS = 3072;
  private const long MAX_LOCAL_MODULES = 512;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long INDEX_BYTES = 8 * (7 * MAX_LOCAL_MODULES + MAX_IMPORTS);
  private const long DECLARATION_BYTES = 8 * 8 * MAX_CLOSURE_SYMBOLS;
  private const long TOKEN_ARENA_BYTES = 98336;
  private const long IMPORT_BYTES = 8 * (CONSTANT_PRODUCT_ROWS + MAX_LOCAL_MODULES);

  /// Names one scalar constant symbol.
  public const long MODULE_SYMBOL_CONSTANT = 1;
  /// Names one signed scalar symbol type.
  public const long MODULE_SYMBOL_SIGNED = CONSTANT_SIGNED;
  /// Names one Boolean scalar symbol type.
  public const long MODULE_SYMBOL_BOOLEAN = CONSTANT_BOOLEAN;

  /// Summarizes one complete source-to-symbol pass.
  public record CountedModuleSymbolPlan(
    long moduleCount,
    long symbolCount,
    long peakActiveSources,
    long finalGeneration
  ) {}

  // The expression resolver walks a contiguous list of declarations.
  // Gather their token coordinates in the scanned prefix. The write cursor
  // never passes the next unread member and every byte offset stays original.
  private long collectConstants(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long cursor,
    long count
  ) {
    long written = 0;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        if (cursor + 1 == count) {
          return written;
        }

        return -1;
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (front.valid == false) {
        return -1;
      }

      if (front.kind == TOKEN_CONST) {
        // Visibility can contain several modifiers. Keep the original
        // public token if one occurs. All other declarations are private.
        long first = front.nameToken - 2;
        while (cursor < first) limit MAX_COMPILER_TOKENS {
          if (sourceTokenCode(source, starts, lengths, cursor) == TOKEN_PUBLIC) {
            set(kinds, written, kinds[cursor]);
            set(starts, written, starts[cursor]);
            set(lengths, written, lengths[cursor]);
            written += 1;
            break;
          }

          cursor += 1;
        }

        while (first < front.nextToken) limit MAX_COMPILER_TOKENS {
          set(kinds, written, kinds[first]);
          set(starts, written, starts[first]);
          set(lengths, written, lengths[first]);
          written += 1;
          first += 1;
        }
      }

      cursor = front.nextToken;
    }

    return -1;
  }

  private boolean sameName(
    borrow utf8 source,
    long leftStart,
    long leftLength,
    long rightStart,
    long rightLength
  ) {
    if (leftLength == rightLength) {} else {
      return false;
    }

    long cursor = 0;
    while (cursor < leftLength) limit 256 {
      if (
        utf8Scalar(source, leftStart + cursor) == utf8Scalar(source, rightStart + cursor)
      ) {} else {
        return false;
      }

      cursor += 1;
    }

    return true;
  }

  private void evaluateDeclarations(
    borrow utf8 source,
    borrow byteview archive,
    borrow mut words importedRows,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long firstDeclaration,
    long declaration,
    long firstSymbol,
    long symbolCount,
    borrow mut words symbolValues,
    borrow mut words symbolResolved
  ) {
    long evaluatedDeclaration = firstDeclaration;
    long evaluatedSymbol = 0;
    while (evaluatedSymbol < symbolCount) limit MAX_CLASS_CONSTANTS {
      long evaluatedName = constantNameToken(
        source,
        tokenStarts,
        tokenLengths,
        evaluatedDeclaration
      );
      ExpressionResolution resolution = evaluateConstantExpressionWithProducts(
        source,
        tokenStarts,
        tokenLengths,
        firstDeclaration,
        declaration,
        evaluatedName,
        archive,
        importedRows
      );
      long fact = firstSymbol + evaluatedSymbol;
      if (resolution.found) {
        if (resolution.valid) {
          set(symbolValues, fact, resolution.value);
          set(symbolResolved, fact, 1);
        }
      }

      evaluatedDeclaration = constantDeclarationEnd(
        source,
        tokenStarts,
        tokenLengths,
        evaluatedDeclaration,
        declaration
      );
      evaluatedSymbol += 1;
    }
  }

  private long indexDeclaration(
    borrow utf8 source,
    long archiveStart,
    long module,
    long declaration,
    long tokenCount,
    long firstSymbol,
    long symbolCount,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes
  ) {
    long declarationEnd = constantDeclarationEnd(
      source,
      tokenStarts,
      tokenLengths,
      declaration,
      tokenCount
    );
    if (declaration < declarationEnd) {} else {
      return -1;
    }

    // constantDeclarationEnd checked the optional modifier. A bare const
    // belongs to this class and has no row in a direct importer's scope.
    long visibility = 0;
    if (
      sourceTokenCode(source, tokenStarts, tokenLengths, declaration) == TOKEN_PUBLIC
    ) {
      visibility = 1;
    }

    long name = constantNameToken(source, tokenStarts, tokenLengths, declaration);
    if (tokenKinds[name] == 1) {} else {
      return -1;
    }

    long prior = 0;
    while (prior < symbolCount) limit MAX_CLASS_CONSTANTS {
      long priorSymbol = firstSymbol + prior;
      if (
        sameName(
          source,
          symbolStarts[priorSymbol] - archiveStart,
          symbolLengths[priorSymbol],
          tokenStarts[name],
          tokenLengths[name]
        )
      ) {
        return -1;
      }

      prior += 1;
    }

    long symbol = firstSymbol + symbolCount;
    if (symbol < MAX_CLOSURE_SYMBOLS) {} else {
      return -1;
    }

    set(symbolOwners, symbol, module);
    set(symbolStarts, symbol, archiveStart + tokenStarts[name]);
    set(symbolLengths, symbol, tokenLengths[name]);
    set(symbolKinds, symbol, MODULE_SYMBOL_CONSTANT);
    set(symbolVisibilities, symbol, visibility);
    long symbolType = MODULE_SYMBOL_BOOLEAN;
    if (constantTypeSigned(source, tokenStarts, tokenLengths, declaration)) {
      symbolType = MODULE_SYMBOL_SIGNED;
    }

    set(symbolTypes, symbol, symbolType);
    return declarationEnd;
  }

  private long indexModuleConstants(
    borrow byteview archive,
    borrow utf8 source,
    long archiveStart,
    long module,
    long firstSymbol,
    borrow mut words importedRows,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words moduleRange,
    borrow mut words classRange,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved
  ) {
    long tokenCount = scanSemanticTokens(source, tokenKinds, tokenStarts, tokenLengths);
    if (tokenCount < 1) {
      return -1;
    }

    long body = moduleBodyStart(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      moduleRange,
      tokenCount
    );
    if (body < 0) {
      return -1;
    }

    if (
      classPrefixValid(source, tokenKinds, tokenStarts, tokenLengths, body, tokenCount)
    ) {} else {
      return -1;
    }

    long classToken = body + 2;
    set(classRange, 0, tokenStarts[classToken]);
    set(classRange, 1, tokenLengths[classToken]);

    long end = collectConstants(
      source,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      body + 4,
      tokenCount
    );
    if (end < 0) {
      return -1;
    }

    // Collect all names first. A constant may refer to a later declaration.
    long declaration = 0;
    long symbolCount = 0;
    while (declaration < end) limit MAX_CLASS_CONSTANTS + 1 {
      if (symbolCount == MAX_CLASS_CONSTANTS) {
        return -1;
      }

      long declarationEnd = indexDeclaration(
        source,
        archiveStart,
        module,
        declaration,
        end,
        firstSymbol,
        symbolCount,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        symbolOwners,
        symbolStarts,
        symbolLengths,
        symbolKinds,
        symbolVisibilities,
        symbolTypes
      );
      if (declarationEnd < 0) {
        return -1;
      }

      symbolCount += 1;
      declaration = declarationEnd;
    }

    evaluateDeclarations(
      source,
      archive,
      importedRows,
      tokenStarts,
      tokenLengths,
      /* firstDeclaration= */ 0,
      declaration,
      firstSymbol,
      symbolCount,
      symbolValues,
      symbolResolved
    );
    return symbolCount;
  }

  private long packVisibleValues(
    CountedClosurePlan plan,
    long module,
    borrow mut words processed,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words edgeTargets,
    borrow mut words importRanks,
    borrow mut words scratchFirstSymbols,
    borrow mut words scratchSymbolCounts,
    borrow mut words scratchVisibilities,
    borrow mut words scratchEdgeCounts,
    borrow mut words scratchModuleNameStarts,
    borrow mut words scratchModuleNameLengths,
    borrow mut words scratchStarts,
    borrow mut words scratchLengths,
    borrow mut words scratchTypes,
    borrow mut words scratchValues,
    borrow mut words scratchResolved,
    borrow mut words scratchImportedRows
  ) {
    long importedCount = countVisibleDeclarations(
      plan,
      module,
      processed,
      firstImports,
      directImportCounts,
      edgeTargets,
      scratchFirstSymbols,
      scratchSymbolCounts,
      scratchVisibilities,
      scratchEdgeCounts
    );
    long rank = 0;
    while (rank < directImportCounts[module]) limit 64 {
      assert(importRanks[firstImports[module] + rank] == rank);
      rank += 1;
    }

    long packedImported = writeDirectImportedValues(
      firstImports[module],
      directImportCounts[module],
      edgeTargets,
      scratchFirstSymbols,
      scratchSymbolCounts,
      scratchModuleNameStarts,
      scratchModuleNameLengths,
      scratchStarts,
      scratchLengths,
      scratchVisibilities,
      scratchTypes,
      scratchValues,
      scratchResolved,
      scratchImportedRows
    );
    assert(packedImported == importedCount);

    return importedCount;
  }

  private CountedModuleSymbolPlan stageSymbols(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words importRanks,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words scratchFirstSymbols,
    borrow mut words scratchSymbolCounts,
    borrow mut words scratchModuleNameStarts,
    borrow mut words scratchModuleNameLengths,
    borrow mut words scratchClassNameStarts,
    borrow mut words scratchClassNameLengths,
    borrow mut words scratchImportedCounts,
    borrow mut words scratchEdgeCounts,
    borrow mut words scratchOwners,
    borrow mut words scratchStarts,
    borrow mut words scratchLengths,
    borrow mut words scratchKinds,
    borrow mut words scratchVisibilities,
    borrow mut words scratchTypes,
    borrow mut words scratchValues,
    borrow mut words scratchResolved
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

    region work = new region(/* bytes= */ IMPORT_BYTES, /* allocations= */ 2);
    words scratchImportedRows = allocate(work, CONSTANT_PRODUCT_ROWS);
    words processed = allocate(work, MAX_LOCAL_MODULES);

    // Each scan overwrites its active token prefix. Keep those columns for
    // the whole pass so a long chain needs only one set of buffer IDs.
    region tokenArena = new region(/* bytes= */ TOKEN_ARENA_BYTES, /* allocations= */ 5);
    words tokenKinds = allocate(tokenArena, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(tokenArena, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(tokenArena, MAX_COMPILER_TOKENS);
    words moduleRange = allocate(tokenArena, 2);
    words classRange = allocate(tokenArena, 2);

    long symbolCount = 0;
    long finalGeneration = 0;
    long position = 0;
    while (position < plan.moduleCount) limit MAX_LOCAL_MODULES {
      long module = leafFirstOrder[position];
      long importedCount = packVisibleValues(
        plan,
        module,
        processed,
        firstImports,
        directImportCounts,
        edgeTargets,
        importRanks,
        scratchFirstSymbols,
        scratchSymbolCounts,
        scratchVisibilities,
        scratchEdgeCounts,
        scratchModuleNameStarts,
        scratchModuleNameLengths,
        scratchStarts,
        scratchLengths,
        scratchTypes,
        scratchValues,
        scratchResolved,
        scratchImportedRows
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

      set(scratchFirstSymbols, module, symbolCount);
      long localSymbols = indexModuleConstants(
        archive,
        activeSource,
        sourceStart,
        module,
        symbolCount,
        scratchImportedRows,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        moduleRange,
        classRange,
        scratchOwners,
        scratchStarts,
        scratchLengths,
        scratchKinds,
        scratchVisibilities,
        scratchTypes,
        scratchValues,
        scratchResolved
      );
      assert(-1 < localSymbols);
      set(scratchModuleNameStarts, module, sourceStart + moduleRange[0]);
      set(scratchModuleNameLengths, module, moduleRange[1]);
      set(scratchClassNameStarts, module, sourceStart + classRange[0]);
      set(scratchClassNameLengths, module, classRange[1]);
      symbolCount += localSymbols;
      assert(symbolCount < MAX_CLOSURE_SYMBOLS + 1);
      set(scratchSymbolCounts, module, localSymbols);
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

    CountedModuleSymbolPlan result = new CountedModuleSymbolPlan(
      plan.moduleCount,
      symbolCount,
      /* peakActiveSources= */ 1,
      finalGeneration
    );

    drop(classRange);
    drop(moduleRange);
    drop(tokenLengths);
    drop(tokenStarts);
    drop(tokenKinds);
    drop(tokenArena);

    drop(processed);
    drop(scratchImportedRows);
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
  private CountedModuleSymbolPlan indexSymbolRows(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words importRanks,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words scratchFirstSymbols,
    borrow mut words scratchSymbolCounts,
    borrow mut words scratchModuleNameStarts,
    borrow mut words scratchModuleNameLengths,
    borrow mut words scratchClassNameStarts,
    borrow mut words scratchClassNameLengths,
    borrow mut words scratchImportedCounts,
    borrow mut words scratchEdgeCounts,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved
  ) {
    assert(bufferLength(symbolOwners) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolStarts) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolLengths) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolKinds) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolVisibilities) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolTypes) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolValues) == MAX_CLOSURE_SYMBOLS);
    assert(bufferLength(symbolResolved) == MAX_CLOSURE_SYMBOLS);

    region arena = new region(/* bytes= */ DECLARATION_BYTES, /* allocations= */ 8);
    words scratchOwners = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchStarts = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchLengths = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchKinds = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchVisibilities = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchTypes = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchValues = allocate(arena, MAX_CLOSURE_SYMBOLS);
    words scratchResolved = allocate(arena, MAX_CLOSURE_SYMBOLS);

    CountedModuleSymbolPlan result = stageSymbols(
      archive,
      plan,
      edgeTargets,
      firstImports,
      directImportCounts,
      importRanks,
      leafFirstOrder,
      sourceStarts,
      sourceLengths,
      scratchFirstSymbols,
      scratchSymbolCounts,
      scratchModuleNameStarts,
      scratchModuleNameLengths,
      scratchClassNameStarts,
      scratchClassNameLengths,
      scratchImportedCounts,
      scratchEdgeCounts,
      scratchOwners,
      scratchStarts,
      scratchLengths,
      scratchKinds,
      scratchVisibilities,
      scratchTypes,
      scratchValues,
      scratchResolved
    );

    publishDeclarationColumn(scratchOwners, symbolOwners, result.symbolCount);
    publishDeclarationColumn(scratchStarts, symbolStarts, result.symbolCount);
    publishDeclarationColumn(scratchLengths, symbolLengths, result.symbolCount);
    publishDeclarationColumn(scratchKinds, symbolKinds, result.symbolCount);
    publishDeclarationColumn(scratchVisibilities, symbolVisibilities, result.symbolCount);
    publishDeclarationColumn(scratchTypes, symbolTypes, result.symbolCount);
    publishDeclarationColumn(scratchValues, symbolValues, result.symbolCount);
    publishDeclarationColumn(scratchResolved, symbolResolved, result.symbolCount);

    drop(arena);
    return result;
  }

  /// Stages each source once, then publishes declaration names and scalar products.
  ///
  /// One edge receives its dependency's public-symbol count only after that dependency has
  /// completed. Module, class, and symbol names remain validated immutable archive ranges.
  public CountedModuleSymbolPlan indexCountedModuleSymbols(
    borrow byteview archive,
    CountedClosurePlan plan,
    borrow mut words edgeTargets,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words importRanks,
    borrow mut words leafFirstOrder,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths,
    borrow mut words moduleFirstSymbols,
    borrow mut words moduleSymbolCounts,
    borrow mut words moduleProductNameStarts,
    borrow mut words moduleProductNameLengths,
    borrow mut words classNameStarts,
    borrow mut words classNameLengths,
    borrow mut words moduleImportedSymbolCounts,
    borrow mut words edgeSymbolCounts,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved
  ) {
    assert(0 < plan.moduleCount);
    assert(plan.moduleCount < MAX_LOCAL_MODULES + 1);
    assert(-1 < plan.importCount);
    assert(plan.importCount < MAX_IMPORTS + 1);

    assert(bufferLength(moduleFirstSymbols) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleSymbolCounts) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleProductNameStarts) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleProductNameLengths) == MAX_LOCAL_MODULES);
    assert(bufferLength(classNameStarts) == MAX_LOCAL_MODULES);
    assert(bufferLength(classNameLengths) == MAX_LOCAL_MODULES);
    assert(bufferLength(moduleImportedSymbolCounts) == MAX_LOCAL_MODULES);
    assert(bufferLength(edgeSymbolCounts) == MAX_IMPORTS);

    region arena = new region(/* bytes= */ INDEX_BYTES, /* allocations= */ 8);
    words scratchFirstSymbols = allocate(arena, MAX_LOCAL_MODULES);
    words scratchSymbolCounts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchModuleNameStarts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchModuleNameLengths = allocate(arena, MAX_LOCAL_MODULES);
    words scratchClassNameStarts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchClassNameLengths = allocate(arena, MAX_LOCAL_MODULES);
    words scratchImportedCounts = allocate(arena, MAX_LOCAL_MODULES);
    words scratchEdgeCounts = allocate(arena, MAX_IMPORTS);

    CountedModuleSymbolPlan result = indexSymbolRows(
      archive,
      plan,
      edgeTargets,
      firstImports,
      directImportCounts,
      importRanks,
      leafFirstOrder,
      sourceStarts,
      sourceLengths,
      scratchFirstSymbols,
      scratchSymbolCounts,
      scratchModuleNameStarts,
      scratchModuleNameLengths,
      scratchClassNameStarts,
      scratchClassNameLengths,
      scratchImportedCounts,
      scratchEdgeCounts,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolKinds,
      symbolVisibilities,
      symbolTypes,
      symbolValues,
      symbolResolved
    );

    publishDeclarationColumn(scratchFirstSymbols, moduleFirstSymbols, plan.moduleCount);
    publishDeclarationColumn(scratchSymbolCounts, moduleSymbolCounts, plan.moduleCount);
    publishDeclarationColumn(scratchModuleNameStarts, moduleProductNameStarts, plan.moduleCount);
    publishDeclarationColumn(
      scratchModuleNameLengths,
      moduleProductNameLengths,
      plan.moduleCount
    );
    publishDeclarationColumn(scratchClassNameStarts, classNameStarts, plan.moduleCount);
    publishDeclarationColumn(scratchClassNameLengths, classNameLengths, plan.moduleCount);
    publishDeclarationColumn(scratchImportedCounts, moduleImportedSymbolCounts, plan.moduleCount);

    publishDeclarationColumn(scratchEdgeCounts, edgeSymbolCounts, plan.importCount);

    drop(arena);
    return result;
  }
}
