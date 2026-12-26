//! Writes the evaluation, transfer and result types of a helper call.

module wheeler.compiler.helper_call_local_types;

import wheeler.compiler.assignment_call_arities;
import wheeler.compiler.borrowed_intrinsic_codegen;
import wheeler.compiler.call_arguments;
import wheeler.compiler.call_forms;
import wheeler.compiler.early_utf8_call_forms;
import wheeler.compiler.local_opcodes;
import wheeler.compiler.local_type_encoding;
import wheeler.compiler.resolved_return_call_kinds;
import wheeler.compiler.type_codes;
import wheeler.compiler.void_call_kinds;

classical class HelperCallLocalTypes {
  private long writeArgumentTypes(
    borrow mut bytes output,
    long cursor,
    long arity,
    long first,
    long second,
    long third,
    long fourth,
    long fifth,
    long sixth,
    long seventh
  ) {
    // writeCallTransfers uses a second window in the same argument order.
    // A reborrow changes the instruction and keeps the declared loan type.
    long window = 0;
    while (window < 2) limit 2 {
      long argument = 0;
      while (argument < arity) limit MAX_FORWARDED_SCALAR_ARGUMENTS {
        long type = callSourceType(
          argument,
          first,
          second,
          third,
          fourth,
          fifth,
          sixth,
          seventh
        );
        cursor = writeLocalType(output, cursor, type);
        argument += 1;
      }

      window += 1;
    }

    return cursor;
  }

  /// Writes a typed statement or returns minus one for a plain scalar statement.
  public long writeHelperCallLocalTypes(
    borrow mut bytes output,
    long cursor,
    long opcode,
    long resultType,
    long firstSourceType,
    long secondSourceType,
    long thirdSourceType,
    long fourthSourceType,
    long fifthSourceType,
    long sixthSourceType,
    long seventhSourceType
  ) {
    if (earlyUtf8Call(opcode)) {
      cursor = writeSignedLocalType(output, cursor);
      cursor = writeSignedLocalType(output, cursor);
      cursor = writeBooleanLocalType(output, cursor);
      cursor = writeArgumentTypes(
        output,
        cursor,
        2,
        firstSourceType,
        secondSourceType,
        thirdSourceType,
        fourthSourceType,
        fifthSourceType,
        sixthSourceType,
        seventhSourceType
      );
      return writeLocalType(output, cursor, TYPE_UTF8);
    }

    long intrinsic = writeBorrowedIntrinsicTypes(
      output,
      cursor,
      opcode,
      firstSourceType,
      secondSourceType,
      resultType
    );
    if (-1 < intrinsic) {
      return intrinsic;
    }

    // Calls used as statements have no result. Assignment and forwarding
    // use one result slot. A declaration copies the result to a second local.
    long arity = voidCallArity(opcode);
    boolean noResult = -1 < arity;
    boolean declaration = false;
    if (arity < 0) {
      arity = assignmentCallArity(opcode);
      if (-1 < arity) {
        resultType = TYPE_SIGNED;
      }
    }

    if (arity < 0) {
      arity = scalarCallArity(opcode);
      if (-1 < arity) {
        declaration = true;
        resultType = TYPE_SIGNED;
        if (booleanResultCallStatement(opcode)) {
          resultType = TYPE_BOOLEAN;
        }
      }
    }

    if (arity < 0) {
      arity = returnHelperCallArity(opcode);
      if (arity < 0) {
        return -1;
      }
    }

    cursor = writeArgumentTypes(
      output,
      cursor,
      arity,
      firstSourceType,
      secondSourceType,
      thirdSourceType,
      fourthSourceType,
      fifthSourceType,
      sixthSourceType,
      seventhSourceType
    );
    if (noResult) {
      return cursor;
    }

    cursor = writeLocalType(output, cursor, resultType);
    if (declaration) {
      return writeLocalType(output, cursor, resultType);
    }

    return cursor;
  }
}
