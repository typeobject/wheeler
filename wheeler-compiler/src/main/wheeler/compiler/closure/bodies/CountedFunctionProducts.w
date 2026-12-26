//! Appends validated function products into bounded closure-wide windows.

module wheeler.compiler.closure.counted_function_products;

import wheeler.compiler.compiler_program_limits;

classical class CountedFunctionProducts {
  private const long ARTIFACT_SELECTOR_ROWS = 4096;
  private const long CLOSURE_FUNCTION_ROWS = 49152;
  private const long CLOSURE_INSTRUCTION_ROWS = 917504;
  private const long LOCAL_FUNCTION_ROWS = 640;
  private const long LOCAL_INSTRUCTION_ROWS = 24576;
  private const long MAX_FUNCTIONS_PER_MODULE = 64;
  private const long MAX_INSTRUCTIONS_PER_MODULE = 4096;
  private const long MAX_MODULES = 512;

  /// Identifies one appended module product without source allocation addresses.
  public record CountedFunctionWindow(
    long firstFunction,
    long functionCount,
    long firstInstruction,
    long instructionCount
  ) {}

  /// Keeps the descriptor prefix when a consumer links instructions one
  /// module at a time. The archive rank follows the two identity columns.
  public void appendFunctionDescriptors(
    long owner,
    long rank,
    long first,
    long count,
    borrow mut words local,
    borrow mut words functions
  ) {
    assert(-1 < owner);
    assert(owner < MAX_MODULES);
    assert(-1 < rank);
    assert(-1 < first);
    assert(0 < count);
    assert(count < MAX_FUNCTIONS_PER_MODULE + 1);
    assert(count < MAX_CLOSURE_FUNCTIONS - first + 1);
    assert(bufferLength(local) == LOCAL_FUNCTION_ROWS);
    assert(bufferLength(functions) == CLOSURE_FUNCTION_ROWS);

    long row = 0;
    while (row < count) limit MAX_FUNCTIONS_PER_MODULE {
      assert(local[row] == row);
      assert(-1 < local[512 + row]);
      assert(-1 < local[576 + row]);
      row += 1;
    }

    row = 0;
    while (row < count) limit MAX_FUNCTIONS_PER_MODULE {
      long target = first + row;
      set(functions, target, owner);
      set(functions, 4096 + target, row);
      set(functions, 8192 + target, local[64 + row]);
      set(functions, 12288 + target, rank);

      long column = 2;
      while (column < 10) limit 8 {
        long value = local[column * MAX_FUNCTIONS_PER_MODULE + row];
        set(functions, (column + 2) * MAX_CLOSURE_FUNCTIONS + target, value);
        column += 1;
      }

      row += 1;
    }
  }

  /// Appends one source-local product after validating every source index and capacity.
  public CountedFunctionWindow appendFunctionProduct(
    long moduleOwner,
    long artifactRank,
    long functionCount,
    long instructionCount,
    borrow mut words localFunctionRows,
    borrow mut words localInstructionRows,
    long closureFunctionCount,
    long closureInstructionCount,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    borrow mut words closureFunctionRows,
    borrow mut words closureInstructionRows
  ) {
    assert(-1 < moduleOwner);
    assert(moduleOwner < MAX_MODULES);
    assert(-1 < instructionCount);
    assert(instructionCount < MAX_INSTRUCTIONS_PER_MODULE + 1);
    assert(-1 < closureInstructionCount);
    assert(instructionCount < MAX_CLOSURE_INSTRUCTIONS - closureInstructionCount + 1);
    assert(bufferLength(localInstructionRows) == LOCAL_INSTRUCTION_ROWS);
    assert(bufferLength(moduleFirstFunctions) == MAX_MODULES);
    assert(bufferLength(moduleFunctionCounts) == MAX_MODULES);
    assert(bufferLength(closureInstructionRows) == CLOSURE_INSTRUCTION_ROWS);
    assert(moduleFunctionCounts[moduleOwner] == 0);

    long instruction = 0;
    while (instruction < instructionCount) limit MAX_INSTRUCTIONS_PER_MODULE {
      long localFunction = localInstructionRows[instruction];
      assert(-1 < localFunction);
      assert(localFunction < functionCount);
      assert(-1 < localInstructionRows[8192 + instruction]);
      instruction += 1;
    }

    appendFunctionDescriptors(
      moduleOwner,
      artifactRank,
      closureFunctionCount,
      functionCount,
      localFunctionRows,
      closureFunctionRows
    );

    instruction = 0;
    while (instruction < instructionCount) limit MAX_INSTRUCTIONS_PER_MODULE {
      long instructionTarget = closureInstructionCount + instruction;
      set(
        closureInstructionRows,
        instructionTarget,
        closureFunctionCount + localInstructionRows[instruction]
      );
      set(
        closureInstructionRows,
        131072 + instructionTarget,
        localInstructionRows[4096 + instruction]
      );
      set(closureInstructionRows, 262144 + instructionTarget, artifactRank);
      set(
        closureInstructionRows,
        393216 + instructionTarget,
        localInstructionRows[8192 + instruction]
      );
      set(
        closureInstructionRows,
        524288 + instructionTarget,
        localInstructionRows[12288 + instruction]
      );
      set(
        closureInstructionRows,
        655360 + instructionTarget,
        localInstructionRows[16384 + instruction]
      );
      set(
        closureInstructionRows,
        786432 + instructionTarget,
        localInstructionRows[20480 + instruction]
      );
      instruction += 1;
    }

    set(moduleFirstFunctions, moduleOwner, closureFunctionCount);
    set(moduleFunctionCounts, moduleOwner, functionCount);
    return new CountedFunctionWindow(
      closureFunctionCount,
      functionCount,
      closureInstructionCount,
      instructionCount
    );
  }

  /// Appends a validated two-artifact source-local instruction product.
  public CountedFunctionWindow appendComposedFunctionProduct(
    long moduleOwner,
    long primitiveArtifactRank,
    long aggregateArtifactRank,
    long functionCount,
    long instructionCount,
    borrow mut words localFunctionRows,
    borrow mut words localInstructionRows,
    borrow mut words artifactSelectors,
    long closureFunctionCount,
    long closureInstructionCount,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    borrow mut words closureFunctionRows,
    borrow mut words closureInstructionRows
  ) {
    assert(-1 < primitiveArtifactRank);
    assert(-1 < aggregateArtifactRank);
    assert(primitiveArtifactRank != aggregateArtifactRank);
    assert(bufferLength(artifactSelectors) == ARTIFACT_SELECTOR_ROWS);
    long instruction = 0;
    while (instruction < instructionCount) limit MAX_INSTRUCTIONS_PER_MODULE {
      long selector = artifactSelectors[instruction];
      assert(-1 < selector);
      assert(selector < 2);
      instruction += 1;
    }

    CountedFunctionWindow window = appendFunctionProduct(
      moduleOwner,
      primitiveArtifactRank,
      functionCount,
      instructionCount,
      localFunctionRows,
      localInstructionRows,
      closureFunctionCount,
      closureInstructionCount,
      moduleFirstFunctions,
      moduleFunctionCounts,
      closureFunctionRows,
      closureInstructionRows
    );
    instruction = 0;
    while (instruction < instructionCount) limit MAX_INSTRUCTIONS_PER_MODULE {
      if (artifactSelectors[instruction] == 1) {
        set(
          closureInstructionRows,
          262144 + closureInstructionCount + instruction,
          aggregateArtifactRank
        );
      }

      instruction += 1;
    }

    return window;
  }
}
