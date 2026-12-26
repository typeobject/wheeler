//! Freezes primitive callable types before dependency source is released.

module wheeler.compiler.closure.callable_type_products;

classical class CallableTypeProducts {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_PARAMETERS = 16384;
  private const long TYPE_BYTES = (MAX_CALLABLES + MAX_PARAMETERS) * 8;

  /// Reports whether every source range became a source-independent type code.
  public record CallableTypeProductPlan(long callableCount, long parameterCount, boolean valid) {}

  /// Reports the number of callables with complete primitive signature products.
  public record AvailablePrimitiveCallableTypePlan(long callableCount, long validCount) {}

  private boolean matches4(borrow byteview source, long start, long a, long b, long c, long d) {
    if (source[start] != a) {
      return false;
    }

    if (source[start + 1] != b) {
      return false;
    }

    if (source[start + 2] != c) {
      return false;
    }

    return source[start + 3] == d;
  }

  private boolean matches5(
    borrow byteview source,
    long start,
    long a,
    long b,
    long c,
    long d,
    long e
  ) {
    if (matches4(source, start, a, b, c, d) == false) {
      return false;
    }

    return source[start + 4] == e;
  }

  private boolean matches6(
    borrow byteview source,
    long start,
    long a,
    long b,
    long c,
    long d,
    long e,
    long f
  ) {
    if (matches5(source, start, a, b, c, d, e) == false) {
      return false;
    }

    return source[start + 5] == f;
  }

  private boolean matches7(
    borrow byteview source,
    long start,
    long a,
    long b,
    long c,
    long d,
    long e,
    long f,
    long g
  ) {
    if (matches6(source, start, a, b, c, d, e, f) == false) {
      return false;
    }

    return source[start + 6] == g;
  }

  private boolean matches8(
    borrow byteview source,
    long start,
    long a,
    long b,
    long c,
    long d,
    long e,
    long f,
    long g,
    long h
  ) {
    if (matches7(source, start, a, b, c, d, e, f, g) == false) {
      return false;
    }

    return source[start + 7] == h;
  }

  private boolean window(long start, long length, long size) {
    if (start < 0) {
      return false;
    }

    if (length < 0) {
      return false;
    }

    return length < size - start + 1;
  }

  // A name always occupies at least one byte. A parameter run can be empty.
  private boolean name(long start, long length, long size) {
    if (length == 0) {
      return false;
    }

    return window(start, length, size);
  }

  private long primitive(borrow byteview source, long start, long length) {
    if (length == 4) {
      if (matches4(source, start, 118, 111, 105, 100)) {
        return 0;
      }

      if (matches4(source, start, 108, 111, 110, 103)) {
        return 1;
      }

      if (matches4(source, start, 117, 116, 102, 56)) {
        return 7;
      }

      if (matches4(source, start, 68, 111, 110, 101)) {
        return 14;
      }
    }

    if (length == 5) {
      if (matches5(source, start, 119, 111, 114, 100, 115)) {
        return 4;
      }

      if (matches5(source, start, 98, 121, 116, 101, 115)) {
        return 5;
      }
    }

    if (length == 6) {
      if (matches6(source, start, 114, 101, 103, 105, 111, 110)) {
        return 3;
      }
    }

    if (length == 7) {
      if (matches7(source, start, 98, 111, 111, 108, 101, 97, 110)) {
        return 2;
      }

      if (matches7(source, start, 108, 111, 110, 103, 109, 97, 112)) {
        return 6;
      }
    }

    if (length == 8) {
      if (matches8(source, start, 98, 121, 116, 101, 118, 105, 101, 119)) {
        return 13;
      }
    }

    return -1;
  }

  /// Returns the primitive type code or -1 for an unknown or out-of-range spelling.
  public long sourcePrimitiveType(borrow byteview source, long start, long length) {
    if (name(start, length, bufferLength(source)) == false) {
      return -1;
    }

    return primitive(source, start, length);
  }

  private void checkColumns(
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
  }

  // A negative count means the input columns are malformed. A valid name
  // may still refer to a nominal type. Keep that distinction until the
  // caller chooses between publishing complete peers and requiring all rows.
  private long stageParameters(
    borrow byteview source,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words modes,
    borrow mut words types
  ) {
    long complete = 0;
    long row = 0;
    while (row < count) limit MAX_PARAMETERS {
      long start = starts[row];
      long length = lengths[row];
      if (name(start, length, bufferLength(source)) == false) {
        return -1;
      }

      if (modes[row] < 0) {
        return -1;
      }

      if (2 < modes[row]) {
        return -1;
      }

      long type = primitive(source, start, length);
      set(types, row, type);
      if (0 < type) {
        complete += 1;
      }

      row += 1;
    }

    return complete;
  }

  private long stageResults(
    borrow byteview source,
    long count,
    long parameterCount,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words parameters,
    borrow mut words results
  ) {
    long complete = 0;
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      long start = starts[row];
      long length = lengths[row];
      if (name(start, length, bufferLength(source)) == false) {
        return -1;
      }

      long parameter = first[row];
      long arity = counts[row];
      if (window(parameter, arity, parameterCount) == false) {
        return -1;
      }

      // Zero denotes a valid void result. A parameter must have a positive
      // type code. Mark the whole signature unavailable if any one fails.
      long result = primitive(source, start, length);
      long end = parameter + arity;
      while (parameter < end) limit MAX_PARAMETERS {
        if (parameters[parameter] < 1) {
          result = -1;
          break;
        }

        parameter += 1;
      }

      set(results, row, result);
      if (-1 < result) {
        complete += 1;
      }

      row += 1;
    }

    return complete;
  }

  private void publish(long start, long count, borrow mut words types, borrow mut words output) {
    long end = start + count;
    long row = start;
    while (row < end) limit MAX_PARAMETERS {
      set(output, row, types[row]);
      row += 1;
    }
  }

  /// Freezes every available primitive signature without rejecting nominal peers.
  public AvailablePrimitiveCallableTypePlan materializeAvailablePrimitiveCallableTypes(
    borrow byteview source,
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
    borrow mut words parameterTypes,
    borrow mut words primitiveCallables
  ) {
    checkColumns(
      callableCount,
      parameterCount,
      resultTypeStarts,
      resultTypeLengths,
      firstParameters,
      parameterCounts,
      parameterTypeStarts,
      parameterTypeLengths,
      parameterModes,
      resultTypes,
      parameterTypes
    );
    assert(bufferLength(primitiveCallables) == MAX_CALLABLES);

    region scratch = new region(/* bytes= */ TYPE_BYTES, /* allocations= */ 2);
    words results = allocate(scratch, MAX_CALLABLES);
    words parameters = allocate(scratch, MAX_PARAMETERS);
    long typed = stageParameters(
      source,
      parameterCount,
      parameterTypeStarts,
      parameterTypeLengths,
      parameterModes,
      parameters
    );
    assert(-1 < typed);

    long complete = stageResults(
      source,
      callableCount,
      parameterCount,
      resultTypeStarts,
      resultTypeLengths,
      firstParameters,
      parameterCounts,
      parameters,
      results
    );
    assert(-1 < complete);

    long row = 0;
    while (row < callableCount) limit MAX_CALLABLES {
      if (-1 < results[row]) {
        set(resultTypes, row, results[row]);
        set(primitiveCallables, row, 1);
        publish(firstParameters[row], parameterCounts[row], parameters, parameterTypes);
      }

      row += 1;
    }

    drop(parameters);
    drop(results);
    drop(scratch);
    return new AvailablePrimitiveCallableTypePlan(callableCount, complete);
  }

  /// Resolves primitive type ranges atomically while their local source is leased.
  public CallableTypeProductPlan materializePrimitiveCallableTypes(
    borrow byteview source,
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
    checkColumns(
      callableCount,
      parameterCount,
      resultTypeStarts,
      resultTypeLengths,
      firstParameters,
      parameterCounts,
      parameterTypeStarts,
      parameterTypeLengths,
      parameterModes,
      resultTypes,
      parameterTypes
    );

    region scratch = new region(/* bytes= */ TYPE_BYTES, /* allocations= */ 2);
    words results = allocate(scratch, MAX_CALLABLES);
    words parameters = allocate(scratch, MAX_PARAMETERS);
    long typed = stageParameters(
      source,
      parameterCount,
      parameterTypeStarts,
      parameterTypeLengths,
      parameterModes,
      parameters
    );

    boolean valid = false;
    if (typed == parameterCount) {
      long complete = stageResults(
        source,
        callableCount,
        parameterCount,
        resultTypeStarts,
        resultTypeLengths,
        firstParameters,
        parameterCounts,
        parameters,
        results
      );
      if (complete == callableCount) {
        publish(0, callableCount, results, resultTypes);
        publish(0, parameterCount, parameters, parameterTypes);
        valid = true;
      }
    }

    drop(parameters);
    drop(results);
    drop(scratch);
    return new CallableTypeProductPlan(callableCount, parameterCount, valid);
  }
}
