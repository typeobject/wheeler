//! Binds source claims independently of each callable's inverse requirement.

module wheeler.compiler.closure.source_classical_coverage;

import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_generated_inverse_proofs;

classical class SourceClassicalCoverage {
  private const long MAX_CALLABLES = 64;
  private const long WORD_BYTES = 8;
  private const long EFFECT_COLUMNS = 1;
  private const long STAGED_WORDS = MAX_CALLABLES * EFFECT_COLUMNS + SOURCE_PROOF_ORIGIN_ROWS;
  private const long STAGED_BYTES = STAGED_WORDS * WORD_BYTES;

  /// Sizes source-local copied names and the shared five-column claim table.
  public const long SOURCE_CLASSICAL_ARENA_BYTES = SOURCE_PROOF_NAMES + SOURCE_PROOF_ROWS
    * WORD_BYTES;
  /// Counts the copied-name buffer and claim table.
  public const long SOURCE_CLASSICAL_ALLOCATIONS = 2;

  /// Reports bound claims and the distinct generated-inverse callable count.
  public record SourceClassicalCoveragePlan(
    long reversibleCallableCount,
    long proofCount,
    boolean valid
  ) {}

  /// Binds claims against the complete source and scoped constants.
  /// Claim-free ordinary modules reuse empty private scratch without new owned buffers.
  /// Effects: clears selected private scratch and publishes only a complete claim batch.
  public SourceClassicalCoveragePlan materializeSourceClassicalCoverage(
    long entryCallable,
    borrow utf8 source,
    long firstCallable,
    long callableCount,
    borrow mut words callableEffects,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words scratchKinds,
    borrow mut words scratchStarts,
    borrow mut words scratchLengths,
    borrow mut words scratchModule,
    borrow mut bytes proofNames,
    borrow mut words proofs
  ) {
    long reversible = countReversibleCallables(
      entryCallable,
      firstCallable,
      callableCount,
      callableEffects
    );
    if (reversible < 0) {
      return new SourceClassicalCoveragePlan(0, 0, false);
    }

    assert(bufferLength(proofNames) == SOURCE_PROOF_NAMES);
    assert(bufferLength(proofs) == SOURCE_PROOF_ROWS);
    if (reversible == 0) {
      if (
        sourceClassicalClaimsAbsent(
          source,
          scratchKinds,
          scratchStarts,
          scratchLengths,
          scratchModule
        )
      ) {
        return new SourceClassicalCoveragePlan(0, 0, true);
      }
    }

    // The binder publishes atomically. Its subject rows use local IDs, so
    // project the same slice of the closure effect table before binding.
    region local = new region(/* bytes= */ STAGED_BYTES, /* allocations= */ 2);
    words effects = allocate(local, MAX_CALLABLES);
    words origins = allocate(local, SOURCE_PROOF_ORIGIN_ROWS);
    long selected = 0;
    while (selected < callableCount) limit MAX_CALLABLES {
      set(effects, selected, callableEffects[firstCallable + selected]);
      selected += 1;
    }

    SourceClassicalProofPlan bound = materializeSourceClassicalProofs(
      source,
      callableCount,
      effects,
      strings,
      stringBytes,
      stringCount,
      stringStarts,
      stringLengths,
      functionNameIds,
      constantNames,
      constants,
      proofNames,
      proofs,
      origins
    );

    drop(origins);
    drop(effects);
    drop(local);
    return new SourceClassicalCoveragePlan(reversible, bound.proofCount, bound.valid);
  }
}
