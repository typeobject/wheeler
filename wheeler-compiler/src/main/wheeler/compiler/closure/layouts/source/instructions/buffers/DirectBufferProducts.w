//! Emits direct buffer reads, writes and output lengths in source order.

module wheeler.compiler.closure.direct_buffer_products;

import wheeler.compiler.closure.direct_buffer_operands;
import wheeler.compiler.closure.direct_scalar_encoding;
import wheeler.compiler.closure.direct_statement_publication;
import wheeler.compiler.instruction_encoding;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.type_codes;

classical class DirectBufferProducts {
  private const long MAX_LOCALS = 256;

  private DirectScalarExtent rejected() {
    return new DirectScalarExtent(0, 0, 0, false);
  }

  // All arguments have passed type and scope checks. Write the owner
  // first so a following literal or name gets the same slot as stage 0.
  private long instructions(
    BufferLayout layout,
    long opcode,
    BufferOperand buffer,
    BufferOperand index,
    BufferOperand value,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    long source = buffer.operand;
    if (layout.copyOwner) {
      cursor = writeBinary(output, cursor, buffer.load, base, source);
      source = base;
      base += 1;
    }

    if (opcode == OPCODE_BUFFER_LENGTH) {
      cursor = writeBinary(output, cursor, opcode, base, source);
    } else {
      cursor = writeBinary(output, cursor, index.load, base, index.operand);
      if (opcode == OPCODE_OUTPUT_LENGTH) {
        return writeBinary(output, cursor, opcode, source, base);
      }

      if (value.valid) {
        cursor = writeBinary(output, cursor, value.load, base + 1, value.operand);
        return writeTernary(output, cursor, opcode, source, base, base + 1);
      }

      cursor = writeTernary(output, cursor, opcode, base + 1, source, base);
      base += 1;
    }

    // Only an initializer reaches this point. Move the temporary into
    // the declared local after the length or indexed read completes.
    return writeBinary(output, cursor, OPCODE_LOCAL_MOVE, base + 1, base);
  }

  private DirectScalarExtent emit(
    BufferForm form,
    BufferOperand buffer,
    BufferOperand index,
    BufferOperand value,
    long owner,
    borrow mut words types,
    long first,
    borrow mut bytes output,
    long cursor,
    long base
  ) {
    long opcode = directBufferOpcode(form.word, buffer.type);
    if (opcode < 0) {
      return rejected();
    }

    BufferLayout layout = directBufferLayout(form, buffer.type);
    if (MAX_LOCALS - layout.locals < base) {
      return rejected();
    }

    if (MAX_STATEMENTS - layout.locals < first) {
      return rejected();
    }

    if (MAX_CODE_BYTES - layout.codeBytes < cursor) {
      return rejected();
    }

    long end = instructions(layout, opcode, buffer, index, value, output, cursor, base);
    assert(end == cursor + layout.codeBytes);

    long type = TYPE_SIGNED;
    if (layout.copyOwner) {
      type = buffer.type;
    }

    long offset = 0;
    while (offset < layout.locals) limit 4 {
      set(types, first + offset, owner);
      set(types, MAX_STATEMENTS + first + offset, base + offset);
      set(types, 2 * MAX_STATEMENTS + first + offset, type);
      type = TYPE_SIGNED;
      offset += 1;
    }

    return new DirectScalarExtent(end, layout.instructions, layout.locals, true);
  }

  /// Bind every argument before writing any byte or type row. A missing
  /// index or value has no load. The syntax pass determines which exist.
  public DirectScalarExtent writeDirectBuffer(
    borrow utf8 source,
    long token,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    boolean initializer,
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
    assert(bufferLength(types) == TYPE_ROWS);
    assert(bufferLength(output) == MAX_CODE_BYTES);
    assert(-1 < first);
    assert(-1 < cursor);
    assert(-1 < base);

    BufferForm form = directBufferForm(
      source,
      token,
      count,
      kinds,
      starts,
      lengths,
      initializer
    );
    if (form.valid == false) {
      return rejected();
    }

    BufferOperand buffer = new BufferOperand(0, 0, 0, false);
    BufferOperand index = buffer;
    BufferOperand value = buffer;
    long argument = 0;
    long at = form.buffer;
    while (-1 < at) limit 3 {
      BufferOperand resolved = directBufferOperand(
        source,
        at,
        count,
        kinds,
        starts,
        lengths,
        argument == 0,
        owner,
        ordinal,
        statementCount,
        statements,
        locals,
        physical,
        valueCount,
        values
      );
      if (resolved.valid == false) {
        return rejected();
      }

      if (argument == 0) {
        buffer = resolved;
        at = form.index;
      } else {
        if (argument == 1) {
          index = resolved;
          at = form.value;
        } else {
          value = resolved;
          at = -1;
        }
      }

      argument += 1;
    }

    return emit(form, buffer, index, value, owner, types, first, output, cursor, base);
  }
}
