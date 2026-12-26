//! Checks aggregate construction and projection against final descriptor IDs.

module wheeler.compiler.aggregate_verifier;

import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.opcodes;
import wheeler.compiler.storage_opcodes;
import wheeler.compiler.storage_verifier;
import wheeler.compiler.type_codes;
import wheeler.compiler.type_kinds;
import wheeler.core.encoding.binary;

classical class AggregateVerifier {
  private record Frame(long count, long types) {}

  private long local(borrow byteview artifact, Frame frame, long operand) {
    return operandType(artifact, frame.types, frame.count, operand);
  }

  // Only checked local types select descriptors. A constructor's immediate
  // must match its destination type before we use the ID for any lookup.
  private long recordAt(borrow byteview artifact, long start, long index) {
    long cursor = start;
    long row = 0;
    while (row < index) limit MAX_AGGREGATES {
      cursor += 12 + readUnsigned(artifact, cursor + 8, 4) * 8;
      row += 1;
    }

    return cursor;
  }

  private long skipCases(borrow byteview artifact, long start, long count) {
    long cursor = start;
    long row = 0;
    while (row < count) limit MAX_CASES {
      cursor += 8 + readUnsigned(artifact, cursor + 4, 4) * 8;
      row += 1;
    }

    return cursor;
  }

  private long caseAt(borrow byteview artifact, long start, long index, long tag) {
    if (tag < 0) {
      return -1;
    }

    long cursor = start;
    long row = 0;
    while (row < index) limit MAX_AGGREGATES {
      cursor = skipCases(artifact, cursor + 12, readUnsigned(artifact, cursor + 8, 4));
      row += 1;
    }

    if (tag < readUnsigned(artifact, cursor + 8, 4)) {
      return skipCases(artifact, cursor + 12, tag);
    }

    return -1;
  }

  private boolean constructor(
    borrow byteview artifact,
    Frame frame,
    long operand,
    long count,
    long firstType,
    long stride
  ) {
    long base = indexOperand(artifact, operand);
    if (base < 0) {
      return false;
    }

    if (frame.count < base + count) {
      return false;
    }

    if (indexOperand(artifact, operand + 8) != count) {
      return false;
    }

    // Record and case fields have a name and a type. Every array element
    // names the same type, so the array descriptor uses a zero stride.
    long field = 0;
    while (field < count) limit INTERPRETER_LOCAL_WIDTH {
      long expected = readUnsigned(artifact, firstType + field * stride, 4);
      if (readUnsigned(artifact, frame.types + (base + field) * 4, 4) != expected) {
        return false;
      }

      field += 1;
    }

    return true;
  }

  private boolean namedFields(
    borrow byteview artifact,
    Frame frame,
    long cursor,
    long opcode,
    long records,
    long variants,
    long destination
  ) {
    boolean building = opcode == OPCODE_RECORD_NEW;
    if (opcode == OPCODE_VARIANT_NEW) {
      building = true;
    }

    long owner = destination;
    if (building) {
      if (indexOperand(artifact, cursor + 16) != typeDescriptor(owner)) {
        return false;
      }
    } else {
      owner = local(artifact, frame, cursor + 16);
    }

    // Both layouts end their header with a field count followed by pairs
    // of name and type. A variant puts the case tag before the field window.
    long operand = cursor + 24;
    long fields = 0;
    if (opcode < OPCODE_VARIANT_NEW) {
      if ((owner & TYPE_KIND_MASK) != TYPE_RECORD) {
        return false;
      }

      fields = recordAt(artifact, records, typeDescriptor(owner)) + 8;
    } else {
      if ((owner & TYPE_KIND_MASK) != TYPE_VARIANT) {
        return false;
      }

      long tag = indexOperand(artifact, operand);
      long selected = caseAt(artifact, variants, typeDescriptor(owner), tag);
      if (selected < 0) {
        return false;
      }

      if (opcode == OPCODE_VARIANT_TAG_EQ) {
        return destination == TYPE_BOOLEAN;
      }

      fields = selected + 4;
      operand += 8;
    }

    long count = readUnsigned(artifact, fields, 4);
    if (building) {
      return constructor(artifact, frame, operand, count, fields + 8, 8);
    }

    long field = indexOperand(artifact, operand);
    if (field < 0) {
      return false;
    }

    if (field < count) {
      return destination == readUnsigned(artifact, fields + 8 + field * 8, 4);
    }

    return false;
  }

  private boolean sliceSource(
    borrow byteview artifact,
    Frame frame,
    long cursor,
    long firstArray,
    long expected
  ) {
    long source = local(artifact, frame, cursor + 24);
    if ((source & TYPE_KIND_MASK) != TYPE_ARRAY) {
      return false;
    }

    if (local(artifact, frame, cursor + 32) != TYPE_SIGNED) {
      return false;
    }

    if (local(artifact, frame, cursor + 40) != TYPE_SIGNED) {
      return false;
    }

    return readUnsigned(artifact, firstArray + typeDescriptor(source) * 12 + 4, 4) == expected;
  }

  private boolean sequence(
    borrow byteview artifact,
    Frame frame,
    long cursor,
    long opcode,
    long arrayTable,
    long arrays,
    long destination
  ) {
    long firstArray = arrayTable + 4;
    long firstSlice = firstArray + arrays * 12 + 4;
    if (opcode == OPCODE_ARRAY_NEW) {
      if ((destination & TYPE_KIND_MASK) != TYPE_ARRAY) {
        return false;
      }

      long array = typeDescriptor(destination);
      if (indexOperand(artifact, cursor + 16) != array) {
        return false;
      }

      long descriptor = firstArray + array * 12;
      long count = readUnsigned(artifact, descriptor + 8, 4);
      return constructor(artifact, frame, cursor + 24, count, descriptor + 4, 0);
    }

    if (opcode == OPCODE_SLICE_NEW) {
      if ((destination & TYPE_KIND_MASK) != TYPE_SLICE) {
        return false;
      }

      long slice = typeDescriptor(destination);
      if (indexOperand(artifact, cursor + 16) != slice) {
        return false;
      }

      long element = readUnsigned(artifact, firstSlice + slice * 8 + 4, 4);
      return sliceSource(artifact, frame, cursor, firstArray, element);
    }

    if (local(artifact, frame, cursor + 24) != TYPE_SIGNED) {
      return false;
    }

    long owner = local(artifact, frame, cursor + 16);
    if (opcode == OPCODE_ARRAY_GET) {
      if ((owner & TYPE_KIND_MASK) != TYPE_ARRAY) {
        return false;
      }

      return destination == readUnsigned(
        artifact,
        firstArray + typeDescriptor(owner) * 12 + 4,
        4
      );
    }

    if ((owner & TYPE_KIND_MASK) != TYPE_SLICE) {
      return false;
    }

    return destination == readUnsigned(artifact, firstSlice + typeDescriptor(owner) * 8 + 4, 4);
  }

  /// The instruction reader has already checked the opcode and its arity.
  public boolean aggregateOperandsValid(
    borrow byteview artifact,
    long cursor,
    long opcode,
    long records,
    long variants,
    long arrayTable,
    long arrays,
    long count,
    long types
  ) {
    Frame frame = new Frame(count, types);
    long destination = local(artifact, frame, cursor + 8);
    if (destination == 0) {
      return false;
    }

    if (opcode < OPCODE_ARRAY_NEW) {
      return namedFields(artifact, frame, cursor, opcode, records, variants, destination);
    }

    return sequence(artifact, frame, cursor, opcode, arrayTable, arrays, destination);
  }
}
