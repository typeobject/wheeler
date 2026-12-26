//! Binds one return to the Boolean call that guards it.

module wheeler.compiler.closure.direct_call_conditional_returns;

import wheeler.compiler.closure.guarded_returns;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.source_call_argument_layouts;
import wheeler.compiler.closure.source_call_argument_products;
import wheeler.compiler.closure.source_call_layout_products;
import wheeler.compiler.closure.source_call_scalars;
import wheeler.compiler.type_codes;

classical class DirectCallConditionalReturns {
  /// Reports the complete operand for the call writer's child load.
  public record DirectCallConditionalReturn(
    long callKind,
    long childStatement,
    long childValue,
    long failureCode,
    boolean valid
  ) {}

  private DirectCallConditionalReturn invalid(long failureCode) {
    return new DirectCallConditionalReturn(0, 0, 0, failureCode, false);
  }

  // The call writer emits one LOCAL_CONST after the branch. A frame
  // read or a state load needs a different instruction in that slot.
  private DirectCallConditionalReturn childValue(long child, CallOperand value, boolean named) {
    if (value.product != SOURCE_CALL_LITERAL) {
      return invalid(15);
    }

    long kind = CALL_CONDITION_SIGNED_LITERAL;
    if (named) {
      kind = CALL_CONDITION_SIGNED_CONSTANT;
    }

    if (value.type == TYPE_BOOLEAN) {
      kind = CALL_CONDITION_FALSE_BOOLEAN;
      if (value.operand == 1) {
        kind = CALL_CONDITION_TRUE_BOOLEAN;
      }
    } else {
      if (value.type != TYPE_SIGNED) {
        return invalid(26);
      }
    }

    return new DirectCallConditionalReturn(kind, child, value.operand, 0, true);
  }

  /// Check the selected callee against the whole condition. A trailing
  /// expression must never disappear from the branch instruction stream.
  public DirectCallConditionalReturn directCallConditionalReturn(
    borrow utf8 source,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow byteview symbolNames,
    borrow byteview globalNames,
    long globalCount,
    long globalStart,
    borrow mut words globals,
    long token,
    long tokenCount,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long moduleOwner,
    long symbolCount,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolTypes,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    long callStart,
    long kind,
    long arity,
    long callLocalWidth,
    long owner,
    long statement,
    long statementCount,
    borrow mut words statementRows,
    borrow mut words statementLocalRows,
    borrow mut words statementPhysicalStarts,
    long valueCount,
    borrow mut words values
  ) {
    if (kind != CALL_FORWARD_BOOLEAN) {
      return invalid(5);
    }

    GuardedReturn guard = guardedReturn(
      source,
      token,
      tokenCount,
      kinds,
      starts,
      lengths,
      owner,
      statement,
      statementCount,
      statementRows
    );
    if (guard.child < 0) {
      return invalid(10);
    }

    long name = tokenAtStart(callStart, tokenCount, starts);
    if (
      sourceCallWindow(
        source,
        kinds,
        starts,
        lengths,
        token + 2,
        name,
        guard.close,
        arity,
        0
      ) == false
    ) {
      return invalid(7);
    }

    if (callLocalWidth != sourceCallLocalCount(kind, arity)) {
      return invalid(20);
    }

    if (
      guardedFrameValid(
        statement,
        guard.child,
        callLocalWidth,
        1,
        statementLocalRows,
        statementPhysicalStarts
      ) == false
    ) {
      return invalid(24);
    }

    CallOperand value = sourceCallScalar(
      source,
      kinds,
      starts,
      lengths,
      guard.result,
      guard.semicolon,
      owner,
      valueCount,
      values,
      constantNames,
      constants,
      symbolNames,
      moduleOwner,
      symbolCount,
      symbolOwners,
      symbolStarts,
      symbolLengths,
      symbolTypes,
      symbolValues,
      symbolResolved,
      globalNames,
      globalCount,
      globalStart,
      globals
    );
    return childValue(guard.child, value, kinds[guard.result] == 1);
  }
}
