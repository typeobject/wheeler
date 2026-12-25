//! Builds the list of type names visible to a test module.

module wheeler.runtime.testing.runners.test_source_nominal_index;

import wheeler.compiler.closure.source_nominal_names;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;
import wheeler.runtime.testing.runners.test_source_plan;

classical class TestSourceNominalIndex {
  /// A source plan can name up to 64 modules.
  public const long MAX_TYPE_SOURCE_MODULES = 64;
  /// Each module has a name, a range of visible types, and a scope.
  public const long SOURCE_TYPE_MODULE_ROWS = MAX_TYPE_SOURCE_MODULES * 5;
  /// Each type has a kind, a name range, and a visibility flag.
  public const long SOURCE_TYPE_NAME_ROWS = MAX_SOURCE_NOMINAL_NAMES * 4;

  private const long INDEX_ARENA_BYTES = 3 * MAX_COMPILER_TOKENS * 8 + 16 + MAX_TEST_SOURCE_BYTES;

  private long nominalKind(long token) {
    if (token == TOKEN_RECORD) {
      return 1;
    }

    if (token == TOKEN_VARIANT) {
      return 4;
    }

    if (token == TOKEN_ENUM) {
      return 4;
    }

    return 0;
  }

  // A private declaration can collide with a public one in the same module.
  // Index both here. Lookup applies visibility only after we know the names
  // are unique. Offsets point into the plan so we can drop the source copy.
  private long indexModuleTypes(
    borrow byteview input,
    long sourceStart,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long firstMember,
    borrow mut words names,
    long first
  ) {
    long used = first;
    long cursor = firstMember;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        if (cursor + 1 == count) {
          return used;
        }

        return -1;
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
        return -1;
      }

      long kind = nominalKind(member.kind);
      if (0 < kind) {
        if (used == MAX_SOURCE_NOMINAL_NAMES) {
          return -1;
        }

        long start = sourceStart + starts[member.nameToken];
        long length = lengths[member.nameToken];
        SourceNominalSelection prior = sourceNominalNameSelection(
          input,
          start,
          length,
          names,
          MAX_SOURCE_NOMINAL_NAMES,
          first,
          used - first,
          MAX_TEST_SOURCE_BYTES
        );
        if (prior.count != 0) {
          return -1;
        }

        MemberModifiers visibility = sourceVisibilityModifiers(
          source,
          starts,
          lengths,
          cursor,
          count
        );
        long exported = 0;
        if (visibility.exported) {
          exported = 1;
        }

        set(names, used, kind);
        set(names, MAX_SOURCE_NOMINAL_NAMES + used, start);
        set(names, 2 * MAX_SOURCE_NOMINAL_NAMES + used, length);
        set(names, 3 * MAX_SOURCE_NOMINAL_NAMES + used, exported);
        used += 1;
      }

      cursor = member.nextToken;
    }

    return -1;
  }

  /// The root can see its own types and the public types of direct imports.
  /// Mark those scopes as 2 and 1. A zero keeps transitive imports out of
  /// name lookup even when a reference spells out the full module name.
  public boolean indexSourceNominalNames(
    borrow byteview input,
    long planStart,
    long planLength,
    long rootOrdinal,
    borrow utf8 rootSource,
    borrow mut words rootKinds,
    borrow mut words rootStarts,
    borrow mut words rootLengths,
    long rootBody,
    borrow mut words names,
    borrow mut words modules
  ) {
    assert(bufferLength(names) == SOURCE_TYPE_NAME_ROWS);
    assert(bufferLength(modules) == SOURCE_TYPE_MODULE_ROWS);
    long sourceCount = validatedSourceCount(input, planStart, planLength);
    assert(-1 < rootOrdinal);
    assert(rootOrdinal < sourceCount);
    assert(sourceCount < MAX_TYPE_SOURCE_MODULES + 1);

    region arena = new region(/* bytes= */ INDEX_ARENA_BYTES, /* allocations= */ 5);
    words kinds = allocate(arena, MAX_COMPILER_TOKENS);
    words starts = allocate(arena, MAX_COMPILER_TOKENS);
    words lengths = allocate(arena, MAX_COMPILER_TOKENS);
    words moduleRange = allocate(arena, 2);

    long ordinal = 0;
    long used = 0;
    boolean valid = true;
    while (ordinal < sourceCount) limit MAX_TYPE_SOURCE_MODULES {
      long sourceStart = validatedSourceStart(input, planStart, planLength, ordinal);
      long sourceLength = validatedSourceLength(input, planStart, planLength, ordinal);
      bytes sourceBytes = allocateBytes(arena, sourceLength);
      copyValidatedSource(input, planStart, planLength, ordinal, sourceBytes);
      utf8 source = freezeUtf8(sourceBytes);

      long count = scanSemanticTokens(source, kinds, starts, lengths);
      long body = moduleBodyStart(source, kinds, starts, lengths, moduleRange, count);
      valid = 0 < body;
      if (valid) {
        valid = classPrefixValid(source, kinds, starts, lengths, body, count);
      }

      long scope = 0;
      if (valid) {
        if (ordinal == rootOrdinal) {
          scope = 2;
        } else {
          HeaderDependency dependency = indexedModuleDependency(
            rootSource,
            rootKinds,
            rootStarts,
            rootLengths,
            rootBody,
            source,
            moduleRange[0],
            moduleRange[1]
          );
          valid = dependency.valid;
          if (dependency.importsCandidate) {
            scope = 1;
          }
        }
      }

      long first = used;
      if (0 < scope) {
        used = indexModuleTypes(
          input,
          sourceStart,
          source,
          kinds,
          starts,
          lengths,
          count,
          body + 4,
          names,
          first
        );
      }

      drop(source);
      if (used < 0) {
        valid = false;
      }

      if (valid == false) {
        break;
      }

      set(modules, ordinal, sourceStart + moduleRange[0]);
      set(modules, MAX_TYPE_SOURCE_MODULES + ordinal, moduleRange[1]);
      set(modules, 2 * MAX_TYPE_SOURCE_MODULES + ordinal, first);
      set(modules, 3 * MAX_TYPE_SOURCE_MODULES + ordinal, used - first);
      set(modules, 4 * MAX_TYPE_SOURCE_MODULES + ordinal, scope);
      ordinal += 1;
    }

    drop(moduleRange);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(arena);
    return valid;
  }
}
