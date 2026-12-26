//! Keeps linked helper declarations ahead of every executable member.

module wheeler.compiler.canonical_helper_linking;

import wheeler.compiler.class_layouts;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_declarations;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_linker;
import wheeler.compiler.module_qualifications;
import wheeler.compiler.shared_declarations;
import wheeler.compiler.tokens;

classical class CanonicalHelperLinking {
  private record ImportedRangeCopy(long cursor, long privatized, boolean valid) {}

  private ImportedRangeCopy copyImportedRange(
    borrow utf8 source,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    long tokenCount,
    long start,
    long length,
    boolean privatize,
    borrow mut bytes output,
    long outputStart
  ) {
    if (privatize) {} else {
      long copied = copyLinkedAscii(source, start, length, output, outputStart);
      return new ImportedRangeCopy(copied, 0, -1 < copied);
    }

    long sourceCursor = start;
    long sourceEnd = start + length;
    long outputCursor = outputStart;
    long tokenCursor = 0;
    long privatized = 0;
    while (tokenCursor < tokenCount) limit MAX_COMPILER_TOKENS {
      long tokenStart = tokenStarts[tokenCursor];
      if (start < tokenStart + 1) {
        if (tokenStart < sourceEnd) {
          if (
            sourceTokenCode(source, tokenStarts, tokenLengths, tokenCursor) == TOKEN_PUBLIC
          ) {
            outputCursor = copyLinkedAscii(
              source,
              sourceCursor,
              tokenStart - sourceCursor,
              output,
              outputCursor
            );
            if (-1 < outputCursor) {} else {
              return new ImportedRangeCopy(-1, privatized, false);
            }

            writeAscii(output, outputCursor, "private");
            outputCursor += PRIVATE_VISIBILITY_BYTES;
            sourceCursor = tokenStart + tokenLengths[tokenCursor];
            privatized += 1;
          }
        }
      }

      tokenCursor += 1;
    }

    outputCursor = copyLinkedAscii(
      source,
      sourceCursor,
      sourceEnd - sourceCursor,
      output,
      outputCursor
    );
    return new ImportedRangeCopy(outputCursor, privatized, -1 < outputCursor);
  }

  private ImportedRangeCopy copyConstantRange(
    borrow utf8 importedSource,
    borrow mut words importedKinds,
    borrow mut words importedStarts,
    borrow mut words importedLengths,
    long importedFirst,
    long importedMember,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootFirst,
    long rootMember,
    LinkPlan plan,
    borrow mut bytes output,
    long outputStart
  ) {
    long cursor = outputStart;
    long sourceCursor = plan.importedStart;
    long privatized = 0;
    long declaration = importedFirst;
    while (declaration < importedMember) limit MAX_CLASS_CONSTANTS {
      long next = constantDeclarationEnd(
        importedSource,
        importedStarts,
        importedLengths,
        declaration,
        importedMember
      );
      if (declaration < next) {} else {
        return new ImportedRangeCopy(-1, privatized, false);
      }

      long declarationStart = importedStarts[declaration];
      if (plan.importedStart < declarationStart + 1) {
        long declarationEnd = importedStarts[next - 1] + importedLengths[next - 1];
        cursor = copyLinkedAscii(
          importedSource,
          sourceCursor,
          declarationStart - sourceCursor,
          output,
          cursor
        );
        if (-1 < cursor) {} else {
          return new ImportedRangeCopy(-1, privatized, false);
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
        if (shared == false) {
          if (plan.privatizeExports) {
            if (
              sourceTokenCode(importedSource, importedStarts, importedLengths, declaration)
                == TOKEN_PUBLIC
            ) {
              writeAscii(output, cursor, "private");
              cursor += PRIVATE_VISIBILITY_BYTES;
              declarationStart += importedLengths[declaration];
              privatized += 1;
            }
          }

          cursor = copyLinkedAscii(
            importedSource,
            declarationStart,
            declarationEnd - declarationStart,
            output,
            cursor
          );
          if (-1 < cursor) {} else {
            return new ImportedRangeCopy(-1, privatized, false);
          }
        }

        sourceCursor = declarationEnd;
      }

      declaration = next;
    }

    cursor = copyLinkedAscii(
      importedSource,
      sourceCursor,
      importedStarts[importedMember] - sourceCursor,
      output,
      cursor
    );
    return new ImportedRangeCopy(cursor, privatized, -1 < cursor);
  }

  // Planning and copying have separate token leases. Check that this scan
  // found the same module, extent and insertion site before copying bytes.
  private boolean matchesPlan(
    ImportView view,
    LinkPlan plan,
    borrow mut words starts,
    borrow mut words rootStarts
  ) {
    if (view.member == view.close) {
      return false;
    }

    ImportedQualification name = view.moduleName;
    if (name.start != plan.importedModuleStart) {
      return false;
    }

    if (name.length != plan.importedModuleLength) {
      return false;
    }

    if (name.count != plan.qualificationCount) {
      return false;
    }

    if (starts[view.first] != plan.importedStart) {
      return false;
    }

    if (starts[view.close] - starts[view.first] != plan.importedLength) {
      return false;
    }

    ClassPrelude prelude = view.prelude;
    if (view.rootCount < prelude.memberStart + 1) {
      return false;
    }

    if (rootStarts[prelude.constantStart] == plan.rootInsertion) {
      return true;
    }

    return rootStarts[prelude.constantEnd] == plan.rootInsertion;
  }

  // The root contributes three ranges. Insert the imported constants at
  // the planned position and the helpers just before the first root member.
  private long copyHelpers(
    ImportView view,
    LinkPlan plan,
    borrow utf8 imported,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow utf8 root,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    borrow mut bytes output
  ) {
    if (matchesPlan(view, plan, starts, rootStarts) == false) {
      return -1;
    }

    ImportedQualification name = view.moduleName;
    long count = view.rootCount;
    QualifiedRootWindow head = new QualifiedRootWindow(0, plan.rootInsertion, 0, count);
    long cursor = copyLinkedRootAscii(
      imported,
      name,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      head,
      output
    );
    if (cursor < 0) {
      return -1;
    }

    ClassPrelude prelude = view.prelude;
    ImportedRangeCopy constants = copyConstantRange(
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
      prelude.constantStart,
      prelude.constantEnd,
      plan,
      output,
      cursor
    );
    if (constants.valid == false) {
      return -1;
    }

    long rootMember = rootStarts[prelude.memberStart];
    QualifiedRootWindow middle = new QualifiedRootWindow(
      plan.rootInsertion,
      rootMember - plan.rootInsertion,
      constants.cursor,
      count
    );
    cursor = copyLinkedRootAscii(
      imported,
      name,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      middle,
      output
    );
    if (cursor < 0) {
      return -1;
    }

    long member = starts[view.member];
    ImportedRangeCopy helpers = copyImportedRange(
      imported,
      starts,
      lengths,
      view.close + 1,
      member,
      starts[view.close] - member,
      plan.privatizeExports,
      output,
      cursor
    );
    if (helpers.valid == false) {
      return -1;
    }

    if (constants.privatized + helpers.privatized != plan.exportedCount) {
      return -1;
    }

    QualifiedRootWindow tail = new QualifiedRootWindow(
      rootMember,
      bufferLength(root) - rootMember,
      helpers.cursor,
      count
    );
    cursor = copyLinkedRootAscii(
      imported,
      name,
      root,
      rootKinds,
      rootStarts,
      rootLengths,
      tail,
      output
    );
    if (cursor != plan.linkedLength) {
      return -1;
    }

    return cursor;
  }

  /// Writes one helper import with all constants before all executable members.
  public long writeCanonicalHelperImport(
    borrow utf8 importedSource,
    borrow utf8 rootSource,
    LinkPlan plan,
    borrow mut bytes output
  ) {
    if (plan.valid == false) {
      return -1;
    }

    if (plan.importedHelperCount < 1) {
      return -1;
    }

    if (bufferLength(output) != plan.linkedLength) {
      return -1;
    }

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
    long result = -1;
    match (window) {
      case ImportWindow.Invalid() {}
      case ImportWindow.Ready(ImportView view) {
        result = copyHelpers(
          view,
          plan,
          importedSource,
          importedKinds,
          importedStarts,
          importedLengths,
          rootSource,
          rootKinds,
          rootStarts,
          rootLengths,
          output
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
}
