//! Finds the method to run and the other entries to blank out.

module wheeler.runtime.testing.runners.test_entry_projection;

import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_identifier_ranges;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.runtime.testing.runners.test_source_plan;
import wheeler.runtime.testing.runners.test_source_type_bindings;
import wheeler.runtime.testing.test_limits;

classical class TestEntryProjection {
  // Hold one source, three token columns, and the module name range.
  private const long PROJECTION_BYTES = MAX_TEST_SOURCE_BYTES + 3 * MAX_COMPILER_TOKENS * 8 + 16;

  /// Reserve a row for the old entry even when all 255 tests are present.
  public const long MAX_ENTRY_PROJECTION_RANGES = MAX_TEST_CASES + 1;
  /// Sizes the declaration-start and declaration-end columns.
  public const long ENTRY_PROJECTION_ROWS = MAX_ENTRY_PROJECTION_RANGES * 2;

  /// Carries a selected header, optional scalar parameter, and complete peer ranges.
  public record EntryProjection(
    long start,
    long body,
    long parameterStart,
    long parameterLength,
    long kind,
    long rangeCount,
    boolean valid
  ) {}

  private EntryProjection invalidProjection() {
    return new EntryProjection(0, 0, 0, 0, 0, 0, false);
  }

  /// Find the selected method by its declaration. A helper or a local variable
  /// can have a name like test or entry, so a search for those words alone
  /// could erase part of the method we want to run.
  public EntryProjection materializeTestEntryProjection(
    borrow byteview input,
    long planStart,
    long planLength,
    long rootOrdinal,
    borrow byteview selectedName,
    long selectedNameStart,
    long selectedNameLength,
    borrow mut words ranges
  ) {
    if (bufferLength(ranges) != ENTRY_PROJECTION_ROWS) {
      return invalidProjection();
    }

    if (selectedNameStart < 0) {
      return invalidProjection();
    }

    if (selectedNameLength < 1) {
      return invalidProjection();
    }

    if (255 < selectedNameLength) {
      return invalidProjection();
    }

    if (bufferLength(selectedName) - selectedNameLength < selectedNameStart) {
      return invalidProjection();
    }

    long sourceLength = validatedSourceLength(input, planStart, planLength, rootOrdinal);
    region arena = new region(/* bytes= */ PROJECTION_BYTES, /* allocations= */ 5);
    bytes sourceBytes = allocateBytes(arena, sourceLength);
    copyValidatedSource(input, planStart, planLength, rootOrdinal, sourceBytes);
    utf8 source = freezeUtf8(sourceBytes);

    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words starts = allocate(arena, MAX_COMPILER_TOKENS);
    words lengths = allocate(arena, MAX_COMPILER_TOKENS);
    words moduleRange = allocate(arena, 2);

    long count = scanSemanticTokens(source, kinds, starts, lengths);
    long body = moduleBodyStart(source, kinds, starts, lengths, moduleRange, count);
    boolean valid = -1 < body;
    if (valid) {
      valid = classPrefixValid(source, kinds, starts, lengths, body, count);
    }

    if (valid) {
      valid = validRootMemberTypes(
        input,
        planStart,
        planLength,
        rootOrdinal,
        source,
        kinds,
        starts,
        lengths,
        count,
        body
      );
    }

    EntryProjection projection = invalidProjection();
    if (valid) {
      projection = projectMembers(
        source,
        kinds,
        starts,
        lengths,
        count,
        body + 4,
        selectedName,
        selectedNameStart,
        selectedNameLength,
        ranges
      );
    }

    drop(moduleRange);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(source);
    drop(arena);
    return projection;
  }

  // Each scalar row becomes a local at the start of main. The member parser
  // has checked the parameter types. Here we need just the parameter name
  // and the kind of literal to write beside it.
  private EntryProjection selectedHeader(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    SourceMemberFront member
  ) {
    long start = starts[first];
    long body = starts[member.bodyOpen] + 1;
    if (member.parameterClose == member.nameToken + 2) {
      return new EntryProjection(start, body, 0, 0, 1, 0, true);
    }

    if (member.parameterClose != member.nameToken + 4) {
      return invalidProjection();
    }

    long name = member.nameToken + 3;
    if (255 < lengths[name]) {
      return invalidProjection();
    }

    long kind = 2;
    if (sourceTokenCode(source, starts, lengths, name - 1) == TOKEN_BOOLEAN) {
      kind = 3;
    }

    return new EntryProjection(start, body, starts[name], lengths[name], kind, 0, true);
  }

  // The table includes the selected test. Its header will become main.
  // The other tests and the old entry will turn into spaces of equal width.
  private EntryProjection projectMembers(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long firstMember,
    borrow byteview selectedName,
    long selectedNameStart,
    long selectedNameLength,
    borrow mut words ranges
  ) {
    EntryProjection selected = invalidProjection();
    long rangeCount = 0;
    long entries = 0;
    long tests = 0;
    long cursor = firstMember;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        break;
      }

      SourceMemberFront member = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (member.valid == false) {
        return invalidProjection();
      }

      long first = cursor;
      cursor = member.nextToken;
      if (member.effects == MEMBER_ENTRY) {
        entries += 1;
        if (1 < entries) {
          return invalidProjection();
        }
      } else {
        if (member.effects != MEMBER_TEST) {
          continue;
        }

        tests += 1;
        if (MAX_TEST_CASES < tests) {
          return invalidProjection();
        }

        if (
          matchesSourceIdentifier(
            source,
            starts[member.nameToken],
            lengths[member.nameToken],
            selectedName,
            selectedNameStart,
            selectedNameLength
          )
        ) {
          if (selected.valid) {
            return invalidProjection();
          }

          selected = selectedHeader(source, starts, lengths, first, member);
          if (selected.valid == false) {
            return invalidProjection();
          }
        }
      }

      set(ranges, rangeCount, starts[first]);
      long close = cursor - 1;
      set(ranges, MAX_ENTRY_PROJECTION_RANGES + rangeCount, starts[close] + lengths[close]);
      rangeCount += 1;
    }

    if (cursor + 1 != count) {
      return invalidProjection();
    }

    if (selected.valid == false) {
      return invalidProjection();
    }

    return new EntryProjection(
      selected.start,
      selected.body,
      selected.parameterStart,
      selected.parameterLength,
      selected.kind,
      rangeCount,
      true
    );
  }
}
