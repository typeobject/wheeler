//! Resolves type names before the runner decides which tests to run.

module wheeler.runtime.testing.runners.test_source_type_bindings;

import wheeler.compiler.closure.source_nominal_names;
import wheeler.compiler.compiler_token_limits;
import wheeler.runtime.testing.runners.test_source_nominal_index;
import wheeler.runtime.testing.runners.test_source_plan;
import wheeler.runtime.testing.runners.test_source_type_references;

classical class TestSourceTypeBindings {
  private const long REFERENCE_ARENA_BYTES = MEMBER_TYPE_REFERENCE_ROWS * 8;
  private const long NAME_ARENA_BYTES = (SOURCE_TYPE_NAME_ROWS + SOURCE_TYPE_MODULE_ROWS) * 8;

  // Spaces and comments may separate the parts of a qualified name. Compare
  // the tokens in order so the spelling still matches the module header.
  private boolean sameQualifiedModule(
    borrow byteview input,
    long moduleStart,
    long moduleLength,
    long sourceStart,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long end
  ) {
    long token = first;
    long matched = 0;
    while (token < end) limit MAX_COMPILER_TOKENS {
      long offset = 0;
      while (offset < lengths[token]) limit MAX_TEST_SOURCE_BYTES {
        if (moduleLength < matched + 1) {
          return false;
        }

        if (
          input[moduleStart + matched] != input[sourceStart + starts[token] + offset]
        ) {
          return false;
        }

        matched += 1;
        offset += 1;
      }

      token += 1;
    }

    return matched == moduleLength;
  }

  private SourceNominalSelection candidateSelection(
    borrow byteview input,
    long start,
    long length,
    borrow mut words names,
    borrow mut words modules,
    long owner
  ) {
    return sourceNominalNameSelection(
      input,
      start,
      length,
      names,
      MAX_SOURCE_NOMINAL_NAMES,
      modules[2 * MAX_TYPE_SOURCE_MODULES + owner],
      modules[3 * MAX_TYPE_SOURCE_MODULES + owner],
      MAX_TEST_SOURCE_BYTES
    );
  }

  private boolean validReference(
    borrow byteview input,
    long sourceStart,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long end,
    boolean exported,
    borrow mut words names,
    borrow mut words modules,
    long sourceCount
  ) {
    long nameStart = sourceStart + starts[end - 1];
    long nameLength = lengths[end - 1];
    boolean qualified = first + 1 != end;

    // Visit the root and its imports in plan order. A local declaration
    // settles the lookup even if two earlier imports offered the same name.
    long matches = 0;
    long owner = 0;
    while (owner < sourceCount) limit MAX_TYPE_SOURCE_MODULES {
      long scope = modules[4 * MAX_TYPE_SOURCE_MODULES + owner];
      boolean eligible = 0 < scope;
      if (eligible) {
        if (qualified) {
          eligible = sameQualifiedModule(
            input,
            modules[owner],
            modules[MAX_TYPE_SOURCE_MODULES + owner],
            sourceStart,
            starts,
            lengths,
            first,
            end - 3
          );
        }
      }

      if (eligible) {
        SourceNominalSelection candidate = candidateSelection(
          input,
          nameStart,
          nameLength,
          names,
          modules,
          owner
        );
        if (candidate.count < 0) {
          return false;
        }

        if (candidate.count == 1) {
          boolean visible = names[3 * MAX_SOURCE_NOMINAL_NAMES + candidate.row] == 1;
          if (scope == 2) {
            if (exported) {
              return visible;
            }

            return true;
          }

          if (visible) {
            matches += 1;
          }
        }
      }

      owner += 1;
    }

    return matches == 1;
  }

  /// Check results, parameters, and fields before selection. Even an empty
  /// suite can expose a private type through a public method.
  public boolean validRootMemberTypes(
    borrow byteview input,
    long planStart,
    long planLength,
    long rootOrdinal,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long body
  ) {
    region referenceArena = new region(/* bytes= */ REFERENCE_ARENA_BYTES, /* allocations= */ 1);
    words references = allocate(referenceArena, MEMBER_TYPE_REFERENCE_ROWS);
    MemberTypeReferences plan = materializeMemberTypeReferences(
      source,
      kinds,
      starts,
      lengths,
      count,
      body + 4,
      references
    );

    boolean valid = plan.valid;
    boolean needsNames = 0 < plan.count;
    if (0 < plan.declarations) {
      needsNames = true;
    }

    if (valid) {
      if (needsNames) {
        region nameArena = new region(/* bytes= */ NAME_ARENA_BYTES, /* allocations= */ 2);
        words names = allocate(nameArena, SOURCE_TYPE_NAME_ROWS);
        words modules = allocate(nameArena, SOURCE_TYPE_MODULE_ROWS);

        valid = indexSourceNominalNames(
          input,
          planStart,
          planLength,
          rootOrdinal,
          source,
          kinds,
          starts,
          lengths,
          body,
          names,
          modules
        );

        long sourceStart = validatedSourceStart(input, planStart, planLength, rootOrdinal);
        long sourceCount = validatedSourceCount(input, planStart, planLength);
        long reference = 0;
        while (reference < plan.count) limit MAX_MEMBER_TYPE_REFERENCES {
          if (valid == false) {
            break;
          }

          valid = validReference(
            input,
            sourceStart,
            starts,
            lengths,
            references[reference],
            references[MAX_MEMBER_TYPE_REFERENCES + reference],
            references[2 * MAX_MEMBER_TYPE_REFERENCES + reference] == 1,
            names,
            modules,
            sourceCount
          );
          reference += 1;
        }

        drop(modules);
        drop(names);
        drop(nameArena);
      }
    }

    drop(references);
    drop(referenceArena);
    return valid;
  }
}
