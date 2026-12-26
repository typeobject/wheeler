//! Resolves source-call identities onto the local prefix of a compiled module.

module wheeler.compiler.closure.source_call_relocation_link_products;

import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.imported_callable_stubs;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.opcodes;

classical class SourceCallRelocationLinkProducts {
  private const long MAX_RELOCATIONS = 256;
  private const long LOCAL_INSTRUCTIONS = 4096;

  /// Counts the local bodies, their instructions and the suffix we omit.
  public record SourceCallRelocationLinkPlan(
    long functionCount,
    long instructionCount,
    long excludedFunctionCount,
    long relocationCount
  ) {}

  private long inverseCallOpcode(long opcode) {
    if (opcode == OPCODE_CALL) {
      return OPCODE_UNCALL;
    }

    if (opcode == OPCODE_UNCALL) {
      return OPCODE_CALL;
    }

    if (opcode == OPCODE_CALL_RESULT_SLOT) {
      return OPCODE_UNCALL_RESULT_SLOT;
    }

    if (opcode == OPCODE_UNCALL_RESULT_SLOT) {
      return OPCODE_CALL_RESULT_SLOT;
    }

    return -1;
  }

  /// These instructions all carry a function ID in their first operand.
  public boolean isLinkedCall(long opcode) {
    if (opcode == OPCODE_CALL_VALUE) {
      return true;
    }

    if (opcode == OPCODE_CALL_VOID) {
      return true;
    }

    return -1 < inverseCallOpcode(opcode);
  }

  // Each relocation names a forward ordinal within its caller. Reversible
  // bodies reverse every instruction except the final return. Require the
  // corresponding inverse opcode before assigning either direction.
  private void bindCall(
    long count,
    borrow mut words instructions,
    long owner,
    long ordinal,
    long target,
    borrow mut words staged
  ) {
    long forward = 0;
    long inverse = 0;
    long selected = -1;
    long row = 0;
    while (row < count) limit LOCAL_INSTRUCTIONS {
      if (instructions[row] == owner) {
        if (instructions[LOCAL_INSTRUCTIONS + row] == 0) {
          if (forward == ordinal) {
            selected = row;
          }

          forward += 1;
        } else {
          inverse += 1;
        }
      }

      row += 1;
    }

    assert(-1 < selected);
    long opcode = instructions[12288 + selected];
    assert(isLinkedCall(opcode));
    assert(staged[selected] == 0);
    set(staged, selected, target + 1);

    long expected = inverseCallOpcode(opcode);
    if (-1 < expected) {
      assert(forward == inverse);
      assert(ordinal < forward - 1);
      long wanted = forward - ordinal - 2;
      long found = -1;
      row = 0;
      while (row < count) limit LOCAL_INSTRUCTIONS {
        if (instructions[row] == owner) {
          if (instructions[LOCAL_INSTRUCTIONS + row] == 1) {
            if (wanted == 0) {
              found = row;
            }

            wanted -= 1;
          }
        }

        row += 1;
      }

      assert(-1 < found);
      assert(instructions[12288 + found] == expected);
      assert(staged[found] == 0);
      set(staged, found, target + 1);
    }
  }

  /// A module map uses zero for local calls and one plus the linked ID for
  /// imports. The closure emitter consumes final IDs directly. Both use the
  /// same source coordinates and stable identity checks.
  public SourceCallRelocationLinkPlan materializeSourceCallRelocationLinkProducts(
    long localFunctionCount,
    long compiledFunctionCount,
    long compiledInstructionCount,
    borrow mut words instructionRows,
    long relocationCount,
    borrow mut words relocationRows,
    borrow mut words relocationOwners,
    borrow byteview relocationIdentities,
    long finalFunctionCount,
    borrow byteview functionIdentities,
    borrow mut words hashSlots,
    borrow mut words hashFunctions,
    borrow mut words resolvedInstructionTargets,
    boolean moduleMap
  ) {
    assert(-1 < relocationCount);
    assert(relocationCount < MAX_RELOCATIONS + 1);
    assert(bufferLength(relocationRows) == 768);
    assert(bufferLength(relocationOwners) == MAX_RELOCATIONS);
    if (moduleMap) {
      assert(bufferLength(resolvedInstructionTargets) == LOCAL_INSTRUCTIONS);
    } else {
      assert(bufferLength(resolvedInstructionTargets) == MAX_CLOSURE_INSTRUCTIONS);
    }

    RetainedFunctionProduct prefix = retainLocalFunctionProduct(
      localFunctionCount,
      compiledFunctionCount,
      compiledInstructionCount,
      instructionRows
    );
    region staging = new region(/* bytes= */ 557056, /* allocations= */ 2);
    words identities = allocate(staging, /* length= */ 65536);
    words staged = allocate(staging, LOCAL_INSTRUCTIONS);
    resolveImportedIdentityFunctionTargets(
      relocationCount,
      relocationIdentities,
      finalFunctionCount,
      functionIdentities,
      hashSlots,
      hashFunctions,
      identities
    );

    long relocation = 0;
    while (relocation < relocationCount) limit MAX_RELOCATIONS {
      long owner = relocationOwners[relocation];
      assert(-1 < owner);
      assert(owner < localFunctionCount);
      bindCall(
        prefix.instructionCount,
        instructionRows,
        owner,
        relocationRows[relocation],
        identities[relocation],
        staged
      );
      relocation += 1;
    }

    // The closure table may already hold local call targets. The module
    // table is scratch, so replace its complete active prefix on each pass.
    long row = 0;
    if (moduleMap == false) {
      while (row < prefix.instructionCount) limit LOCAL_INSTRUCTIONS {
        if (0 < staged[row]) {
          assert(resolvedInstructionTargets[row] == 0);
        }

        row += 1;
      }
    }

    row = 0;
    while (row < prefix.instructionCount) limit LOCAL_INSTRUCTIONS {
      if (moduleMap) {
        set(resolvedInstructionTargets, row, staged[row]);
      } else {
        if (0 < staged[row]) {
          set(resolvedInstructionTargets, row, staged[row] - 1);
        }
      }

      row += 1;
    }

    drop(staged);
    drop(identities);
    drop(staging);
    return new SourceCallRelocationLinkPlan(
      prefix.functionCount,
      prefix.instructionCount,
      prefix.excludedFunctionCount,
      relocationCount
    );
  }
}
