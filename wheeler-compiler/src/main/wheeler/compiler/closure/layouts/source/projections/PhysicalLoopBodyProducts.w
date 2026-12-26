//! Maps resolved loop operands and guards onto the callable's physical frame.

module wheeler.compiler.closure.physical_loop_body_products;

import wheeler.compiler.closure.loop_body_instruction_encoding;
import wheeler.compiler.closure.loop_body_layouts;
import wheeler.compiler.closure.loop_nested_block_products;
import wheeler.compiler.closure.loop_offset_instruction_encoding;

classical class PhysicalLoopBodyProducts {
  private const long ROWS = 4096;
  private const long LOCALS = 256;
  private const long OWNERS = 64;
  private const long OPERAND_LOCAL = 1;
  private const long WIDTH = 1;
  private const long BOUNDS = 2;
  private const long OPCODE = 3;
  private const long TUPLE = 4;
  private const long VALUE = 5;
  private const long STAGING_BYTES = 8 * (OWNERS * LOCALS + 6 * ROWS);

  /// A failed pass identifies the first bad body or guard and publishes no rows.
  public record PhysicalLoopBodyPlan(
    long bodyCount,
    long nestedCount,
    long failureBody,
    long failureNested,
    long failureCode,
    boolean valid
  ) {}

  /// The caller stages the opcode and its operand together. Either one can
  /// refer to a local, and literal operands can have any signed value.
  public record MappedLoopBody(long opcode, long operand, long failure) {}

  // A zero entry means that no value owns this logical slot. The local
  // number alone cannot identify the value across two different functions.
  private boolean indexValues(
    long count,
    borrow mut words values,
    borrow mut words positions,
    borrow mut words slots
  ) {
    long row = 0;
    while (row < count) limit LOOP_VALUE_COUNT_LIMIT {
      long owner = values[row];
      long local = values[3 * LOOP_VALUE_COUNT_LIMIT + row];
      long position = positions[row];
      if (owner < 0) {
        return false;
      }

      if (OWNERS - 1 < owner) {
        return false;
      }

      if (local < 0) {
        return false;
      }

      if (LOCALS - 1 < local) {
        return false;
      }

      if (position < 0) {
        return false;
      }

      if (LOCALS - 1 < position) {
        return false;
      }

      long index = owner * LOCALS + local;
      if (slots[index] != 0) {
        return false;
      }

      set(slots, index, position + 1);
      row += 1;
    }

    return true;
  }

  private long mappedLocal(borrow mut words slots, long first, long local, long base) {
    if (local < 0) {
      return -1;
    }

    if (LOCALS - 1 < local) {
      return -1;
    }

    // The statement cannot read its own result or any later temporary.
    long slot = slots[first + local];
    if (slot < 1) {
      return -1;
    }

    if (base < slot) {
      return -1;
    }

    return slot - 1;
  }

  // Only the low bytes hold locals. Leave the high borrow bits and the
  // literal index offset intact. Reject an absent slot before packing it,
  // since an out-of-range byte would carry into its neighbour.
  private long mappedTuple(
    long operand,
    long scale,
    long base,
    borrow mut words slots,
    long first
  ) {
    long result = operand - operand % scale;
    long place = 1;
    while (place < scale) limit 5 {
      long local = operand / place % LOCALS;
      long mapped = mappedLocal(slots, first, local, base);
      if (mapped < 0) {
        return -1;
      }

      result += mapped * place;
      place = place * LOCALS;
    }

    return result;
  }

  /// A logical writer inserts one loop header. The physical writer already
  /// knows all statement widths. Both pass one-based destination slots.
  public MappedLoopBody mapLoopBody(
    long opcode,
    long kind,
    long operand,
    long base,
    borrow mut words slots,
    long first
  ) {
    long width = loopBodyLocalCount(opcode, operand);
    if (width < 1) {
      return new MappedLoopBody(0, 0, WIDTH);
    }

    if (base < 0) {
      return new MappedLoopBody(0, 0, BOUNDS);
    }

    if (LOCALS - width < base) {
      return new MappedLoopBody(0, 0, BOUNDS);
    }

    if (first < 0) {
      return new MappedLoopBody(0, 0, BOUNDS);
    }

    if (bufferLength(slots) - LOCALS < first) {
      return new MappedLoopBody(0, 0, BOUNDS);
    }

    if (validLoopOperand(opcode, kind, operand) == false) {
      return new MappedLoopBody(0, 0, VALUE);
    }

    long code = opcode;
    if (loopOpcodeHasLocal(opcode)) {
      long local = opcode % LOCALS;
      long mapped = mappedLocal(slots, first, local, base);
      if (mapped < 0) {
        return new MappedLoopBody(0, 0, OPCODE);
      }

      code = opcode - local + mapped;
    }

    long result = operand;
    long scale = loopTupleScale(opcode);
    if (0 < scale) {
      result = mappedTuple(operand, scale, base, slots, first);
      if (result < 0) {
        return new MappedLoopBody(0, 0, TUPLE);
      }
    } else {
      if (kind == OPERAND_LOCAL) {
        result = mappedLocal(slots, first, operand, base);
        if (result < 0) {
          return new MappedLoopBody(0, 0, VALUE);
        }
      }
    }

    return new MappedLoopBody(code, result, 0);
  }

  private long ownerAt(long statement, long count, borrow mut words statements) {
    if (statement < 0) {
      return -1;
    }

    if (count - 1 < statement) {
      return -1;
    }

    long owner = statements[statement];
    if (OWNERS - 1 < owner) {
      return -1;
    }

    return owner;
  }

  private boolean mapGuard(
    long row,
    long base,
    borrow mut words guards,
    borrow mut words slots,
    long first,
    borrow mut words staged
  ) {
    long kind = guards[NESTED_KIND_ROW + row];
    long left = mappedLocal(slots, first, guards[NESTED_CONDITION_LOCAL_ROW + row], base);
    long right = guards[NESTED_CONDITION_LITERAL_ROW + row];
    if (localGuardOperand(kind)) {
      right = mappedLocal(slots, first, right, base);
    }

    LoopGuard guard = new LoopGuard(kind, left, right, base);
    if (validLoopGuard(guard) == false) {
      return false;
    }

    set(staged, row, left);
    set(staged, ROWS + row, right);
    set(staged, 2 * ROWS + row, base);
    return true;
  }

  private PhysicalLoopBodyPlan stage(
    long statementCount,
    borrow mut words statements,
    borrow mut words starts,
    long bodyCount,
    borrow mut words bodies,
    long nestedCount,
    borrow mut words guards,
    borrow mut words slots,
    borrow mut words direct,
    borrow mut words nested
  ) {
    long row = 0;
    while (row < bodyCount) limit ROWS {
      long statement = bodies[row];
      long owner = ownerAt(statement, statementCount, statements);
      if (owner < 0) {
        return new PhysicalLoopBodyPlan(0, 0, row, -1, BOUNDS, false);
      }

      long base = starts[statement];
      MappedLoopBody mapped = mapLoopBody(
        bodies[BODY_OPCODE_ROW + row],
        bodies[BODY_OPERAND_KIND_ROW + row],
        bodies[BODY_OPERAND_ROW + row],
        base,
        slots,
        owner * LOCALS
      );
      if (mapped.failure != 0) {
        return new PhysicalLoopBodyPlan(0, 0, row, -1, mapped.failure, false);
      }

      set(direct, row, base);
      set(direct, ROWS + row, mapped.opcode);
      set(direct, 2 * ROWS + row, mapped.operand);
      row += 1;
    }

    // The coordinate pass has counted calls, other guards and loop headers.
    // Looking only at the preceding direct body would omit those frames.
    row = 0;
    while (row < nestedCount) limit ROWS {
      long guard = guards[row];
      long parent = ownerAt(guard, statementCount, statements);
      if (parent < 0) {
        return new PhysicalLoopBodyPlan(0, 0, -1, row, BOUNDS, false);
      }

      if (
        mapGuard(row, starts[guard], guards, slots, parent * LOCALS, nested) == false
      ) {
        return new PhysicalLoopBodyPlan(0, 0, -1, row, VALUE, false);
      }

      row += 1;
    }

    return new PhysicalLoopBodyPlan(bodyCount, nestedCount, -1, -1, 0, true);
  }

  private void publish(
    long count,
    borrow mut words staged,
    borrow mut words target,
    long first,
    long second,
    long third
  ) {
    long row = 0;
    while (row < count) limit ROWS {
      set(target, first + row, staged[row]);
      set(target, second + row, staged[ROWS + row]);
      set(target, third + row, staged[2 * ROWS + row]);
      row += 1;
    }
  }

  /// Publish only the three columns that move in each table. A bad guard
  /// leaves even the first direct statement in its original logical frame.
  public PhysicalLoopBodyPlan materializePhysicalLoopBodyProducts(
    long statementCount,
    borrow mut words statements,
    long valueCount,
    borrow mut words values,
    borrow mut words positions,
    borrow mut words starts,
    long bodyCount,
    borrow mut words bodies,
    long nestedCount,
    borrow mut words guards
  ) {
    assert(-1 < statementCount);
    assert(statementCount < ROWS + 1);
    assert(bufferLength(statements) == LOOP_STATEMENT_ROWS);
    assert(-1 < valueCount);
    assert(valueCount < LOOP_VALUE_COUNT_LIMIT + 1);
    assert(bufferLength(values) == LOOP_VALUE_ROWS);
    assert(bufferLength(positions) == LOOP_VALUE_COUNT_LIMIT);
    assert(bufferLength(starts) == ROWS);
    assert(-1 < bodyCount);
    assert(bodyCount < ROWS + 1);
    assert(bufferLength(bodies) == BODY_ROWS);
    assert(-1 < nestedCount);
    assert(nestedCount < ROWS + 1);
    assert(bufferLength(guards) == NESTED_ROWS);

    region scratch = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 3);
    words slots = allocate(scratch, OWNERS * LOCALS);
    words direct = allocate(scratch, 3 * ROWS);
    words nested = allocate(scratch, 3 * ROWS);
    PhysicalLoopBodyPlan plan = new PhysicalLoopBodyPlan(0, 0, -1, -1, VALUE, false);
    if (indexValues(valueCount, values, positions, slots)) {
      plan = stage(
        statementCount,
        statements,
        starts,
        bodyCount,
        bodies,
        nestedCount,
        guards,
        slots,
        direct,
        nested
      );
    }

    if (plan.valid) {
      publish(
        bodyCount,
        direct,
        bodies,
        BODY_LOCAL_BASE_ROW,
        BODY_OPCODE_ROW,
        BODY_OPERAND_ROW
      );
      publish(
        nestedCount,
        nested,
        guards,
        NESTED_CONDITION_LOCAL_ROW,
        NESTED_CONDITION_LITERAL_ROW,
        NESTED_LOCAL_BASE_ROW
      );
    }

    drop(nested);
    drop(direct);
    drop(slots);
    drop(scratch);
    return plan;
  }
}
