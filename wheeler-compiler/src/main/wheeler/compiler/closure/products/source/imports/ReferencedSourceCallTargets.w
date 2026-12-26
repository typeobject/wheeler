//! Compacts called imports after the local target prefix.

module wheeler.compiler.closure.referenced_source_call_targets;

import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_target_table;

classical class ReferencedSourceCallTargets {
  private const long CALLS = SOURCE_CALL_COUNT_LIMIT;
  private const long TARGETS = 4096;
  private const long PARAMETERS = 16384;
  private const long IDENTITY = 32;
  private const long MAP_BYTES = TARGETS * 8;

  /// Reports the remapped target and parameter extents.
  public record ReferencedSourceCallTargetPlan(
    long targetCount,
    long importedCount,
    long parameterCount,
    boolean valid
  ) {}

  // Validate all call rows before using a target as an index. Multiple
  // calls to the same import must select a single descriptor.
  private boolean select(
    long targets,
    long count,
    borrow mut words calls,
    borrow mut words arities,
    borrow mut words map
  ) {
    long call = 0;
    while (call < count) limit CALLS {
      long target = calls[3 * CALLS + call];
      if (target < 0) {
        return false;
      }

      if (targets - 1 < target) {
        return false;
      }

      if (calls[2 * CALLS + call] != arities[target]) {
        return false;
      }

      if (targetNameValid(calls[call], calls[CALLS + call], 32768) == false) {
        return false;
      }

      set(map, target, 1);
      call += 1;
    }

    return true;
  }

  private ReferencedSourceCallTargetPlan planTargets(
    long locals,
    long imports,
    long count,
    borrow mut words calls,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words types,
    borrow mut words results,
    borrow mut words effects,
    borrow mut words map
  ) {
    ReferencedSourceCallTargetPlan invalid = new ReferencedSourceCallTargetPlan(0, 0, 0, false);
    if (select(locals + imports, count, calls, arities, map) == false) {
      return invalid;
    }

    // Visit the source table once in semantic order. A one-based index
    // leaves zero available for an import that no call mentions.
    long targets = 0;
    long parameters = 0;
    long row = 0;
    while (row < locals + imports) limit TARGETS {
      if (row < locals) {
        set(map, row, 1);
      }

      if (map[row] != 0) {
        long start = first[row];
        long arity = arities[row];
        if (
          targetSignatureValid(results[row], effects[row], start, arity, parameters, types) == false
        ) {
          return invalid;
        }

        parameters += arity;
        targets += 1;
        set(map, row, targets);
      }

      row += 1;
    }

    return new ReferencedSourceCallTargetPlan(targets, targets - locals, parameters, true);
  }

  private void publish(
    long targets,
    long count,
    borrow mut words map,
    borrow mut words calls,
    borrow mut words first,
    borrow mut words arities,
    borrow mut words types,
    borrow mut words results,
    borrow mut words effects,
    borrow byteview identities,
    borrow mut words outputCalls,
    borrow mut words outputFirst,
    borrow mut words outputCounts,
    borrow mut words outputTypes,
    borrow mut words outputResults,
    borrow mut words outputEffects,
    borrow mut bytes outputIdentities
  ) {
    long cursor = 0;
    long row = 0;
    while (row < targets) limit TARGETS {
      long target = map[row] - 1;
      if (-1 < target) {
        long arity = arities[row];
        set(outputFirst, target, cursor);
        set(outputCounts, target, arity);
        set(outputResults, target, results[row]);
        set(outputEffects, target, effects[row]);
        copyTargetTypes(types, first[row], arity, outputTypes, cursor);
        copyTargetBytes(
          identities,
          row * IDENTITY,
          IDENTITY,
          outputIdentities,
          target * IDENTITY
        );
        cursor += arity;
      }

      row += 1;
    }

    long call = 0;
    while (call < count) limit CALLS {
      long targetRow = 3 * CALLS + call;
      set(outputCalls, call, calls[call]);
      set(outputCalls, CALLS + call, calls[CALLS + call]);
      set(outputCalls, 2 * CALLS + call, calls[2 * CALLS + call]);
      set(outputCalls, targetRow, map[calls[targetRow]] - 1);
      call += 1;
    }
  }

  /// Publish only after every call and every selected signature fits.
  public ReferencedSourceCallTargetPlan materializeReferencedSourceCallTargets(
    long localCount,
    long importedCount,
    long callCount,
    borrow mut words sourceCalls,
    borrow mut words sourceParameterStarts,
    borrow mut words sourceParameterCounts,
    borrow mut words sourceParameterTypes,
    borrow mut words sourceResultTypes,
    borrow mut words sourceEffects,
    borrow byteview sourceIdentities,
    borrow mut words targetCalls,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words targetResultTypes,
    borrow mut words targetEffects,
    borrow mut bytes targetIdentities
  ) {
    assert(-1 < localCount);
    assert(localCount < 65);
    assert(-1 < importedCount);
    assert(importedCount < TARGETS - localCount + 1);
    assert(-1 < callCount);
    assert(callCount < CALLS + 1);
    assert(bufferLength(sourceCalls) == 4 * CALLS);
    assert(bufferLength(sourceParameterStarts) == TARGETS);
    assert(bufferLength(sourceParameterCounts) == TARGETS);
    assert(bufferLength(sourceParameterTypes) == PARAMETERS);
    assert(bufferLength(sourceResultTypes) == TARGETS);
    assert(bufferLength(sourceEffects) == TARGETS);
    assert(bufferLength(sourceIdentities) == TARGETS * IDENTITY);
    assert(bufferLength(targetCalls) == 4 * CALLS);
    assert(bufferLength(targetParameterStarts) == TARGETS);
    assert(bufferLength(targetParameterCounts) == TARGETS);
    assert(bufferLength(targetParameterTypes) == PARAMETERS);
    assert(bufferLength(targetResultTypes) == TARGETS);
    assert(bufferLength(targetEffects) == TARGETS);
    assert(bufferLength(targetIdentities) == TARGETS * IDENTITY);

    region arena = new region(/* bytes= */ MAP_BYTES, /* allocations= */ 1);
    words map = allocate(arena, TARGETS);
    ReferencedSourceCallTargetPlan plan = planTargets(
      localCount,
      importedCount,
      callCount,
      sourceCalls,
      sourceParameterStarts,
      sourceParameterCounts,
      sourceParameterTypes,
      sourceResultTypes,
      sourceEffects,
      map
    );
    if (plan.valid) {
      publish(
        localCount + importedCount,
        callCount,
        map,
        sourceCalls,
        sourceParameterStarts,
        sourceParameterCounts,
        sourceParameterTypes,
        sourceResultTypes,
        sourceEffects,
        sourceIdentities,
        targetCalls,
        targetParameterStarts,
        targetParameterCounts,
        targetParameterTypes,
        targetResultTypes,
        targetEffects,
        targetIdentities
      );
    }

    drop(map);
    drop(arena);
    return plan;
  }
}
