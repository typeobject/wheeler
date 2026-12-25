//! Resolves primitive and source-local nominal callable types.

module wheeler.compiler.closure.source_callable_type_products;

import wheeler.compiler.closure.callable_type_products;
import wheeler.compiler.closure.source_nominal_names;
import wheeler.compiler.type_codes;

classical class SourceCallableTypeProducts {
  private const long AGGREGATE_ROWS = 832;
  private const long MAX_AGGREGATES = 64;
  private const long MAX_CALLABLES = 4096;
  private const long MAX_PARAMETERS = 16384;

  /// The caller can use both type tables once valid is true.
  public record SourceCallableTypeProductPlan(
    long callableCount,
    long parameterCount,
    boolean valid
  ) {}

  private long sourceCallableType(
    borrow byteview source,
    long start,
    long length,
    long aggregateCount,
    borrow mut words aggregateRows
  ) {
    if (start < 0) {
      return -1;
    }

    if (length < 1) {
      return -1;
    }

    if (bufferLength(source) - start < length) {
      return -1;
    }

    long primitive = sourcePrimitiveType(source, start, length);
    if (-1 < primitive) {
      return primitive;
    }

    SourceNominalSelection selected = sourceNominalNameSelection(
      source,
      start,
      length,
      aggregateRows,
      MAX_AGGREGATES,
      0,
      aggregateCount,
      256
    );
    if (selected.count != 1) {
      return -1;
    }

    // Declarations share one table in source order. Bytecode numbers records
    // and variants separately, so only earlier rows of this kind count.
    long kind = aggregateRows[selected.row];
    long ordinal = 0;
    long aggregate = 0;
    while (aggregate < selected.row) limit MAX_AGGREGATES {
      if (aggregateRows[aggregate] == kind) {
        ordinal += 1;
      }

      aggregate += 1;
    }

    if (kind == 1) {
      return TYPE_RECORD + ordinal;
    }

    return TYPE_VARIANT + ordinal;
  }

  /// Resolve each signature as a unit. A bad parameter in the last function
  /// must leave even the first result in the caller's table untouched.
  public SourceCallableTypeProductPlan materializeSourceCallableTypes(
    borrow byteview source,
    long aggregateCount,
    borrow mut words aggregateRows,
    long callableCount,
    long parameterCount,
    borrow mut words resultTypeStarts,
    borrow mut words resultTypeLengths,
    borrow mut words firstParameters,
    borrow mut words parameterCounts,
    borrow mut words parameterTypeStarts,
    borrow mut words parameterTypeLengths,
    borrow mut words parameterModes,
    borrow mut words resultTypes,
    borrow mut words parameterTypes
  ) {
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(bufferLength(aggregateRows) == AGGREGATE_ROWS);
    assert(-1 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(-1 < parameterCount);
    assert(parameterCount < MAX_PARAMETERS + 1);
    assert(bufferLength(resultTypeStarts) == MAX_CALLABLES);
    assert(bufferLength(resultTypeLengths) == MAX_CALLABLES);
    assert(bufferLength(firstParameters) == MAX_CALLABLES);
    assert(bufferLength(parameterCounts) == MAX_CALLABLES);
    assert(bufferLength(parameterTypeStarts) == MAX_PARAMETERS);
    assert(bufferLength(parameterTypeLengths) == MAX_PARAMETERS);
    assert(bufferLength(parameterModes) == MAX_PARAMETERS);
    assert(bufferLength(resultTypes) == MAX_CALLABLES);
    assert(bufferLength(parameterTypes) == MAX_PARAMETERS);

    region staging = new region(/* bytes= */ 163840, /* allocations= */ 2);
    words stagedResults = allocate(staging, MAX_CALLABLES);
    words stagedParameters = allocate(staging, MAX_PARAMETERS);

    boolean valid = true;
    long callable = 0;
    while (callable < callableCount) limit MAX_CALLABLES {
      long firstParameter = firstParameters[callable];
      long ownedParameters = parameterCounts[callable];
      if (firstParameter < 0) {
        valid = false;
        break;
      }

      if (ownedParameters < 0) {
        valid = false;
        break;
      }

      if (parameterCount - firstParameter < ownedParameters) {
        valid = false;
        break;
      }

      long type = sourceCallableType(
        source,
        resultTypeStarts[callable],
        resultTypeLengths[callable],
        aggregateCount,
        aggregateRows
      );
      if (type < 0) {
        valid = false;
        break;
      }

      set(stagedResults, callable, type);
      callable += 1;
    }

    // Type zero means void. A function may return it. Every parameter needs
    // a value, so the parameter pass accepts only positive type IDs.
    long parameter = 0;
    while (parameter < parameterCount) limit MAX_PARAMETERS {
      if (valid == false) {
        break;
      }

      long mode = parameterModes[parameter];
      if (mode < 0) {
        valid = false;
        break;
      }

      if (2 < mode) {
        valid = false;
        break;
      }

      long parameterType = sourceCallableType(
        source,
        parameterTypeStarts[parameter],
        parameterTypeLengths[parameter],
        aggregateCount,
        aggregateRows
      );
      if (parameterType < 1) {
        valid = false;
        break;
      }

      set(stagedParameters, parameter, parameterType);
      parameter += 1;
    }

    // Construct the report before the first copy so an allocation failure
    // cannot leave the caller with half a set of signatures.
    SourceCallableTypeProductPlan plan = new SourceCallableTypeProductPlan(
      callableCount,
      parameterCount,
      valid
    );
    if (valid) {
      callable = 0;
      while (callable < callableCount) limit MAX_CALLABLES {
        set(resultTypes, callable, stagedResults[callable]);
        callable += 1;
      }

      parameter = 0;
      while (parameter < parameterCount) limit MAX_PARAMETERS {
        set(parameterTypes, parameter, stagedParameters[parameter]);
        parameter += 1;
      }
    }

    drop(stagedParameters);
    drop(stagedResults);
    drop(staging);
    return plan;
  }
}
