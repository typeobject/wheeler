//! Selects argument loads that do not depend on frame placement.

module wheeler.compiler.closure.source_call_scalars;

import wheeler.compiler.boolean_tokens;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_scalar_locations;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.opcodes;
import wheeler.compiler.product_constant_lookup;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceCallScalars {
  /// A zero type leaves a bare identifier for the frame pass. A negative
  /// type rejects a claimed name so it cannot fall through to a local.
  public record CallOperand(long product, long operand, long type) {}

  private CallOperand invalid() {
    return new CallOperand(0, 0, -1);
  }

  private CallOperand qualified(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long end,
    borrow byteview names,
    borrow mut words constants
  ) {
    ProductConstantExpression value = lookupQualifiedProductConstant(
      source,
      starts,
      lengths,
      token,
      end,
      names,
      constants
    );
    if (value.valid == false) {
      return invalid();
    }

    if (value.next != end) {
      return invalid();
    }

    long type = TYPE_BOOLEAN;
    if (value.signed) {
      type = TYPE_SIGNED;
    }

    return new CallOperand(SOURCE_CALL_LITERAL, value.value, type);
  }

  /// Resolve a complete argument before the call transfer. The qualified
  /// view includes shadowed imports. Bare names use the caller's scope,
  /// including any declaration that hides a direct import.
  public CallOperand sourceCallScalar(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long token,
    long end,
    long owner,
    long valueCount,
    borrow mut words values,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    long moduleOwner,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals
  ) {
    if (kinds[token] != 1) {
      long number = parsedSignedNumber(source, starts, lengths, token);
      return new CallOperand(SOURCE_CALL_LITERAL, number, TYPE_SIGNED);
    }

    if (token + 1 < end) {
      return qualified(source, starts, lengths, token, end, constantNames, constants);
    }

    long word = sourceTokenCode(source, starts, lengths, token);
    if (word == TOKEN_TRUE) {
      return new CallOperand(SOURCE_CALL_LITERAL, 1, TYPE_BOOLEAN);
    }

    if (word == TOKEN_FALSE) {
      return new CallOperand(SOURCE_CALL_LITERAL, 0, TYPE_BOOLEAN);
    }

    long start = starts[token];
    long length = lengths[token];
    if (256 < length) {
      return invalid();
    }

    if (0 < symbolCount) {
      DirectReturnConstant named = resolveDirectReturnConstant(
        source,
        symbolNames,
        moduleOwner,
        start,
        length,
        symbolCount,
        symbolOwners,
        symbolStarts,
        symbolLengths,
        symbolTypes,
        symbolValues,
        symbolResolved
      );
      if (named.valid == false) {
        return invalid();
      }

      if (named.found) {
        return new CallOperand(
          SOURCE_CALL_LITERAL,
          named.value,
          directReturnType(named.sourceType)
        );
      }
    }

    // State can change between calls. Keep the declaration ordinal so
    // the code writer loads the current value at the call site.
    if (0 < globalCount) {
      DirectScalarLocation state = directGlobalLocation(
        source,
        start,
        length,
        globalNames,
        globalCount,
        globalStart,
        globals,
        owner,
        valueCount,
        values
      );
      if (state.valid == false) {
        return invalid();
      }

      if (state.loadOpcode == OPCODE_LOCAL_LOAD_GLOBAL) {
        return new CallOperand(SOURCE_CALL_GLOBAL, state.operand, TYPE_SIGNED);
      }
    }

    return new CallOperand(0, 0, 0);
  }
}
