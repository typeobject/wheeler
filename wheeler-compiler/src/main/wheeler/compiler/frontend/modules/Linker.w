//! Links bounded public-constant dependencies into a native source.

module wheeler.compiler.module_linker;

import wheeler.compiler.class_constants;
import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_declarations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_qualifications;
import wheeler.compiler.shared_declarations;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.lexer.scanner;

classical class ModuleLinker {
  /// Both scans keep their tokens. Only the imported module needs a name
  /// after the header scan, so the two scans can reuse one range.
  public const long LINKER_SCRATCH_ARENA_BYTES = 8 * (6 * MAX_COMPILER_TOKENS + 2);
  private const long LINKER_TOKEN_ARENA_BYTES = 98304;

  /// Names the byte width of the canonical private visibility token.
  public const long PRIVATE_VISIBILITY_BYTES = 7;

  /// Carries byte ranges for one validated synthetic linked source.
  public record LinkPlan(
    long importedStart,
    long importedLength,
    long importedModuleStart,
    long importedModuleLength,
    long linkedOwnerStart,
    long linkedOwnerLength,
    long importedHelperCount,
    long rootInsertion,
    long linkedLength,
    long qualificationCount,
    long exportedCount,
    boolean privatizeExports,
    boolean valid
  ) {}

  /// Carries one selected direct-import name from the root source.
  public record ImportRange(long start, long length, boolean valid) {}

  /// Both planners and the helper writer consume these token coordinates.
  public record ImportView(
    long first,
    long member,
    long close,
    long rootBody,
    long rootCount,
    ClassPrelude prelude,
    ImportedQualification moduleName
  ) {}

  /// No caller may use a partial prefix when either scan fails.
  public variant ImportWindow {
    case Ready(ImportView view);
    case Invalid();
  }

  /// Reject an import before allocating space for the linked source.
  public LinkPlan invalidImportPlan() {
    return new LinkPlan(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, false, false);
  }

  private long compactTokens(
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long count
  ) {
    long readCursor = 0;
    long writeCursor = 0;
    while (readCursor < count) limit MAX_COMPILER_TOKENS {
      long kind = tokenKinds[readCursor];
      if (kind == 4) {} else {
        if (kind == 5) {} else {
          set(tokenKinds, writeCursor, kind);
          set(tokenStarts, writeCursor, tokenStarts[readCursor]);
          set(tokenLengths, writeCursor, tokenLengths[readCursor]);
          writeCursor += 1;
        }
      }

      readCursor += 1;
    }

    return writeCursor;
  }

  /// Scans one bounded source and removes trivia in place.
  public long scanSemanticTokens(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths
  ) {
    ScanResult scanned = scan(source, tokenKinds, tokenStarts, tokenLengths);
    match (scanned) {
      case ScanResult.Error(ScanDiagnostic diagnostic) {
        long ignoredOffset = diagnostic.offset;
        return -1;
      }
      case ScanResult.Value(long count) {
        return compactTokens(tokenKinds, tokenStarts, tokenLengths, count);
      }
    }
  }

  /// Checks the class prefix at the end of the source header.
  public boolean classPrefixValid(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long bodyStart,
    long count
  ) {
    if (bodyStart + 3 < count) {} else {
      return false;
    }

    long domain = classDomain(sourceTokenCode(source, tokenStarts, tokenLengths, bodyStart));
    if (domain < 0) {
      return false;
    }

    if (0 < bodyStart) {
      if (domain != 0) {
        return false;
      }
    }

    if (
      sourceTokenCode(source, tokenStarts, tokenLengths, bodyStart + 1) == TOKEN_CLASS
    ) {} else {
      return false;
    }

    if (tokenKinds[bodyStart + 2] == 1) {} else {
      return false;
    }

    return punctuationAt(
      source,
      tokenKinds,
      tokenStarts,
      bodyStart + 3,
      PUNCTUATION_OPEN_BRACE
    );
  }

  private boolean headerHasNoImports(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long bodyStart
  ) {
    long cursor = 0;
    while (cursor < bodyStart) limit MAX_COMPILER_TOKENS {
      if (sourceTokenCode(source, tokenStarts, tokenLengths, cursor) == TOKEN_IMPORT) {
        return false;
      }

      cursor += 1;
    }

    return true;
  }

  /// Finds one selected import while checking the complete root import count.
  public ImportRange selectedImportRange(
    borrow utf8 importedSource,
    long moduleStart,
    long moduleLength,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    long expectedImportCount
  ) {
    long cursor = 0;
    long importCount = 0;
    long selectedCount = 0;
    long selectedStart = 0;
    long selectedLength = 0;
    while (cursor < rootBody) limit MAX_COMPILER_TOKENS {
      if (
        sourceTokenCode(rootSource, rootStarts, rootLengths, cursor) == TOKEN_IMPORT
      ) {
        importCount += 1;
        long name = cursor + 1;
        long semicolon = name;
        while (semicolon < rootBody) limit MAX_QUALIFIED_NAME_TOKENS {
          if (
            punctuationAt(rootSource, rootKinds, rootStarts, semicolon, PUNCTUATION_SEMICOLON)
          ) {
            long nameLength = rootStarts[semicolon] - rootStarts[name];
            if (
              rangesEqual(
                importedSource,
                moduleStart,
                moduleLength,
                rootSource,
                rootStarts[name],
                nameLength
              )
            ) {
              selectedCount += 1;
              selectedStart = rootStarts[name];
              selectedLength = nameLength;
            }

            cursor = semicolon;
            break;
          }

          semicolon += 1;
        }
      }

      cursor += 1;
    }

    if (importCount == expectedImportCount) {
      if (selectedCount == 1) {
        return new ImportRange(selectedStart, selectedLength, true);
      }
    }

    return new ImportRange(0, 0, false);
  }

  /// Counts public declarations in one validated constant prefix.
  public long exportedConstantCount(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long firstDeclaration,
    long memberStart
  ) {
    if (firstDeclaration < memberStart) {} else {
      return -1;
    }

    long cursor = firstDeclaration;
    long exportedCount = 0;
    while (cursor < memberStart) limit MAX_CLASS_CONSTANTS {
      long visibility = sourceTokenCode(source, tokenStarts, tokenLengths, cursor);
      if (visibility == TOKEN_PUBLIC) {
        exportedCount += 1;
      } else {
        if (visibility == TOKEN_PRIVATE) {} else {
          return -1;
        }
      }

      long next = constantDeclarationEnd(
        source,
        tokenStarts,
        tokenLengths,
        cursor,
        memberStart
      );
      if (cursor < next) {} else {
        return -1;
      }

      cursor = next;
    }

    if (cursor == memberStart) {
      return exportedCount;
    }

    return -1;
  }

  /// Rejects root references to private names in one constant prefix.
  public boolean privateConstantNamesHidden(
    borrow utf8 importedSource,
    borrow mut words importedStarts,
    borrow mut words importedLengths,
    long firstDeclaration,
    long memberStart,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    long rootCount
  ) {
    long declaration = firstDeclaration;
    while (declaration < memberStart) limit MAX_CLASS_CONSTANTS {
      if (
        sourceTokenCode(importedSource, importedStarts, importedLengths, declaration)
          == TOKEN_PRIVATE
      ) {
        long name = constantNameToken(
          importedSource,
          importedStarts,
          importedLengths,
          declaration
        );
        long rootToken = rootBody + 4;
        while (rootToken < rootCount) limit MAX_COMPILER_TOKENS {
          if (rootKinds[rootToken] == 1) {
            if (
              rangesEqual(
                importedSource,
                importedStarts[name],
                importedLengths[name],
                rootSource,
                rootStarts[rootToken],
                rootLengths[rootToken]
              )
            ) {
              return false;
            }
          }

          rootToken += 1;
        }
      }

      long next = constantDeclarationEnd(
        importedSource,
        importedStarts,
        importedLengths,
        declaration,
        memberStart
      );
      if (declaration < next) {} else {
        return false;
      }

      declaration = next;
    }

    return declaration == memberStart;
  }

  private long linkBody(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words moduleRange,
    long count
  ) {
    if (count < 1) {
      return -1;
    }

    long body = moduleBodyStart(source, kinds, starts, lengths, moduleRange, count);
    if (body < 0) {
      return -1;
    }

    if (classPrefixValid(source, kinds, starts, lengths, body, count) == false) {
      return -1;
    }

    return body;
  }

  /// Check both headers and the constant prefixes before deciding whether
  /// this import can contribute helpers or only constants.
  public ImportWindow scanImportWindow(
    borrow utf8 imported,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow utf8 root,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    borrow mut words moduleRange,
    boolean allowResolvedImports
  ) {
    long rootCount = scanSemanticTokens(root, rootKinds, rootStarts, rootLengths);
    long rootBody = linkBody(root, rootKinds, rootStarts, rootLengths, moduleRange, rootCount);
    if (rootBody < 0) {
      return new ImportWindow.Invalid();
    }

    long count = scanSemanticTokens(imported, kinds, starts, lengths);
    long body = linkBody(imported, kinds, starts, lengths, moduleRange, count);
    if (body < 1) {
      return new ImportWindow.Invalid();
    }

    if (allowResolvedImports == false) {
      if (headerHasNoImports(imported, starts, lengths, body) == false) {
        return new ImportWindow.Invalid();
      }
    }

    long first = body + 4;
    long close = count - 1;
    if (close < first) {
      return new ImportWindow.Invalid();
    }

    if (
      punctuationAt(imported, kinds, starts, close, PUNCTUATION_CLOSE_BRACE) == false
    ) {
      return new ImportWindow.Invalid();
    }

    long member = classMemberStart(imported, kinds, starts, lengths, first, count);
    if (member < first) {
      return new ImportWindow.Invalid();
    }

    if (close < member) {
      return new ImportWindow.Invalid();
    }

    ClassPrelude prelude = resolveClassPrelude(
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      rootBody + 4,
      rootCount
    );
    if (prelude.valid == false) {
      return new ImportWindow.Invalid();
    }

    long start = moduleRange[0];
    long length = moduleRange[1];
    long uses = qualificationCount(
      imported,
      start,
      length,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      rootCount
    );
    if (uses < 0) {
      return new ImportWindow.Invalid();
    }

    ImportedQualification name = new ImportedQualification(start, length, uses);
    return new ImportWindow.Ready(
      new ImportView(first, member, close, rootBody, rootCount, prelude, name)
    );
  }

  /// Each qualification removes the module name and two colons. Rewriting
  /// public as private adds one byte for each export we hide.
  public LinkPlan measuredImport(
    ImportedQualification name,
    ImportRange selected,
    long start,
    long end,
    long insertion,
    long rootLength,
    long helpers,
    long exports,
    long sharedBytes,
    boolean privatize
  ) {
    long removed = name.count * (name.length + QUALIFICATION_SEPARATOR_BYTES);
    long length = end - start;
    long linked = rootLength + length - removed - sharedBytes;
    if (privatize) {
      linked += exports;
    }

    if (MAX_LINKED_SOURCE_BYTES < linked) {
      return invalidImportPlan();
    }

    return new LinkPlan(
      start,
      length,
      name.start,
      name.length,
      selected.start,
      selected.length,
      helpers,
      insertion,
      linked,
      name.count,
      exports,
      privatize,
      true
    );
  }

  private LinkPlan constantPlan(
    ImportView view,
    borrow utf8 imported,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow utf8 root,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long expectedImportCount,
    boolean privatize,
    boolean shared,
    boolean trailing
  ) {
    if (view.member != view.close) {
      return invalidImportPlan();
    }

    ImportedQualification name = view.moduleName;
    ImportRange selected = selectedImportRange(
      imported,
      name.start,
      name.length,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      view.rootBody,
      expectedImportCount
    );
    if (selected.valid == false) {
      return invalidImportPlan();
    }

    ClassPrelude prelude = view.prelude;
    long first = view.first;
    long insertion = prelude.constantStart;
    if (shared) {
      first = sharedPrivatePrefixEnd(
        imported,
        kinds,
        starts,
        lengths,
        first,
        view.member,
        root,
        rootKinds,
        rootStarts,
        rootLengths,
        prelude.constantStart,
        prelude.constantEnd,
        view.rootCount,
        name
      );
      if (first < 0) {
        return invalidImportPlan();
      }

      if (trailing) {
        insertion = prelude.constantEnd;
      }
    }

    long exports = exportedConstantCount(imported, kinds, starts, lengths, first, view.member);
    if (exports < 1) {
      return invalidImportPlan();
    }

    boolean hidden = privateConstantNamesHidden(
      imported,
      starts,
      lengths,
      first,
      view.member,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      view.rootBody,
      view.rootCount
    );
    if (hidden == false) {
      return invalidImportPlan();
    }

    return measuredImport(
      name,
      selected,
      starts[first],
      starts[view.member],
      rootStarts[insertion],
      bufferLength(root),
      /* helpers= */ 0,
      exports,
      /* sharedBytes= */ 0,
      privatize
    );
  }

  private LinkPlan planConstantImportMode(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount,
    boolean allowResolvedImports,
    boolean privatizeExports,
    boolean deduplicateSharedPrefix,
    boolean trailingSharedDeclarations
  ) {
    region scratch = new region(/* bytes= */ LINKER_SCRATCH_ARENA_BYTES, /* allocations= */ 7);
    words importedKinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words importedStarts = allocate(scratch, MAX_COMPILER_TOKENS);
    words importedLengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words rootKinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words rootStarts = allocate(scratch, MAX_COMPILER_TOKENS);
    words rootLengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words moduleRange = allocate(scratch, 2);
    ImportWindow window = scanImportWindow(
      importedSource,
      importedKinds,
      importedStarts,
      importedLengths,
      rootSource,
      rootKinds,
      rootStarts,
      rootLengths,
      moduleRange,
      allowResolvedImports
    );
    LinkPlan result = invalidImportPlan();
    match (window) {
      case ImportWindow.Invalid() {}
      case ImportWindow.Ready(ImportView view) {
        result = constantPlan(
          view,
          importedSource,
          importedKinds,
          importedStarts,
          importedLengths,
          rootSource,
          rootKinds,
          rootStarts,
          rootLengths,
          expectedImportCount,
          privatizeExports,
          deduplicateSharedPrefix,
          trailingSharedDeclarations
        );
      }
    }

    drop(moduleRange);
    drop(rootLengths);
    drop(rootStarts);
    drop(rootKinds);
    drop(importedLengths);
    drop(importedStarts);
    drop(importedKinds);
    drop(scratch);
    return result;
  }

  /// Plans one selected direct constant import without mutating caller output.
  public LinkPlan planConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      false,
      false,
      false,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Plans one leaf dependency whose exports become private in an importing module.
  public LinkPlan planPrivateConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      false,
      true,
      false,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Plans one resolved dependency whose exports become private in its importer.
  public LinkPlan planPrivateResolvedConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      true,
      true,
      false,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Plans one shared dependency after dropping an identical private declaration prefix.
  public LinkPlan planSharedResolvedConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      true,
      true,
      true,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Plans one public dependency after dropping an identical private declaration prefix.
  public LinkPlan planSharedResolvedPublicConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      true,
      false,
      true,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Plans one shared public dependency after every existing constant declaration.
  public LinkPlan planTrailingSharedResolvedPublicConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      true,
      false,
      true,
      /* trailingSharedDeclarations= */ true
    );
  }

  /// Plans one module after every import in its header has been resolved.
  public LinkPlan planResolvedConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planConstantImportMode(
      importedSource,
      rootSource,
      expectedImportCount,
      true,
      false,
      false,
      /* trailingSharedDeclarations= */ false
    );
  }

  /// Copies one validated ASCII source range without interpretation.
  public long copyLinkedAscii(
    borrow utf8 source,
    long start,
    long length,
    borrow mut bytes output,
    long outputStart
  ) {
    long cursor = 0;
    while (cursor < length) limit MAX_LINKED_SOURCE_BYTES {
      if (utf8Width(source, start + cursor) == 1) {} else {
        return -1;
      }

      setByte(output, outputStart + cursor, utf8Scalar(source, start + cursor));
      cursor += 1;
    }

    return outputStart + length;
  }

  private long copyImportedDeclarations(
    borrow utf8 importedSource,
    LinkPlan plan,
    borrow mut bytes output,
    long outputStart
  ) {
    if (plan.privatizeExports) {} else {
      return copyLinkedAscii(
        importedSource,
        plan.importedStart,
        plan.importedLength,
        output,
        outputStart
      );
    }

    region scratch = new region(/* bytes= */ LINKER_TOKEN_ARENA_BYTES, /* allocations= */ 3);
    words tokenKinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words tokenStarts = allocate(scratch, MAX_COMPILER_TOKENS);
    words tokenLengths = allocate(scratch, MAX_COMPILER_TOKENS);
    long tokenCount = scanSemanticTokens(importedSource, tokenKinds, tokenStarts, tokenLengths);
    long sourceCursor = plan.importedStart;
    long importedEnd = plan.importedStart + plan.importedLength;
    long outputCursor = outputStart;
    long tokenCursor = 0;
    long privatized = 0;
    while (tokenCursor < tokenCount) limit MAX_COMPILER_TOKENS {
      long tokenStart = tokenStarts[tokenCursor];
      if (plan.importedStart < tokenStart + 1) {
        if (tokenStart < importedEnd) {
          if (
            sourceTokenCode(importedSource, tokenStarts, tokenLengths, tokenCursor) == TOKEN_PUBLIC
          ) {
            outputCursor = copyLinkedAscii(
              importedSource,
              sourceCursor,
              tokenStart - sourceCursor,
              output,
              outputCursor
            );
            writeAscii(output, outputCursor, "private");
            outputCursor += PRIVATE_VISIBILITY_BYTES;
            sourceCursor = tokenStart + tokenLengths[tokenCursor];
            privatized += 1;
          }

          long next = constantDeclarationEnd(
            importedSource,
            tokenStarts,
            tokenLengths,
            tokenCursor,
            tokenCount
          );
          if (tokenCursor < next) {} else {
            privatized = -1;
            break;
          }

          tokenCursor = next - 1;
        }
      }

      tokenCursor += 1;
    }

    if (privatized == plan.exportedCount) {
      outputCursor = copyLinkedAscii(
        importedSource,
        sourceCursor,
        importedEnd - sourceCursor,
        output,
        outputCursor
      );
    } else {
      outputCursor = -1;
    }

    drop(tokenLengths);
    drop(tokenStarts);
    drop(tokenKinds);
    drop(scratch);
    return outputCursor;
  }

  /// Writes one previously validated synthetic source into exact caller storage.
  public long writeConstantImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    LinkPlan plan,
    borrow mut bytes output
  ) {
    if (plan.valid) {} else {
      return -1;
    }

    if (bufferLength(output) == plan.linkedLength) {} else {
      return -1;
    }

    region scratch = new region(/* bytes= */ LINKER_TOKEN_ARENA_BYTES, /* allocations= */ 3);
    words rootKinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words rootStarts = allocate(scratch, MAX_COMPILER_TOKENS);
    words rootLengths = allocate(scratch, MAX_COMPILER_TOKENS);
    long rootCount = scanSemanticTokens(rootSource, rootKinds, rootStarts, rootLengths);
    long qualifications = qualificationCount(
      importedSource,
      plan.importedModuleStart,
      plan.importedModuleLength,
      rootSource,
      rootKinds,
      rootStarts,
      rootLengths,
      rootCount
    );
    long result = -1;
    if (-1 < qualifications) {
      if (qualifications == plan.qualificationCount) {
        ImportedQualification moduleName = new ImportedQualification(
          plan.importedModuleStart,
          plan.importedModuleLength,
          qualifications
        );
        QualifiedRootWindow first = new QualifiedRootWindow(0, plan.rootInsertion, 0, rootCount);
        long cursor = copyLinkedRootAscii(
          importedSource,
          moduleName,
          rootSource,
          rootKinds,
          rootStarts,
          rootLengths,
          first,
          output
        );
        if (-1 < cursor) {
          cursor = copyImportedDeclarations(importedSource, plan, output, cursor);
          if (-1 < cursor) {
            QualifiedRootWindow tail = new QualifiedRootWindow(
              plan.rootInsertion,
              bufferLength(rootSource) - plan.rootInsertion,
              cursor,
              rootCount
            );
            result = copyLinkedRootAscii(
              importedSource,
              moduleName,
              rootSource,
              rootKinds,
              rootStarts,
              rootLengths,
              tail,
              output
            );
          }
        }
      }
    }

    drop(rootLengths);
    drop(rootStarts);
    drop(rootKinds);
    drop(scratch);
    return result;
  }
}
