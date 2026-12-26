//! Measures typed call locals before callable coordinate publication.

module wheeler.compiler.closure.source_call_layout_products;

import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.encoding_widths;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.opcodes;
import wheeler.compiler.type_codes;

classical class SourceCallLayoutProducts {
  private const long CALL_COUNT_LIMIT = SOURCE_CALL_COUNT_LIMIT;
  private const long CALL_ROWS = 1024;
  /// Names a call without a result destination.
  public const long CALL_VOID = 0;
  /// Names a Boolean helper call guarding an exact `return false;` child.
  public const long CALL_CONDITION_FALSE_BOOLEAN = 5;
  /// Names a Boolean helper call guarding an exact `return true;` child.
  public const long CALL_CONDITION_TRUE_BOOLEAN = 6;
  /// Names a Boolean helper call guarding an exact signed-constant return.
  public const long CALL_CONDITION_SIGNED_CONSTANT = 7;
  /// Names a Boolean helper call guarding an exact signed-literal return.
  public const long CALL_CONDITION_SIGNED_LITERAL = 8;
  /// Names an immediate Boolean return destination.
  public const long CALL_FORWARD_BOOLEAN = 4;
  /// Names an immediate signed return destination.
  public const long CALL_FORWARD_SIGNED = 3;
  /// Names a new Boolean local destination.
  public const long CALL_VALUE_BOOLEAN = 2;
  /// Names a new signed local destination.
  public const long CALL_VALUE_SIGNED = 1;
  /// Names a validated declaration-ordinal signed store destination.
  public const long CALL_STORE_GLOBAL_SIGNED = 9;
  private const long MAX_SIGNATURE_TYPES = 4096;
  private const long MAX_STATEMENTS = 4096;
  private const long RESULT_LOCALS = 1;
  private const long DECLARATION_LOCALS = 1;
  private const long STAGING_WORDS = CALL_ROWS + CALL_COUNT_LIMIT;
  private const long STAGING_BYTES = STAGING_WORDS * ENCODING_WIDTH_U64;
  private const long STAGING_BUFFERS = 2;

  /// Reports one complete call-kind and physical-width product set.
  public record SourceCallLayoutPlan(long callCount, long localTypeCount, boolean valid) {}

  /// Reports whether a call result kind has a canonical encoding.
  public boolean validSourceCallKind(long kind) {
    if (kind == CALL_VOID) {
      return true;
    }

    if (kind == CALL_VALUE_SIGNED) {
      return true;
    }

    if (kind == CALL_VALUE_BOOLEAN) {
      return true;
    }

    if (kind == CALL_FORWARD_SIGNED) {
      return true;
    }

    if (kind == CALL_FORWARD_BOOLEAN) {
      return true;
    }

    if (kind == CALL_CONDITION_FALSE_BOOLEAN) {
      return true;
    }

    if (kind == CALL_CONDITION_TRUE_BOOLEAN) {
      return true;
    }

    if (kind == CALL_CONDITION_SIGNED_CONSTANT) {
      return true;
    }

    if (kind == CALL_CONDITION_SIGNED_LITERAL) {
      return true;
    }

    return kind == CALL_STORE_GLOBAL_SIGNED;
  }

  /// Validates the selected child value or global ordinal, including inactive zeroes.
  public boolean sourceCallResultOperandValid(long kind, long operand) {
    if (validSourceCallKind(kind) == false) {
      return false;
    }

    if (kind == CALL_STORE_GLOBAL_SIGNED) {
      if (operand < 0) {
        return false;
      }

      return operand < MAX_SOURCE_GLOBALS;
    }

    if (kind == CALL_CONDITION_TRUE_BOOLEAN) {
      return operand == 1;
    }

    if (sourceCallReturnsSignedChild(kind)) {
      return true;
    }

    return operand == 0;
  }

  /// Reports whether one call condition returns a signed child value.
  public boolean sourceCallReturnsSignedChild(long kind) {
    if (kind == CALL_CONDITION_SIGNED_CONSTANT) {
      return true;
    }

    return kind == CALL_CONDITION_SIGNED_LITERAL;
  }

  /// Reports whether one Boolean call result controls an exact return child.
  public boolean sourceCallConditionsResult(long kind) {
    if (kind == CALL_CONDITION_FALSE_BOOLEAN) {
      return true;
    }

    if (kind == CALL_CONDITION_TRUE_BOOLEAN) {
      return true;
    }

    return sourceCallReturnsSignedChild(kind);
  }

  /// Reports whether one value call returns its result directly.
  public boolean sourceCallForwardsResult(long kind) {
    if (kind == CALL_FORWARD_SIGNED) {
      return true;
    }

    return kind == CALL_FORWARD_BOOLEAN;
  }

  /// Returns the exact instruction count for one typed call.
  public long sourceCallInstructionCount(long kind, long arity) {
    assert(validSourceCallKind(kind));
    assert(-1 < arity);
    assert(arity < SOURCE_CALL_ARITY_LIMIT + 1);
    long argumentInstructions = arity * SOURCE_CALL_ARGUMENT_PHASES;
    long callInstructions = 1;
    if (kind == CALL_VOID) {
      return argumentInstructions + callInstructions;
    }

    if (sourceCallConditionsResult(kind)) {
      long branchInstructions = 1;
      long childInstructions = 2;
      long exitInstructions = 1;
      return argumentInstructions + callInstructions + branchInstructions + childInstructions
        + exitInstructions;
    }

    long destinationInstructions = 1;
    return argumentInstructions + callInstructions + destinationInstructions;
  }

  private long instructionBytes(long opcode) {
    return ENCODING_INSTRUCTION_HEADER_BYTES + expectedOperandCount(opcode) * ENCODING_WIDTH_U64;
  }

  /// Derives byte lengths from canonical forms and argument preparation phases.
  public long sourceCallLength(long kind, long arity) {
    assert(validSourceCallKind(kind));
    assert(-1 < arity);
    assert(arity < SOURCE_CALL_ARITY_LIMIT + 1);
    long argumentBytes = arity * SOURCE_CALL_ARGUMENT_PHASES * instructionBytes(OPCODE_LOCAL_MOVE);
    if (kind == CALL_VOID) {
      if (arity == 0) {
        return instructionBytes(OPCODE_CALL);
      }

      return argumentBytes + instructionBytes(OPCODE_CALL_VOID);
    }

    long callBytes = argumentBytes + instructionBytes(OPCODE_CALL_VALUE);
    if (sourceCallForwardsResult(kind)) {
      return callBytes + instructionBytes(OPCODE_RETURN_VALUE);
    }

    if (sourceCallConditionsResult(kind)) {
      return callBytes + instructionBytes(OPCODE_JUMP_IF_ZERO) + instructionBytes(
        OPCODE_LOCAL_CONST
      ) + instructionBytes(OPCODE_RETURN_VALUE) + instructionBytes(OPCODE_JUMP);
    }

    if (kind == CALL_STORE_GLOBAL_SIGNED) {
      return callBytes + instructionBytes(OPCODE_LOCAL_STORE_GLOBAL);
    }

    return callBytes + instructionBytes(OPCODE_LOCAL_MOVE);
  }

  /// Returns the exact physical local width for one typed call.
  public long sourceCallLocalCount(long kind, long arity) {
    assert(validSourceCallKind(kind));
    assert(-1 < arity);
    assert(arity < SOURCE_CALL_ARITY_LIMIT + 1);
    long argumentLocals = arity * SOURCE_CALL_ARGUMENT_PHASES;
    if (kind == CALL_VOID) {
      return argumentLocals;
    }

    long resultLocals = argumentLocals + RESULT_LOCALS;
    if (kind == CALL_STORE_GLOBAL_SIGNED) {
      return resultLocals;
    }

    if (sourceCallForwardsResult(kind)) {
      return resultLocals;
    }

    if (sourceCallConditionsResult(kind)) {
      return resultLocals;
    }

    return resultLocals + DECLARATION_LOCALS;
  }

  private long kindForSourceResult(long type) {
    if (type == 0) {
      return CALL_VOID;
    }

    if (type == TYPE_SIGNED) {
      return CALL_VALUE_SIGNED;
    }

    if (type == TYPE_BOOLEAN) {
      return CALL_VALUE_BOOLEAN;
    }

    return -1;
  }

  /// Check both coordinates before using the instruction and byte counters.
  public boolean validSourceCallShape(long kind, long arity) {
    if (arity < 0) {
      return false;
    }

    if (SOURCE_CALL_ARITY_LIMIT < arity) {
      return false;
    }

    return validSourceCallKind(kind);
  }

  // Source arguments form a dense run. Target parameters need only fit
  // the signature table. Check both windows before comparing their types.
  private boolean argumentsMatch(
    long first,
    long arity,
    borrow mut words arguments,
    long parameter,
    borrow mut words types
  ) {
    if (arity < 0) {
      return false;
    }

    if (SOURCE_CALL_ARITY_LIMIT < arity) {
      return false;
    }

    if (SOURCE_CALL_ARGUMENT_LIMIT - arity < first) {
      return false;
    }

    if (parameter < 0) {
      return false;
    }

    if (bufferLength(types) - arity < parameter) {
      return false;
    }

    long index = 0;
    while (index < arity) limit SOURCE_CALL_ARITY_LIMIT {
      long expected = types[parameter + index];
      if (expected < 1) {
        return false;
      }

      if (arguments[SOURCE_CALL_ARGUMENT_TYPE_ROW + first + index] != expected) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  // Forwarding a result skips the local that would hold its declaration.
  // Void calls have neither a result slot nor a destination.
  private long destination(long type, long arity, long measured) {
    long kind = kindForSourceResult(type);
    if (kind < 0) {
      return -1;
    }

    if (measured == sourceCallLocalCount(kind, arity) - DECLARATION_LOCALS) {
      if (kind == CALL_VALUE_SIGNED) {
        kind = CALL_FORWARD_SIGNED;
      }

      if (kind == CALL_VALUE_BOOLEAN) {
        kind = CALL_FORWARD_BOOLEAN;
      }
    }

    if (sourceCallLocalCount(kind, arity) != measured) {
      return -1;
    }

    return kind;
  }

  private long stage(
    long count,
    borrow mut words source,
    borrow mut words owners,
    borrow mut words starts,
    borrow mut words counts,
    borrow mut words arguments,
    long targets,
    borrow mut words parameters,
    borrow mut words arities,
    borrow mut words types,
    borrow mut words results,
    borrow mut words statements,
    borrow mut words measured,
    borrow mut words calls,
    borrow mut words widths
  ) {
    long locals = 0;
    long first = 0;
    long call = 0;
    while (call < count) limit CALL_COUNT_LIMIT {
      long target = source[768 + call];
      if (target < 0) {
        return -1;
      }

      if (targets - 1 < target) {
        return -1;
      }

      long statement = owners[call];
      if (statement < 0) {
        return -1;
      }

      if (MAX_STATEMENTS - 1 < statement) {
        return -1;
      }

      long arity = counts[call];
      if (starts[call] != first) {
        return -1;
      }

      if (source[512 + call] != arity) {
        return -1;
      }

      if (arities[target] != arity) {
        return -1;
      }

      if (
        argumentsMatch(first, arity, arguments, parameters[target], types) == false
      ) {
        return -1;
      }

      long width = measured[statement];
      long kind = destination(results[target], arity, width);
      if (kind < 0) {
        return -1;
      }

      if (MAX_SIGNATURE_TYPES - locals < width) {
        return -1;
      }

      set(widths, call, width);
      set(calls, call, statements[statement]);
      set(calls, 256 + call, kind);
      set(calls, 512 + call, source[call]);
      set(calls, 768 + call, target);
      locals += width;
      first += arity;
      call += 1;
    }

    return locals;
  }

  /// Validate and publish exact typed call-statement widths atomically.
  public SourceCallLayoutPlan materializeSourceCallLayoutProducts(
    long callCount,
    borrow mut words sourceCalls,
    borrow mut words callStatements,
    borrow mut words callArgumentStarts,
    borrow mut words callArgumentCounts,
    borrow mut words arguments,
    long targetCount,
    borrow mut words targetParameterStarts,
    borrow mut words targetParameterCounts,
    borrow mut words targetParameterTypes,
    borrow mut words targetResultTypes,
    borrow mut words statementRows,
    borrow mut words statementPhysicalWidths,
    borrow mut words resolvedCalls,
    borrow mut words callLocalWidths
  ) {
    assert(-1 < callCount);
    assert(callCount < CALL_COUNT_LIMIT + 1);
    assert(bufferLength(sourceCalls) == CALL_ROWS);
    assert(bufferLength(callStatements) == CALL_COUNT_LIMIT);
    assert(bufferLength(callArgumentStarts) == CALL_COUNT_LIMIT);
    assert(bufferLength(callArgumentCounts) == CALL_COUNT_LIMIT);
    assert(bufferLength(arguments) == SOURCE_CALL_ARGUMENT_ROWS);
    assert(-1 < targetCount);
    assert(targetCount < MAX_SIGNATURE_TYPES + 1);
    assert(bufferLength(targetParameterStarts) == MAX_SIGNATURE_TYPES);
    assert(bufferLength(targetParameterCounts) == MAX_SIGNATURE_TYPES);
    assert(bufferLength(targetParameterTypes) == 16384);
    assert(bufferLength(targetResultTypes) == MAX_SIGNATURE_TYPES);
    assert(bufferLength(statementRows) == 28672);
    assert(bufferLength(statementPhysicalWidths) == MAX_STATEMENTS);
    assert(bufferLength(resolvedCalls) == CALL_ROWS);
    assert(bufferLength(callLocalWidths) == CALL_COUNT_LIMIT);

    region staging = new region(STAGING_BYTES, STAGING_BUFFERS);
    words stagedCalls = allocate(staging, CALL_ROWS);
    words stagedCallWidths = allocate(staging, CALL_COUNT_LIMIT);
    long locals = stage(
      callCount,
      sourceCalls,
      callStatements,
      callArgumentStarts,
      callArgumentCounts,
      arguments,
      targetCount,
      targetParameterStarts,
      targetParameterCounts,
      targetParameterTypes,
      targetResultTypes,
      statementRows,
      statementPhysicalWidths,
      stagedCalls,
      stagedCallWidths
    );

    // The statement widths already hold the measured values. Only the call
    // rows and per-call widths need a private copy before publication.
    if (-1 < locals) {
      long column = 0;
      while (column < 4) limit 4 {
        long callRow = 0;
        while (callRow < callCount) limit CALL_COUNT_LIMIT {
          set(
            resolvedCalls,
            column * CALL_COUNT_LIMIT + callRow,
            stagedCalls[column * CALL_COUNT_LIMIT + callRow]
          );
          callRow += 1;
        }

        column += 1;
      }

      long publishedCall = 0;
      while (publishedCall < callCount) limit CALL_COUNT_LIMIT {
        set(callLocalWidths, publishedCall, stagedCallWidths[publishedCall]);
        publishedCall += 1;
      }
    }

    drop(stagedCallWidths);
    drop(stagedCalls);
    drop(staging);
    if (locals < 0) {
      return new SourceCallLayoutPlan(0, 0, false);
    }

    return new SourceCallLayoutPlan(callCount, locals, true);
  }
}
