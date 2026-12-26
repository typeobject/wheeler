//! Emits closure-ordered instruction bytes with source-local call rebasing.

module wheeler.compiler.closure.linked_instruction_code;

import wheeler.compiler.closure.source_call_relocation_link_products;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.core.encoding.binary;

classical class LinkedInstructionCode {
  private const long CLOSURE_FUNCTION_ROWS = 49152;
  private const long CLOSURE_INSTRUCTION_ROWS = 917504;
  private const long MAX_ARTIFACT_BYTES = 16777216;
  private const long MAX_ARTIFACTS = 512;
  private const long MAX_IMPORTED_RELOCATIONS = 65536;
  private const long MAX_MODULES = 512;
  private const long RELOCATION_ROWS = 131072;

  private void copyInstruction(
    borrow byteview archive,
    long start,
    long length,
    borrow mut bytes output,
    long cursor
  ) {
    long offset = 0;
    while (offset < length) limit 520 {
      setByte(output, cursor + offset, archive[start + offset]);
      offset += 1;
    }
  }

  private void writeSigned(long value, borrow mut bytes output, long cursor) {
    assert(writeSignedLittleEndian(output, cursor, value, 8) == cursor + 8);
  }

  /// Rewrites imported call operands at a caller-selected code-section offset.
  public void rewriteImportedInstructionTargetsAt(
    long functionCount,
    long instructionCount,
    borrow mut words closureInstructionRows,
    long relocationCount,
    borrow mut words relocationRows,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(-1 < outputStart);
    assert(-1 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(-1 < instructionCount);
    assert(instructionCount < MAX_CLOSURE_INSTRUCTIONS + 1);
    assert(bufferLength(closureInstructionRows) == CLOSURE_INSTRUCTION_ROWS);
    assert(-1 < relocationCount);
    assert(relocationCount < MAX_IMPORTED_RELOCATIONS + 1);
    assert(bufferLength(relocationRows) == RELOCATION_ROWS);
    assert(outputStart < bufferLength(output) + 1);

    long relocation = 0;
    long previousInstruction = -1;
    while (relocation < relocationCount) limit MAX_IMPORTED_RELOCATIONS {
      long instruction = relocationRows[relocation];
      long target = relocationRows[65536 + relocation];
      assert(previousInstruction < instruction);
      assert(instruction < instructionCount);
      assert(-1 < target);
      assert(target < functionCount);
      assert(isLinkedCall(closureInstructionRows[524288 + instruction]));
      previousInstruction = instruction;
      relocation += 1;
    }

    long outputCursor = outputStart;
    long instructionCursor = 0;
    relocation = 0;
    while (instructionCursor < instructionCount) limit MAX_CLOSURE_INSTRUCTIONS {
      if (relocation < relocationCount) {
        if (relocationRows[relocation] == instructionCursor) {
          writeSigned(relocationRows[65536 + relocation], output, outputCursor + 8);
          relocation += 1;
        }
      }

      outputCursor += closureInstructionRows[786432 + instructionCursor];
      assert(outputCursor < bufferLength(output) + 1);
      instructionCursor += 1;
    }

    assert(relocation == relocationCount);
  }

  /// Rewrites imported targets in the historical fixed-width code buffer.
  public void rewriteImportedInstructionTargets(
    long functionCount,
    long instructionCount,
    borrow mut words closureInstructionRows,
    long relocationCount,
    borrow mut words relocationRows,
    borrow mut bytes output
  ) {
    assert(bufferLength(output) == MAX_LINKED_CODE_BYTES);
    rewriteImportedInstructionTargetsAt(
      functionCount,
      instructionCount,
      closureInstructionRows,
      relocationCount,
      relocationRows,
      output,
      /* outputStart= */ 0
    );
  }

  // The source window is relative to an artifact, which is itself a window
  // in the archive. Check both before copying into the shared code section.
  private long instructionWidth(
    long archiveBytes,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words rows,
    long instruction,
    long used
  ) {
    long rank = rows[262144 + instruction];
    assert(-1 < rank);
    assert(rank < MAX_ARTIFACTS);
    long base = starts[rank];
    long length = lengths[rank];
    assert(-1 < base);
    assert(-1 < length);
    assert(length < archiveBytes - base + 1);

    long start = rows[393216 + instruction];
    long width = rows[786432 + instruction];
    assert(-1 < start);
    assert(7 < width);
    assert(width < 521);
    assert(width < length - start + 1);
    assert(width < MAX_LINKED_CODE_BYTES - used + 1);
    if (isLinkedCall(rows[524288 + instruction])) {
      assert(15 < width);
    }

    return width;
  }

  /// Emits one linked code-section product at a caller-selected section offset.
  public long emitLinkedInstructionCodeAt(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words artifactStarts,
    borrow mut words artifactLengths,
    long functionCount,
    long instructionCount,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    borrow mut words closureFunctionRows,
    borrow mut words closureInstructionRows,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(-1 < outputStart);
    assert(-1 < archiveBytes);
    assert(archiveBytes < MAX_ARTIFACT_BYTES + 1);
    assert(archiveBytes < bufferLength(archive) + 1);
    assert(bufferLength(artifactStarts) == MAX_ARTIFACTS);
    assert(bufferLength(artifactLengths) == MAX_ARTIFACTS);
    assert(-1 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(-1 < instructionCount);
    assert(instructionCount < MAX_CLOSURE_INSTRUCTIONS + 1);
    assert(bufferLength(moduleFirstFunctions) == MAX_MODULES);
    assert(bufferLength(moduleFunctionCounts) == MAX_MODULES);
    assert(bufferLength(closureFunctionRows) == CLOSURE_FUNCTION_ROWS);
    assert(bufferLength(closureInstructionRows) == CLOSURE_INSTRUCTION_ROWS);
    assert(outputStart < bufferLength(output) + 1);

    long outputBytes = 0;
    long previousFunction = -1;
    long instruction = 0;
    while (instruction < instructionCount) limit MAX_CLOSURE_INSTRUCTIONS {
      long function = closureInstructionRows[instruction];
      assert(-1 < function);
      assert(function < functionCount);
      assert(previousFunction < function + 1);
      previousFunction = function;
      outputBytes += instructionWidth(
        archiveBytes,
        artifactStarts,
        artifactLengths,
        closureInstructionRows,
        instruction,
        outputBytes
      );
      instruction += 1;
    }

    assert(outputBytes < bufferLength(output) - outputStart + 1);
    long outputCursor = outputStart;
    instruction = 0;
    while (instruction < instructionCount) limit MAX_CLOSURE_INSTRUCTIONS {
      long selectedFunction = closureInstructionRows[instruction];
      long selectedArtifact = closureInstructionRows[262144 + instruction];
      long selectedStart = artifactStarts[selectedArtifact] + closureInstructionRows[393216
        + instruction];
      long selectedLength = closureInstructionRows[786432 + instruction];
      copyInstruction(archive, selectedStart, selectedLength, output, outputCursor);

      long selectedOpcode = closureInstructionRows[524288 + instruction];
      if (isLinkedCall(selectedOpcode)) {
        long moduleOwner = closureFunctionRows[selectedFunction];
        assert(-1 < moduleOwner);
        assert(moduleOwner < MAX_MODULES);
        long localTarget = readUnsigned(archive, selectedStart + 8, 8);
        assert(localTarget < moduleFunctionCounts[moduleOwner]);
        long linkedTarget = moduleFirstFunctions[moduleOwner] + localTarget;
        assert(linkedTarget < functionCount);
        writeSigned(linkedTarget, output, outputCursor + 8);
      }

      outputCursor += selectedLength;
      instruction += 1;
    }

    assert(outputCursor == outputStart + outputBytes);
    return outputBytes;
  }

  /// Emits code whose call operands already carry final closure function rows.
  public long emitResolvedLinkedInstructionCodeAt(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words artifactStarts,
    borrow mut words artifactLengths,
    long functionCount,
    long instructionCount,
    borrow mut words closureInstructionRows,
    borrow mut words resolvedCallTargets,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(-1 < outputStart);
    assert(-1 < archiveBytes);
    assert(archiveBytes < MAX_ARTIFACT_BYTES + 1);
    assert(archiveBytes < bufferLength(archive) + 1);
    assert(bufferLength(artifactStarts) == MAX_ARTIFACTS);
    assert(bufferLength(artifactLengths) == MAX_ARTIFACTS);
    assert(-1 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(-1 < instructionCount);
    assert(instructionCount < MAX_CLOSURE_INSTRUCTIONS + 1);
    assert(bufferLength(closureInstructionRows) == CLOSURE_INSTRUCTION_ROWS);
    assert(bufferLength(resolvedCallTargets) == MAX_CLOSURE_INSTRUCTIONS);
    assert(outputStart < bufferLength(output) + 1);

    long outputBytes = 0;
    long instruction = 0;
    while (instruction < instructionCount) limit MAX_CLOSURE_INSTRUCTIONS {
      long instructionLength = instructionWidth(
        archiveBytes,
        artifactStarts,
        artifactLengths,
        closureInstructionRows,
        instruction,
        outputBytes
      );
      if (isLinkedCall(closureInstructionRows[524288 + instruction])) {
        assert(-1 < resolvedCallTargets[instruction]);
        assert(resolvedCallTargets[instruction] < functionCount);
      }

      outputBytes += instructionLength;
      instruction += 1;
    }

    assert(outputBytes < bufferLength(output) - outputStart + 1);
    long outputCursor = outputStart;
    instruction = 0;
    while (instruction < instructionCount) limit MAX_CLOSURE_INSTRUCTIONS {
      long selectedArtifact = closureInstructionRows[262144 + instruction];
      long selectedStart = artifactStarts[selectedArtifact] + closureInstructionRows[393216
        + instruction];
      long selectedLength = closureInstructionRows[786432 + instruction];
      copyInstruction(archive, selectedStart, selectedLength, output, outputCursor);

      if (isLinkedCall(closureInstructionRows[524288 + instruction])) {
        writeSigned(resolvedCallTargets[instruction], output, outputCursor + 8);
      }

      outputCursor += selectedLength;
      instruction += 1;
    }

    assert(outputCursor == outputStart + outputBytes);
    return outputBytes;
  }

  // The source compiler appends stubs after all local functions. A stub
  // must have a matching import identity, including a call to function zero.
  private long moduleTarget(
    borrow byteview artifact,
    long start,
    long first,
    long count,
    long imported
  ) {
    long local = readSigned(artifact, start + 8);
    assert(-1 < local);
    if (local < count) {
      assert(imported == 0);
      return first + local;
    }

    assert(0 < imported);
    assert(imported < first + 1);
    return imported - 1;
  }

  /// Appends the code of one decoded module to private link storage. Its
  /// dependencies already have their final function IDs in leaf-first order.
  public long appendModuleCode(
    borrow byteview artifact,
    long length,
    long first,
    long count,
    long instructions,
    borrow mut words rows,
    borrow mut words imports,
    borrow mut bytes code,
    long cursor
  ) {
    assert(0 < length);
    assert(length < bufferLength(artifact) + 1);
    assert(-1 < first);
    assert(0 < count);
    assert(count < MAX_CLOSURE_FUNCTIONS - first + 1);
    assert(0 < instructions);
    assert(instructions < 4097);
    assert(bufferLength(rows) == 24576);
    assert(bufferLength(imports) == 4096);
    assert(-1 < cursor);

    long row = 0;
    while (row < instructions) limit 4096 {
      long start = rows[8192 + row];
      long width = rows[20480 + row];
      assert(-1 < start);
      assert(7 < width);
      assert(width < length - start + 1);
      assert(width < MAX_LINKED_CODE_BYTES - cursor + 1);
      assert(width < bufferLength(code) - cursor + 1);
      copyInstruction(artifact, start, width, code, cursor);

      if (isLinkedCall(rows[12288 + row])) {
        assert(15 < width);
        long target = moduleTarget(artifact, start, first, count, imports[row]);
        writeSigned(target, code, cursor + 8);
      } else {
        assert(imports[row] == 0);
      }

      cursor += width;
      row += 1;
    }

    return cursor;
  }

  /// Emits into the historical fixed-width section buffer.
  public long emitLinkedInstructionCode(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words artifactStarts,
    borrow mut words artifactLengths,
    long functionCount,
    long instructionCount,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    borrow mut words closureFunctionRows,
    borrow mut words closureInstructionRows,
    borrow mut bytes output
  ) {
    assert(bufferLength(output) == MAX_LINKED_CODE_BYTES);
    return emitLinkedInstructionCodeAt(
      archive,
      archiveBytes,
      artifactStarts,
      artifactLengths,
      functionCount,
      instructionCount,
      moduleFirstFunctions,
      moduleFunctionCounts,
      closureFunctionRows,
      closureInstructionRows,
      output,
      /* outputStart= */ 0
    );
  }
}
