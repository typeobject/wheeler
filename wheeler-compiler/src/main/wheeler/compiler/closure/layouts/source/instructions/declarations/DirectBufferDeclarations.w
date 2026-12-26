//! Emits signed initializers that borrow a buffer or read a UTF-8 scalar.

module wheeler.compiler.closure.direct_buffer_declarations;

import wheeler.compiler.closure.direct_buffer_projection_products;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_statement_coordinates;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.closure.direct_utf8_scalar_products;
import wheeler.compiler.closure.loop_body_values;
import wheeler.compiler.closure.structured_source_coordinates;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.opcodes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class DirectBufferDeclarations {
  private DirectScalarExtent rejected() {
    return new DirectScalarExtent(0, 0, 0, false);
  }

  // bufferLength uses a frame copy of the owner. The length and the
  // declared destination that follows it are both signed locals.
  private DirectScalarExtent lengthCode(
    long owner,
    long buffer,
    long type,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    if (type < 0) {
      return rejected();
    }

    if (buffer < 0) {
      return rejected();
    }

    if (253 < base) {
      return rejected();
    }

    if (MAX_CODE_BYTES - 72 < cursor) {
      return rejected();
    }

    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base, buffer);
    cursor = writeBinary(output, cursor, OPCODE_BUFFER_LENGTH, base + 1, base);
    cursor = writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 2, base + 1);
    long offset = 0;
    while (offset < 3) limit 3 {
      set(types, first + offset, owner);
      set(types, MAX_STATEMENTS + first + offset, base + offset);
      set(types, 2 * MAX_STATEMENTS + first + offset, type);
      type = TYPE_SIGNED;
      offset += 1;
    }

    return new DirectScalarExtent(cursor, 3, 3, true);
  }

  private DirectScalarExtent length(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long valueCount,
    borrow mut words values,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    if (count - 5 < token) {
      return rejected();
    }

    if (kinds[token + 2] != 1) {
      return rejected();
    }

    if (
      punctuationAt(source, kinds, starts, token + 3, PUNCTUATION_CLOSE_PAREN) == false
    ) {
      return rejected();
    }

    if (
      punctuationAt(source, kinds, starts, token + 4, PUNCTUATION_SEMICOLON) == false
    ) {
      return rejected();
    }

    LoopBodyValue buffer = resolveLoopBodyValue(
      source,
      starts[token + 2],
      lengths[token + 2],
      owner,
      ordinal,
      valueCount,
      values
    );
    if (buffer.valid == false) {
      return rejected();
    }

    long local = physicalValueLocal(
      owner,
      buffer.local,
      statementCount,
      statements,
      locals,
      valueCount,
      values,
      physical
    );
    long type = directBufferLocalType(
      source,
      owner,
      buffer.local,
      valueCount,
      values,
      count,
      starts,
      lengths
    );
    return lengthCode(owner, local, type, types, first, output, cursor, base);
  }

  /// The caller has checked the declaration prefix, type and output windows.
  /// An indexed read dispatches by punctuation before looking up intrinsics.
  public DirectScalarExtent writeBufferInitializer(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long owner,
    long ordinal,
    long statementCount,
    borrow mut words statements,
    borrow mut words locals,
    borrow mut words physical,
    long valueCount,
    borrow mut words values,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    if (punctuationAt(source, kinds, starts, token + 1, PUNCTUATION_OPEN_SQUARE)) {
      DirectBufferProjectionProduct projection = writeDirectBufferProjection(
        source,
        token,
        count,
        kinds,
        starts,
        lengths,
        owner,
        ordinal,
        statementCount,
        statements,
        locals,
        physical,
        valueCount,
        values,
        types,
        first,
        output,
        cursor,
        base
      );
      if (projection.valid == false) {
        return rejected();
      }

      return new DirectScalarExtent(projection.next, 4, projection.typeCount - first, true);
    }

    long word = sourceTokenCode(source, starts, lengths, token);
    if (word == TOKEN_UTF8_SCALAR) {
      DirectUtf8ScalarProduct scalar = writeDirectUtf8Scalar(
        source,
        token,
        count,
        kinds,
        starts,
        lengths,
        owner,
        ordinal,
        statementCount,
        statements,
        locals,
        physical,
        valueCount,
        values,
        types,
        first,
        output,
        cursor,
        base
      );
      if (scalar.valid == false) {
        return rejected();
      }

      return new DirectScalarExtent(scalar.next, 4, scalar.typeCount - first, true);
    }

    if (word != TOKEN_BUFFER_LENGTH) {
      return rejected();
    }

    return length(
      source,
      token,
      count,
      kinds,
      starts,
      lengths,
      owner,
      ordinal,
      statementCount,
      statements,
      locals,
      physical,
      valueCount,
      values,
      types,
      first,
      output,
      cursor,
      base
    );
  }
}
