//! Checks the circuit and workflow sections against the final function table.

module wheeler.compiler.quantum_verifier;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.instruction_verifier;
import wheeler.compiler.quantum_forms;
import wheeler.core.encoding.binary;

classical class QuantumVerifier {
  /// Circuit offsets follow one mark per name in the current table.
  public const long CIRCUIT_ROWS = MAX_ARTIFACT_NAMES;
  private const long MAX_QUBITS = 62;
  private const long MEASURED = CIRCUIT_ROWS + MAX_CLOSURE_FUNCTIONS;
  private const long RESULTS = MEASURED + MAX_QUBITS;
  private const long MAX_RESULTS = 4096;
  /// Keep circuit offsets through proof checking. Reuse the measurement
  /// columns each time the verifier enters a circuit.
  public const long QUANTUM_WORDS = RESULTS + MAX_RESULTS;
  private const long EXPONENT = 0x7ff0000000000000;

  private boolean index(long value, long count) {
    if (value < 0) {
      return false;
    }

    return value < count;
  }

  private boolean fits(long value, long width) {
    if (value < 0) {
      return false;
    }

    long remaining = value;
    long bits = 0;
    while (bits < width) limit MAX_QUBITS {
      remaining = remaining / 2;
      bits += 1;
    }

    return remaining == 0;
  }

  private long flags(borrow byteview artifact, FunctionTables tables, long id) {
    if (index(id, tables.count) == false) {
      return -1;
    }

    return readUnsigned(artifact, tables.functions + 12 + id * DESCRIPTOR_BYTES, 4);
  }

  // A condition consumes an earlier observation. Reset makes a qubit
  // available again but never frees the observation's slot.
  private boolean assigned(borrow mut words scratch, long count, long slot) {
    long row = 0;
    while (row < count) limit MAX_RESULTS {
      if (scratch[RESULTS + row] == slot) {
        return true;
      }

      row += 1;
    }

    return false;
  }

  private boolean measure(
    borrow mut words scratch,
    long slots,
    long slot,
    long bit,
    long width
  ) {
    if (index(bit, width) == false) {
      return false;
    }

    if (scratch[MEASURED + bit] != 0) {
      return false;
    }

    if (index(slot, 2147483648) == false) {
      return false;
    }

    if (slots == MAX_RESULTS) {
      return false;
    }

    if (assigned(scratch, slots, slot)) {
      return false;
    }

    set(scratch, RESULTS + slots, slot);
    set(scratch, MEASURED + bit, 1);
    return true;
  }

  private boolean gateValid(
    borrow byteview artifact,
    borrow mut words scratch,
    long start,
    long fields,
    long width,
    boolean conditional
  ) {
    long gate = readSigned(artifact, start);
    if (fields != gateFields(gate)) {
      return false;
    }

    long first = readSigned(artifact, start + 8);
    if (index(first, width) == false) {
      return false;
    }

    if (scratch[MEASURED + first] != 0) {
      return false;
    }

    if (GATE_PHASE < gate) {
      long second = readSigned(artifact, start + 16);
      if (index(second, width) == false) {
        return false;
      }

      if (first == second) {
        return false;
      }

      if (scratch[MEASURED + second] != 0) {
        return false;
      }
    }

    if (gateAngle(gate)) {
      if (conditional) {
        return false;
      }

      long angle = readSigned(artifact, start + 8 * (fields - 1));
      return(angle & EXPONENT) != EXPONENT;
    }

    return true;
  }

  // Return the next circuit header. A negative result stops the directory
  // walk before a bad field count can become the next operation's offset.
  private long circuitEnd(
    borrow byteview artifact,
    FunctionTables tables,
    long start,
    long count,
    long end,
    long width,
    borrow mut words scratch
  ) {
    long bit = 0;
    while (bit < width) limit MAX_QUBITS {
      set(scratch, MEASURED + bit, 0);
      bit += 1;
    }

    long slots = 0;
    long cursor = start;
    boolean dynamic = false;
    long row = 0;
    while (row < count) limit MAX_CLOSURE_INSTRUCTIONS {
      if (end - cursor < 8) {
        return -1;
      }

      long opcode = readUnsigned(artifact, cursor, 4);
      long fields = readUnsigned(artifact, cursor + 4, 4);
      cursor += 8;
      if (fields < 1) {
        return -1;
      }

      if (end - cursor < fields * 8) {
        return -1;
      }

      long first = readSigned(artifact, cursor);
      boolean valid = false;
      if (opcode == Q_GATE) {
        valid = gateValid(artifact, scratch, cursor, fields, width, /* conditional= */ false);
      }

      if (opcode == Q_LIFT) {
        if (dynamic) {
          return -1;
        }

        if (flags(artifact, tables, first) != 3) {
          return -1;
        }

        if (fields == 2) {
          valid = index(readSigned(artifact, cursor + 8), 2);
        }
      }

      // The first preparation marks a dynamic circuit. Any other
      // placement would allow an operation before preparation.
      if (opcode == Q_PREPARE) {
        if (row != 0) {
          return -1;
        }

        dynamic = true;
        if (fields == 1) {
          valid = fits(first, width);
        }
      }

      if (dynamic) {
        if (opcode == Q_MEASURE) {
          if (fields != 2) {
            return -1;
          }

          valid = measure(scratch, slots, readSigned(artifact, cursor + 8), first, width);
          slots += 1;
        }

        if (opcode == Q_RESET) {
          if (index(first, width) == false) {
            return -1;
          }

          set(scratch, MEASURED + first, 0);
          valid = fields == 1;
        }

        if (opcode == Q_CONDITIONAL) {
          if (fields < 4) {
            return -1;
          }

          if (assigned(scratch, slots, first) == false) {
            return -1;
          }

          if (index(readSigned(artifact, cursor + 8), 2)) {
            valid = gateValid(
              artifact,
              scratch,
              cursor + 16,
              fields - 2,
              width,
              /* conditional= */ true
            );
          }
        }
      }

      if (valid == false) {
        return -1;
      }

      cursor += fields * 8;
      row += 1;
    }

    return cursor;
  }

  private boolean stepValid(
    borrow byteview artifact,
    FunctionTables tables,
    long registers,
    long circuits,
    long opcode,
    long first,
    long second
  ) {
    if (opcode == FLOW_PREPARE) {
      if (index(first, readUnsigned(artifact, registers, 4)) == false) {
        return false;
      }

      return fits(second, readUnsigned(artifact, registers + 12 + 12 * first, 4));
    }

    if (opcode == FLOW_MEASURE) {
      if (index(first, readUnsigned(artifact, registers, 4))) {
        return index(second, tables.globals);
      }

      return false;
    }

    if (opcode == FLOW_EXPECT) {
      return index(first, tables.globals);
    }

    if (second != 0) {
      return false;
    }

    if (opcode == FLOW_CALL) {
      return index(first, tables.count);
    }

    if (opcode == FLOW_UNCALL) {
      long target = flags(artifact, tables, first);
      if (target < 0) {
        return false;
      }

      return target % 2 == 1;
    }

    if (opcode == FLOW_COMMIT) {
      return first == 0;
    }

    if (opcode == FLOW_HALT) {
      return first == 0;
    }

    if (opcode == FLOW_APPLY) {
      return index(first, circuits);
    }

    if (opcode == FLOW_UNAPPLY) {
      return index(first, circuits);
    }

    return false;
  }

  private boolean workflowValid(
    borrow byteview artifact,
    FunctionTables tables,
    long registers,
    long circuits
  ) {
    Section workflow = sectionAt(artifact, 6);
    long steps = readUnsigned(artifact, workflow.start, 4);
    if (steps < 1) {
      return false;
    }

    if (MAX_CLOSURE_INSTRUCTIONS < steps) {
      return false;
    }

    if (workflow.length != 4 + 32 * steps) {
      return false;
    }

    long row = 0;
    while (row < steps) limit MAX_CLOSURE_INSTRUCTIONS {
      long cursor = workflow.start + 4 + 32 * row;
      // Reading the reserved half with the opcode rejects nonzero padding.
      long opcode = readSigned(artifact, cursor);
      if ((opcode == FLOW_HALT) != (row + 1 == steps)) {
        return false;
      }

      if (readSigned(artifact, cursor + 24) != 0) {
        return false;
      }

      long first = readSigned(artifact, cursor + 8);
      long second = readSigned(artifact, cursor + 16);
      if (
        stepValid(artifact, tables, registers, circuits, opcode, first, second) == false
      ) {
        return false;
      }

      row += 1;
    }

    return true;
  }

  private boolean namedRow(
    borrow byteview artifact,
    FunctionTables tables,
    borrow mut words scratch,
    long cursor,
    long row,
    long kind
  ) {
    if (readUnsigned(artifact, cursor, 4) != row) {
      return false;
    }

    long name = readUnsigned(artifact, cursor + 4, 4);
    if (tables.strings < name + 1) {
      return false;
    }

    // Register and circuit names have separate namespaces. A later
    // table can overwrite the marks from the previous one.
    if (scratch[name] == kind) {
      return false;
    }

    set(scratch, name, kind);
    return true;
  }

  /// Return the number of checked circuit headers or -1 on rejection.
  public long verifiedCircuitCount(
    borrow byteview artifact,
    FunctionTables tables,
    borrow mut words scratch
  ) {
    Section quantum = sectionAt(artifact, 7);
    long registers = readUnsigned(artifact, quantum.start, 4);
    if (registers < 1) {
      return -1;
    }

    if (quantum.length < 8 + registers * 12) {
      return -1;
    }

    if (MAX_ARTIFACT_NAMES < registers) {
      return -1;
    }

    long cursor = quantum.start + 4;
    long row = 0;
    while (row < registers) limit MAX_ARTIFACT_NAMES {
      if (namedRow(artifact, tables, scratch, cursor, row, /* kind= */ 1) == false) {
        return -1;
      }

      long bits = readUnsigned(artifact, cursor + 8, 4);
      if (index(bits - 1, MAX_QUBITS) == false) {
        return -1;
      }

      cursor += 12;
      row += 1;
    }

    long circuits = readUnsigned(artifact, cursor, 4);
    if (MAX_CLOSURE_FUNCTIONS < circuits) {
      return -1;
    }

    cursor += 4;
    long end = quantum.start + quantum.length;
    long total = 0;
    row = 0;
    while (row < circuits) limit MAX_CLOSURE_FUNCTIONS {
      if (end - cursor < 16) {
        return -1;
      }

      if (namedRow(artifact, tables, scratch, cursor, row, /* kind= */ 2) == false) {
        return -1;
      }

      long register = readUnsigned(artifact, cursor + 8, 4);
      if (registers < register + 1) {
        return -1;
      }

      long count = readUnsigned(artifact, cursor + 12, 4);
      total += count;
      if (MAX_CLOSURE_INSTRUCTIONS < total) {
        return -1;
      }

      set(scratch, CIRCUIT_ROWS + row, cursor);

      long width = readUnsigned(artifact, quantum.start + 12 + 12 * register, 4);
      cursor = circuitEnd(artifact, tables, cursor + 16, count, end, width, scratch);
      if (cursor < 0) {
        return -1;
      }

      row += 1;
    }

    if (cursor != end) {
      return -1;
    }

    if (workflowValid(artifact, tables, quantum.start, circuits) == false) {
      return -1;
    }

    return circuits;
  }
}
