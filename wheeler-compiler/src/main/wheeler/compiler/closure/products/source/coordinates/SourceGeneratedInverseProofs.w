//! Checks callable effects and coverage of generated inverses.

module wheeler.compiler.closure.source_generated_inverse_proofs;

import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.proof_rules;
import wheeler.compiler.source_member_modifiers;

classical class SourceGeneratedInverseProofs {
  private const long MAX_CALLABLES = 64;
  private const long NATIVE_WORD_BYTES = 8;
  private const long EMPTY_CONSTANT_ROWS = 1;
  private const long STAGED_WORDS = MAX_CALLABLES + EMPTY_CONSTANT_ROWS + SOURCE_PROOF_ROWS
    + SOURCE_PROOF_ORIGIN_ROWS;
  private const long STAGED_BYTES = STAGED_WORDS * NATIVE_WORD_BYTES + SOURCE_PROOF_NAMES;
  private const long EFFECT_BUFFERS = 1;
  private const long EMPTY_CONSTANT_BUFFERS = 1;
  private const long CLAIM_BUFFERS = 1;
  private const long ORIGIN_BUFFERS = 1;
  private const long NAME_BUFFERS = 1;
  private const long STAGED_ALLOCATIONS = EFFECT_BUFFERS + EMPTY_CONSTANT_BUFFERS + CLAIM_BUFFERS
    + ORIGIN_BUFFERS + NAME_BUFFERS;

  /// Reports one complete generated-inverse coverage table.
  public record SourceGeneratedInverseProofPlan(long proofCount, boolean valid) {}

  /// Counts the bodies that need an inverse. A theorem may describe an
  /// inverse, but only the declaration determines whether to generate one.
  public long countReversibleCallables(
    long entryCallable,
    long firstCallable,
    long callableCount,
    borrow mut words effects
  ) {
    // An empty library has no effects. The ordinal checks below still
    // require the missing-entry marker for its empty callable range.
    assert(-1 < firstCallable);
    assert(-1 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(-2 < entryCallable);
    assert(entryCallable < callableCount);
    assert(bufferLength(effects) == 4096);
    assert(callableCount < bufferLength(effects) - firstCallable + 1);

    long reversible = 0;
    long callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      long effect = effects[firstCallable + callable];
      if (callable == entryCallable) {
        if (effect != MEMBER_ENTRY) {
          return -1;
        }
      } else {
        if (reversibleMethod(effect)) {
          reversible += 1;
        } else {
          if (effect != 0) {
            return -1;
          }
        }
      }

      callable += 1;
    }

    return reversible;
  }

  /// Checks complete, unique inverse coverage without publishing or rebinding source claims.
  public boolean generatedInverseCoverageValid(
    long callableCount,
    long proofCount,
    borrow mut words rows
  ) {
    if (callableCount < 1) {
      return false;
    }

    if (MAX_CALLABLES < callableCount) {
      return false;
    }

    if (proofCount != callableCount) {
      return false;
    }

    assert(bufferLength(rows) == SOURCE_PROOF_ROWS);
    long proof = 0;
    while (proof < proofCount) limit MAX_SOURCE_PROOFS {
      if (rows[SOURCE_PROOF_RULE_ROW + proof] != PROOF_GENERATED_INVERSE) {
        return false;
      }

      if (rows[SOURCE_PROOF_ARGUMENT_ROW + proof] != -1) {
        return false;
      }

      long subject = rows[SOURCE_PROOF_SUBJECT_ROW + proof];
      if (subject < 0) {
        return false;
      }

      if (subject < callableCount) {} else {
        return false;
      }

      long earlier = 0;
      while (earlier < proof) limit MAX_SOURCE_PROOFS {
        if (rows[SOURCE_PROOF_SUBJECT_ROW + earlier] == subject) {
          return false;
        }

        earlier += 1;
      }

      proof += 1;
    }

    return true;
  }

  /// Requires exactly one inverse claim per callable for the homogeneous reversible emitter.
  /// The general source product owner also admits repeated subjects and static step claims.
  public SourceGeneratedInverseProofPlan materializeSourceGeneratedInverseProofs(
    borrow utf8 source,
    long callableCount,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow mut bytes proofNames,
    borrow mut words proofs
  ) {
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(proofNames) == SOURCE_PROOF_NAMES);
    assert(bufferLength(proofs) == SOURCE_PROOF_ROWS);
    region scratch = new region(/* bytes= */ STAGED_BYTES, /* allocations= */ STAGED_ALLOCATIONS);
    words effects = allocate(scratch, MAX_CALLABLES);
    words constants = allocate(scratch, EMPTY_CONSTANT_ROWS);
    words rows = allocate(scratch, SOURCE_PROOF_ROWS);
    words origins = allocate(scratch, SOURCE_PROOF_ORIGIN_ROWS);
    bytes names = allocateBytes(scratch, SOURCE_PROOF_NAMES);
    long callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      set(effects, callable, MEMBER_REV);
      callable += 1;
    }

    SourceClassicalProofPlan plan = materializeSourceClassicalProofs(
      source,
      callableCount,
      effects,
      strings,
      stringBytes,
      stringCount,
      stringStarts,
      stringLengths,
      functionNameIds,
      /* constantNames= */ strings,
      constants,
      names,
      rows,
      origins
    );
    boolean valid = plan.valid;
    if (generatedInverseCoverageValid(callableCount, plan.proofCount, rows) == false) {
      valid = false;
    }

    long proofCount = 0;
    if (valid) {
      proofCount = plan.proofCount;
    }

    SourceGeneratedInverseProofPlan result = new SourceGeneratedInverseProofPlan(
      proofCount,
      valid
    );
    if (valid) {
      long proof = 0;
      while (proof < proofCount) limit MAX_SOURCE_PROOFS {
        long column = 0;
        while (column < SOURCE_PROOF_COLUMNS) limit SOURCE_PROOF_COLUMNS {
          long cell = column * MAX_SOURCE_PROOFS + proof;
          set(proofs, cell, rows[cell]);
          column += 1;
        }

        proof += 1;
      }

      long copied = 0;
      while (copied < plan.nameBytes) limit SOURCE_PROOF_NAMES {
        setByte(proofNames, copied, names[copied]);
        copied += 1;
      }
    }

    drop(names);
    drop(origins);
    drop(rows);
    drop(constants);
    drop(effects);
    drop(scratch);
    return result;
  }
}
