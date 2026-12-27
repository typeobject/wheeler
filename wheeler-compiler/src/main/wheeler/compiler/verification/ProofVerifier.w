//! Checks proof records against the final function and circuit tables.

module wheeler.compiler.proof_verifier;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.circuit_proofs;
import wheeler.compiler.closure.generated_inverse_products;
import wheeler.compiler.instruction_verifier;
import wheeler.compiler.opcodes;
import wheeler.compiler.proof_rules;
import wheeler.compiler.static_step_opcodes;
import wheeler.core.encoding.binary;

classical class ProofVerifier {
  private boolean differs(long left, long right) {
    if (left < right) {
      return true;
    }

    return right < left;
  }

  private long instructionCount(borrow byteview artifact, long start, long length) {
    long cursor = start;
    long end = start + length;
    long count = 0;
    while (cursor < end) limit MAX_CODE_INSTRUCTIONS {
      if (end - cursor < 8) {
        return -1;
      }

      long instructionLength = readUnsigned(artifact, cursor + 4, 4);
      if (instructionLength < 8) {
        return -1;
      }

      if (end < cursor + instructionLength) {
        return -1;
      }

      cursor += instructionLength;
      count += 1;
    }

    if (differs(cursor, end)) {
      return -1;
    }

    return count;
  }

  private long instructionCursor(borrow byteview artifact, long start, long target) {
    long cursor = start;
    long index = 0;
    while (index < target) limit MAX_CODE_INSTRUCTIONS {
      cursor += readUnsigned(artifact, cursor + 4, 4);
      index += 1;
    }

    return cursor;
  }

  private boolean instructionPayloadsEqual(borrow byteview artifact, long forward, long inverse) {
    long forwardLength = readUnsigned(artifact, forward + 4, 4);
    if (differs(forwardLength, readUnsigned(artifact, inverse + 4, 4))) {
      return false;
    }

    long offset = 2;
    while (offset < forwardLength) limit 40 {
      if (differs(artifact[forward + offset], artifact[inverse + offset])) {
        return false;
      }

      offset += 1;
    }

    return true;
  }

  private long verifyGeneratedInverse(borrow byteview artifact, long descriptor, long codeOffset) {
    long flags = readUnsigned(artifact, descriptor + 8, 4);
    long returnOpcode = OPCODE_RETURN;
    if (flags == 13) {
      returnOpcode = OPCODE_RETURN_RESULT_SLOT;
    }

    long forwardOffset = readUnsigned(artifact, descriptor + 12, 4);
    long forwardLength = readUnsigned(artifact, descriptor + 16, 4);
    long inverseOffset = readUnsigned(artifact, descriptor + 20, 4);
    long inverseLength = readUnsigned(artifact, descriptor + 24, 4);
    long forwardStart = codeOffset + forwardOffset;
    long inverseStart = codeOffset + inverseOffset;
    long forwardCount = instructionCount(artifact, forwardStart, forwardLength);
    if (forwardCount < 1) {
      return 0;
    }

    long forwardReturn = instructionCursor(artifact, forwardStart, forwardCount - 1);
    if (differs(readUnsigned(artifact, forwardReturn, 2), returnOpcode)) {
      return 0;
    }

    long inverseCursor = inverseStart;
    long inverseIndex = 0;
    while (inverseIndex < forwardCount - 1) limit MAX_CODE_INSTRUCTIONS {
      long forwardIndex = forwardCount - 2 - inverseIndex;
      long forwardCursor = instructionCursor(artifact, forwardStart, forwardIndex);
      long expected = inverseGeneratedOpcode(readUnsigned(artifact, forwardCursor, 2));
      if (expected < 0) {
        return 0;
      }

      if (differs(readUnsigned(artifact, inverseCursor, 2), expected)) {
        return 0;
      }

      if (instructionPayloadsEqual(artifact, forwardCursor, inverseCursor)) {} else {
        return 0;
      }

      inverseCursor += readUnsigned(artifact, inverseCursor + 4, 4);
      inverseIndex += 1;
    }

    if (differs(readUnsigned(artifact, inverseCursor, 2), returnOpcode)) {
      return 0;
    }

    inverseCursor += readUnsigned(artifact, inverseCursor + 4, 4);
    if (differs(inverseCursor, inverseStart + inverseLength)) {
      return 0;
    }

    return 1;
  }

  /// Check the same step rule on the original body and its final layout.
  /// The caller passes the code window for one direction of one function.
  public long straightLineInstructionCount(borrow byteview artifact, long start, long length) {
    if (start < 0) {
      return -1;
    }

    if (length < 0) {
      return -1;
    }

    if (bufferLength(artifact) - start < length) {
      return -1;
    }

    long cursor = start;
    long end = start + length;
    long count = 0;
    while (cursor < end) limit MAX_CODE_INSTRUCTIONS {
      if (end - cursor < 8) {
        return -1;
      }

      long opcode = readUnsigned(artifact, cursor, 2);
      if (staticStepOpcodeAllowed(opcode) == false) {
        return -1;
      }

      long instructionLength = readUnsigned(artifact, cursor + 4, 4);
      if (instructionLength < 8) {
        return -1;
      }

      if (end < cursor + instructionLength) {
        return -1;
      }

      cursor += instructionLength;
      count += 1;
    }

    if (differs(cursor, end)) {
      return -1;
    }

    return count;
  }

  private boolean validFunctionClaim(
    borrow byteview artifact,
    FunctionTables tables,
    long maxSteps,
    long row
  ) {
    long subject = readUnsigned(artifact, row + 12, 4);
    if (tables.count < subject + 1) {
      return false;
    }

    long rule = readUnsigned(artifact, row + 8, 4);
    long argument = readSigned(artifact, row + 16);
    long descriptor = tables.functions + 4 + subject * DESCRIPTOR_BYTES;
    if (rule == PROOF_GENERATED_INVERSE) {
      // Bit zero marks every inverse-bearing form. The descriptor pass
      // has already checked the flag combinations and both code ranges.
      if (readUnsigned(artifact, descriptor + 8, 4) % 2 == 0) {
        return false;
      }

      if (argument != -1) {
        return false;
      }

      return verifyGeneratedInverse(artifact, descriptor, tables.code) == 1;
    }

    if (rule != PROOF_STATIC_STEP_BOUND) {
      return false;
    }

    if (argument < 1) {
      return false;
    }

    if (maxSteps < argument) {
      return false;
    }

    long forward = readUnsigned(artifact, descriptor + 12, 4);
    long length = readUnsigned(artifact, descriptor + 16, 4);
    long steps = straightLineInstructionCount(artifact, tables.code + forward, length);
    if (steps < 0) {
      return false;
    }

    return steps < argument + 1;
  }

  private long checkedCount(borrow byteview artifact, Section proofs) {
    long proofCount = readUnsigned(artifact, proofs.start, 4);
    if (proofCount < 1) {
      return 0;
    }

    if (4096 < proofCount) {
      return 0;
    }

    if (differs(proofs.length, 4 + proofCount * 24)) {
      return 0;
    }

    return proofCount;
  }

  private long checkedName(borrow byteview artifact, long strings, long index, long row) {
    if (readUnsigned(artifact, row, 4) != index) {
      return -1;
    }

    long name = readUnsigned(artifact, row + 4, 4);
    if (strings < name + 1) {
      return -1;
    }

    return name;
  }

  /// Interpreter admission must leave the buffer and region tables intact.
  /// Look back over the names in the original certificate window.
  public long verifyClassicalProofs(
    borrow byteview artifact,
    Section proofs,
    FunctionTables tables,
    long maxSteps
  ) {
    long count = checkedCount(artifact, proofs);
    if (count == 0) {
      return 0;
    }

    long index = 0;
    while (index < count) limit 4096 {
      long row = proofs.start + 4 + index * 24;
      long name = checkedName(artifact, tables.strings, index, row);
      if (name < 0) {
        return 0;
      }

      if (validFunctionClaim(artifact, tables, maxSteps, row) == false) {
        return 0;
      }

      long previous = proofs.start + 4;
      while (previous < row) limit 4096 {
        if (readUnsigned(artifact, previous + 4, 4) == name) {
          return 0;
        }

        previous += 24;
      }

      index += 1;
    }

    return 1;
  }

  /// The first scratch column marks names across both subject namespaces.
  public long verifyIndexedProofs(
    borrow byteview artifact,
    Section proofs,
    FunctionTables tables,
    long maxSteps,
    long circuits,
    borrow mut words scratch
  ) {
    long count = checkedCount(artifact, proofs);
    if (count == 0) {
      return 0;
    }

    long index = 0;
    while (index < count) limit 4096 {
      long row = proofs.start + 4 + index * 24;
      long name = checkedName(artifact, tables.strings, index, row);
      if (name < 0) {
        return 0;
      }

      if (scratch[name] == 3) {
        return 0;
      }

      set(scratch, name, 3);
      long rule = readUnsigned(artifact, row + 8, 4);
      boolean circuit = rule == PROOF_GENERATED_ADJOINT;
      if (rule == PROOF_CIRCUIT_EQUIVALENCE) {
        circuit = true;
      }

      if (circuit) {
        long subject = readUnsigned(artifact, row + 12, 4);
        long argument = readSigned(artifact, row + 16);
        if (
          validCircuitClaim(artifact, scratch, circuits, rule, subject, argument) == false
        ) {
          return 0;
        }
      } else {
        if (validFunctionClaim(artifact, tables, maxSteps, row) == false) {
          return 0;
        }
      }

      index += 1;
    }

    return 1;
  }
}
