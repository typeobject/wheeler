//! Plans one bounded imported scalar-helper table before canonical lowering.

module wheeler.compiler.imported_helpers;

import wheeler.compiler.class_constants;
import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_declarations;
import wheeler.compiler.helper_abi;
import wheeler.compiler.helper_proofs;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.module_qualifications;
import wheeler.compiler.shared_declarations;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class ImportedHelpers {
  private record HelperFacts(
    long count,
    long exportedCount,
    boolean privateNamesHidden,
    boolean valid
  ) {}

  private HelperFacts invalidFacts() {
    return new HelperFacts(0, 0, false, false);
  }

  private boolean rootContainsName(
    borrow utf8 importedSource,
    borrow mut words importedStarts,
    borrow mut words importedLengths,
    long name,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    long rootCount
  ) {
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
          return true;
        }
      }

      rootToken += 1;
    }

    return false;
  }

  private long functionEnd(
    borrow utf8 source,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    long declaration,
    long closeToken
  ) {
    long cursor = declaration + 3;
    while (cursor < closeToken) limit MAX_COMPILER_TOKENS {
      if (
        punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_OPEN_BRACE)
      ) {
        long depth = 1;
        cursor += 1;
        while (cursor < closeToken) limit MAX_COMPILER_TOKENS {
          if (
            punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_OPEN_BRACE)
          ) {
            depth += 1;
          }

          if (
            punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE)
          ) {
            depth -= 1;
            if (depth == 0) {
              return cursor + 1;
            }
          }

          cursor += 1;
        }

        return -1;
      }

      cursor += 1;
    }

    return -1;
  }

  private HelperFacts helperFacts(
    borrow utf8 importedSource,
    borrow mut words importedKinds,
    borrow mut words importedStarts,
    borrow mut words importedLengths,
    long memberStart,
    long closeToken,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    long rootCount
  ) {
    long cursor = memberStart;
    long count = 0;
    long exported = 0;
    while (cursor < closeToken) limit MAX_IMPORTED_SCALAR_HELPERS {
      long visibility = sourceTokenCode(importedSource, importedStarts, importedLengths, cursor);
      if (visibility == TOKEN_PUBLIC) {
        exported += 1;
      } else {
        if (visibility == TOKEN_PRIVATE) {} else {
          return invalidFacts();
        }
      }

      long name = helperNameToken(
        importedSource,
        importedKinds,
        importedStarts,
        cursor,
        closeToken
      );
      if (-1 < name) {} else {
        return invalidFacts();
      }

      boolean reversible = helperReversible(
        importedSource,
        importedStarts,
        importedLengths,
        cursor
      );

      if (visibility == TOKEN_PRIVATE) {
        if (
          rootContainsName(
            importedSource,
            importedStarts,
            importedLengths,
            name,
            rootSource,
            rootKinds,
            rootStarts,
            rootLengths,
            rootBody,
            rootCount
          )
        ) {
          return invalidFacts();
        }
      }

      long next = functionEnd(
        importedSource,
        importedKinds,
        importedStarts,
        cursor,
        closeToken
      );
      if (cursor < next) {} else {
        return invalidFacts();
      }

      long proofNext = helperProofEnd(
        importedSource,
        importedKinds,
        importedStarts,
        importedLengths,
        next,
        closeToken,
        name
      );
      if (proofNext < 0) {
        return invalidFacts();
      }

      if (reversible) {} else {
        if (proofNext == next) {} else {
          return invalidFacts();
        }
      }

      cursor = proofNext;
      count += 1;
    }

    if (cursor == closeToken) {
      if (0 < count) {
        return new HelperFacts(count, exported, true, true);
      }
    }

    return invalidFacts();
  }

  private long sharedHelperConstantBytes(
    borrow utf8 importedSource,
    borrow mut words importedKinds,
    borrow mut words importedStarts,
    borrow mut words importedLengths,
    long firstDeclaration,
    long memberStart,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    ClassPrelude rootPrelude,
    long rootCount,
    ImportedQualification moduleName
  ) {
    if (rootPrelude.valid == false) {
      return -1;
    }

    long rootFirst = rootPrelude.constantStart;
    long rootMember = rootPrelude.constantEnd;
    if (rootMember < rootFirst) {
      return -1;
    }

    if (rootMember < rootCount) {} else {
      return -1;
    }

    long skipped = 0;
    long declaration = firstDeclaration;
    while (declaration < memberStart) limit MAX_CLASS_CONSTANTS {
      long next = constantDeclarationEnd(
        importedSource,
        importedStarts,
        importedLengths,
        declaration,
        memberStart
      );
      if (declaration < next) {} else {
        return -1;
      }

      boolean shared = sharedPrivateDeclaration(
        importedSource,
        importedKinds,
        importedStarts,
        importedLengths,
        declaration,
        next,
        rootSource,
        rootKinds,
        rootStarts,
        rootLengths,
        rootFirst,
        rootMember
      );
      if (shared) {
        long name = constantNameToken(
          importedSource,
          importedStarts,
          importedLengths,
          declaration
        );
        QualifiedNameSpan nameSpan = new QualifiedNameSpan(
          importedStarts[name],
          importedLengths[name]
        );
        if (
          qualifiedPrivateNameUsed(
            importedSource,
            moduleName,
            nameSpan,
            rootSource,
            rootKinds,
            rootStarts,
            rootLengths,
            rootCount
          )
        ) {
          return -1;
        }

        long end = importedStarts[next - 1] + importedLengths[next - 1];
        skipped += end - importedStarts[declaration];
      } else {
        if (
          privateConstantNamesHidden(
            importedSource,
            importedStarts,
            importedLengths,
            declaration,
            next,
            rootSource,
            rootKinds,
            rootStarts,
            rootLengths,
            rootBody,
            rootCount
          )
        ) {} else {
          return -1;
        }
      }

      declaration = next;
    }

    return skipped;
  }

  // Shared imports skip identical private constants. Measure those bytes
  // before placing the remaining declarations after the root constants.
  private LinkPlan helperPlan(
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
    boolean shared
  ) {
    if (view.member == view.close) {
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

    long exports = 0;
    if (view.first < view.member) {
      exports = exportedConstantCount(
        imported,
        kinds,
        starts,
        lengths,
        view.first,
        view.member
      );
      if (exports < 0) {
        return invalidImportPlan();
      }
    }

    ClassPrelude prelude = view.prelude;
    long insertion = prelude.constantStart;
    long sharedBytes = 0;
    if (shared) {
      sharedBytes = sharedHelperConstantBytes(
        imported,
        kinds,
        starts,
        lengths,
        view.first,
        view.member,
        root,
        rootKinds,
        rootStarts,
        rootLengths,
        view.rootBody,
        prelude,
        view.rootCount,
        name
      );
      if (sharedBytes < 1) {
        return invalidImportPlan();
      }

      insertion = prelude.constantEnd;
    } else {
      boolean hidden = privateConstantNamesHidden(
        imported,
        starts,
        lengths,
        view.first,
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
    }

    HelperFacts helpers = helperFacts(
      imported,
      kinds,
      starts,
      lengths,
      view.member,
      view.close,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      view.rootBody,
      view.rootCount
    );
    if (helpers.valid == false) {
      return invalidImportPlan();
    }

    return measuredImport(
      name,
      selected,
      starts[view.first],
      starts[view.close],
      rootStarts[insertion],
      bufferLength(root),
      helpers.count,
      exports + helpers.exportedCount,
      sharedBytes,
      /* privatize= */ true
    );
  }

  private LinkPlan planResolvedHelperImportMode(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount,
    boolean sharedConstants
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
      /* allowResolvedImports= */ true
    );
    LinkPlan result = invalidImportPlan();
    match (window) {
      case ImportWindow.Invalid() {}
      case ImportWindow.Ready(ImportView view) {
        result = helperPlan(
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
          sharedConstants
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

  /// Plans one resolved dependency containing constants followed by scalar helpers.
  public LinkPlan planResolvedHelperImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planResolvedHelperImportMode(importedSource, rootSource, expectedImportCount, false);
  }

  /// Plans one helper dependency after dropping exact shared private declarations.
  public LinkPlan planSharedResolvedHelperImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    long expectedImportCount
  ) {
    return planResolvedHelperImportMode(importedSource, rootSource, expectedImportCount, true);
  }
}
