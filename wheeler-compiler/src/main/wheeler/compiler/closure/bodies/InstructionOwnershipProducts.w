//! Derives owner and nonescaping loan events from canonical instructions.

module wheeler.compiler.closure.instruction_ownership_products;

import wheeler.compiler.closure.source_ownership_products;
import wheeler.compiler.instruction_forms;
import wheeler.compiler.storage_opcodes;
import wheeler.core.encoding.binary;

classical class InstructionOwnershipProducts {
  private const long EVENTS = 8192;
  private const long INSTRUCTIONS = 4096;
  private const long OPERAND_BYTES = 2 * INSTRUCTIONS * 8;
  private const long COORDINATE_ROWS = 4 * EVENTS;
  private const long COORDINATE_BYTES = COORDINATE_ROWS * 8;

  /// Reports one complete ownership coordinate join.
  public record OwnershipCoordinatePlan(long eventCount, boolean valid) {}

  private long eventKind(long opcode) {
    if (opcode == OPCODE_OWNED_MOVE) {
      return 1;
    }

    if (opcode == OPCODE_UTF8_BORROW) {
      return 2;
    }

    if (opcode == OPCODE_MAP_BORROW) {
      return 2;
    }

    if (opcode == OPCODE_BUFFER_BORROW) {
      return 2;
    }

    if (opcode == OPCODE_REGION_BORROW) {
      return 2;
    }

    if (opcode == OPCODE_BUFFER_DROP) {
      return 4;
    }

    if (opcode == OPCODE_REGION_DROP) {
      return 4;
    }

    if (opcode == OPCODE_RECORD_NEW) {
      return 5;
    }

    if (opcode == OPCODE_VARIANT_NEW) {
      return 5;
    }

    if (opcode == OPCODE_ARRAY_NEW) {
      return 5;
    }

    if (opcode == OPCODE_SLICE_NEW) {
      return 5;
    }

    if (opcode == OPCODE_REGION_NEW) {
      return 5;
    }

    if (opcode == OPCODE_WORDS_ALLOC) {
      return 5;
    }

    if (opcode == OPCODE_BYTES_ALLOC) {
      return 5;
    }

    if (opcode == OPCODE_MAP_ALLOC) {
      return 5;
    }

    if (opcode == OPCODE_UTF8_FREEZE) {
      return 5;
    }

    return 0;
  }

  // A local fits in the low byte. Checking the other seven bytes directly
  // also rejects unsigned operands too large to decode as a signed word.
  private long slot(borrow byteview code, long start) {
    long byteIndex = 1;
    while (byteIndex < 8) limit 7 {
      assert(code[start + byteIndex] == 0);
      byteIndex += 1;
    }

    return code[start];
  }

  // Check the index against the selected artifact before using its opcode
  // to decide which operands carry local slots. Non-events must agree too.
  // A forged opcode could otherwise hide an ownership transfer.
  private void decode(
    borrow byteview code,
    long row,
    borrow mut words rows,
    borrow mut words slots
  ) {
    long owner = rows[row];
    long direction = rows[INSTRUCTIONS + row];
    assert(-1 < owner);
    assert(owner < 64);
    assert(-1 < direction);
    assert(direction < 2);
    if (0 < row) {
      long previous = rows[row - 1] * 2 + rows[INSTRUCTIONS + row - 1];
      assert(previous < owner * 2 + direction + 1);
    }

    long start = rows[2 * INSTRUCTIONS + row];
    long opcode = rows[3 * INSTRUCTIONS + row];
    long operands = expectedOperandCount(opcode);
    assert(-1 < operands);
    long length = 8 + 8 * operands;
    assert(rows[4 * INSTRUCTIONS + row] == operands);
    assert(rows[5 * INSTRUCTIONS + row] == length);
    assert(-1 < start);
    assert(length < bufferLength(code) - start + 1);
    assert(readUnsigned(code, start, 2) == opcode);
    assert(readUnsigned(code, start + 2, 2) == operands);
    assert(readUnsigned(code, start + 4, 4) == length);

    long kind = eventKind(opcode);
    if (0 < kind) {
      long destination = slot(code, start + 8);
      long source = -1;
      if (kind < 3) {
        source = slot(code, start + 16);
      }

      if (kind == 4) {
        source = destination;
        destination = -1;
      }

      set(slots, row, destination);
      set(slots, INSTRUCTIONS + row, source);
    }
  }

  private void writeEvent(
    borrow mut words events,
    long row,
    long kind,
    long instruction,
    long function,
    long destination,
    long source
  ) {
    set(events, row, kind);
    set(events, EVENTS + row, instruction);
    set(events, 2 * EVENTS + row, function);
    set(events, 3 * EVENTS + row, destination);
    set(events, 4 * EVENTS + row, source);
  }

  // Events for one function form a contiguous run. Walk just that run back
  // to release loans in reverse order. Save its end before appending releases
  // so the walk never visits the rows it writes.
  private long release(borrow mut words events, long first, long end, long boundary) {
    long next = end;
    long row = end;
    while (first < row) limit INSTRUCTIONS {
      row -= 1;
      if (events[row] == 2) {
        writeEvent(
          events,
          next,
          3,
          boundary,
          events[2 * EVENTS + row],
          events[3 * EVENTS + row],
          events[4 * EVENTS + row]
        );
        next += 1;
      }
    }

    return next;
  }

  // Each checked instruction produces at most one event and one release.
  // The 8,192 rows therefore cover even a module of 4,096 borrows.
  private long publish(
    long count,
    borrow mut words rows,
    borrow mut words slots,
    borrow mut words events
  ) {
    long first = 0;
    long next = 0;
    long owner = -1;
    long row = 0;
    while (row < count) limit INSTRUCTIONS {
      if (rows[row] != owner) {
        next = release(events, first, next, row);
        first = next;
        owner = rows[row];
      }

      long kind = eventKind(rows[3 * INSTRUCTIONS + row]);
      if (0 < kind) {
        writeEvent(events, next, kind, row, owner, slots[row], slots[INSTRUCTIONS + row]);
        next += 1;
      }

      row += 1;
    }

    return release(events, first, next, count);
  }

  private void requireTables(long count, borrow mut words rows, borrow mut words events) {
    assert(-1 < count);
    assert(count < INSTRUCTIONS + 1);
    assert(bufferLength(rows) == 6 * INSTRUCTIONS);
    assert(bufferLength(events) == 5 * EVENTS);
  }

  /// Publishes instruction-ordered events and function-boundary loan releases.
  public long deriveInstructionOwnershipProducts(
    borrow byteview artifact,
    long instructionCount,
    borrow mut words instructionRows,
    borrow mut words eventRows
  ) {
    requireTables(instructionCount, instructionRows, eventRows);
    region scratch = new region(OPERAND_BYTES, 1);
    words slots = allocate(scratch, 2 * INSTRUCTIONS);
    long row = 0;
    while (row < instructionCount) limit INSTRUCTIONS {
      decode(artifact, row, instructionRows, slots);
      row += 1;
    }

    long count = publish(instructionCount, instructionRows, slots, eventRows);
    drop(slots);
    drop(scratch);
    return count;
  }

  /// Publishes events from a two-artifact composed instruction view.
  public long deriveComposedInstructionOwnershipProducts(
    borrow byteview primitiveArtifact,
    borrow byteview supplementalArtifact,
    long instructionCount,
    borrow mut words instructionRows,
    borrow mut words artifactSelectors,
    borrow mut words eventRows
  ) {
    requireTables(instructionCount, instructionRows, eventRows);
    assert(bufferLength(artifactSelectors) == INSTRUCTIONS);
    region scratch = new region(OPERAND_BYTES, 1);
    words slots = allocate(scratch, 2 * INSTRUCTIONS);
    long row = 0;
    while (row < instructionCount) limit INSTRUCTIONS {
      if (artifactSelectors[row] == 0) {
        decode(primitiveArtifact, row, instructionRows, slots);
      } else {
        assert(artifactSelectors[row] == 1);
        decode(supplementalArtifact, row, instructionRows, slots);
      }

      row += 1;
    }

    long count = publish(instructionCount, instructionRows, slots, eventRows);
    drop(slots);
    drop(scratch);
    return count;
  }

  private boolean stage(
    long count,
    long instructionCount,
    borrow mut words events,
    borrow mut words statements,
    borrow mut words planned,
    borrow mut words coordinates
  ) {
    long row = 0;
    while (row < count) limit EVENTS {
      long kind = events[row];
      long instruction = events[EVENTS + row];
      long function = events[2 * EVENTS + row];
      long destination = events[3 * EVENTS + row];
      long source = events[4 * EVENTS + row];
      if (
        !validOwnershipEvent(
          kind,
          instruction,
          instructionCount,
          function,
          destination,
          source
        )
      ) {
        return false;
      }

      // A release belongs to the preceding function. Never index through
      // the boundary into the next function or past the final instruction.
      long statement = -1;
      long position = instruction;
      if (kind != 3) {
        statement = statements[instruction];
        position = planned[instruction];
        if (statement < 0) {
          return false;
        }

        if (INSTRUCTIONS - 1 < statement) {
          return false;
        }

        if (position < 0) {
          return false;
        }

        if (32767 < position) {
          return false;
        }
      }

      set(coordinates, row, statement);
      set(coordinates, EVENTS + row, position);
      set(coordinates, 2 * EVENTS + row, destination);
      set(coordinates, 3 * EVENTS + row, source);
      row += 1;
    }

    return true;
  }

  /// Binds source effects to planned statements, instructions, and locals atomically.
  public OwnershipCoordinatePlan bindInstructionOwnershipCoordinates(
    long eventCount,
    long instructionCount,
    borrow mut words eventRows,
    borrow mut words instructionStatements,
    borrow mut words instructionPlannedRows,
    borrow mut words coordinateRows
  ) {
    assert(-1 < eventCount);
    assert(eventCount < EVENTS + 1);
    assert(-1 < instructionCount);
    assert(instructionCount < INSTRUCTIONS + 1);
    assert(bufferLength(eventRows) == 5 * EVENTS);
    assert(bufferLength(instructionStatements) == INSTRUCTIONS);
    assert(bufferLength(instructionPlannedRows) == INSTRUCTIONS);
    assert(bufferLength(coordinateRows) == COORDINATE_ROWS);

    region scratch = new region(COORDINATE_BYTES, 1);
    words staged = allocate(scratch, COORDINATE_ROWS);
    if (
      !stage(
        eventCount,
        instructionCount,
        eventRows,
        instructionStatements,
        instructionPlannedRows,
        staged
      )
    ) {
      drop(staged);
      drop(scratch);
      return new OwnershipCoordinatePlan(0, false);
    }

    OwnershipCoordinatePlan result = new OwnershipCoordinatePlan(eventCount, true);
    publishOwnershipCoordinates(eventCount, staged, coordinateRows);
    drop(staged);
    drop(scratch);
    return result;
  }

  /// Requires source and decoded ownership coordinates to agree exactly.
  public boolean ownershipCoordinatesAgree(
    long eventCount,
    borrow mut words sourceCoordinates,
    borrow mut words decodedCoordinates
  ) {
    assert(-1 < eventCount);
    assert(eventCount < EVENTS + 1);
    assert(bufferLength(sourceCoordinates) == COORDINATE_ROWS);
    assert(bufferLength(decodedCoordinates) == COORDINATE_ROWS);

    long column = 0;
    while (column < COORDINATE_ROWS) limit 4 {
      long row = 0;
      while (row < eventCount) limit EVENTS {
        if (sourceCoordinates[column + row] != decodedCoordinates[column + row]) {
          return false;
        }

        row += 1;
      }

      column += EVENTS;
    }

    return true;
  }
}
