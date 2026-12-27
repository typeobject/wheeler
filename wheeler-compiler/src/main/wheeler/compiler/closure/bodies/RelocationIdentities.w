//! Binds canonical local and imported call relocations to one function identity.

module wheeler.compiler.closure.relocation_identities;

import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.source_call_relocation_link_products;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class RelocationIdentities {
  private const long INSTRUCTIONS = 4096;
  private const long IDENTITY_BYTES = 32;
  private const long HEADER_BYTES = 37 + 8;
  private const long CALL_BYTES = 4 * 8 + IDENTITY_BYTES;
  private const long INPUT_BYTES = HEADER_BYTES + INSTRUCTIONS * CALL_BYTES;

  private long writeCall(
    long instruction,
    long direction,
    long owner,
    borrow byteview identities,
    long row,
    borrow mut bytes input,
    long cursor
  ) {
    long imported = 0;
    if (-1 < owner) {
      imported = 1;
    }

    cursor = writeProductWord(instruction, input, cursor);
    cursor = writeProductWord(direction, input, cursor);
    cursor = writeProductWord(imported, input, cursor);
    cursor = writeProductWord(owner, input, cursor);
    return writeProductIdentities(identities, row, 1, input, cursor);
  }

  // Local rows cover every call. Imported rows form a subsequence and must
  // agree on both the target and all 32 bytes of its signature identity.
  // Check the join even when this call belongs to another function.
  private long stage(
    long function,
    long instructionCount,
    borrow mut words instructions,
    long localCount,
    borrow mut words locals,
    borrow byteview localIds,
    long importedCount,
    borrow mut words imports,
    borrow byteview importedIds,
    borrow mut bytes input
  ) {
    long cursor = HEADER_BYTES;
    long local = 0;
    long imported = 0;
    long instruction = 0;
    while (instruction < instructionCount) limit INSTRUCTIONS {
      if (isLinkedCall(instructions[3 * INSTRUCTIONS + instruction])) {
        assert(local < localCount);
        assert(locals[local] == instruction);
        long target = locals[INSTRUCTIONS + local];
        assert(-1 < target);
        assert(target < 64);
        long caller = instructions[instruction];
        assert(-1 < caller);
        assert(caller < 64);
        long direction = instructions[INSTRUCTIONS + instruction];
        assert(-1 < direction);
        assert(direction < 2);

        long owner = -1;
        if (imported < importedCount) {
          if (imports[imported] == instruction) {
            assert(imports[INSTRUCTIONS + imported] == target);
            assert(sameCallableIdentity(localIds, local, importedIds, imported));
            owner = imports[2 * INSTRUCTIONS + imported];
            assert(-1 < owner);
            assert(owner < 512);
            imported += 1;
          }
        }

        if (caller == function) {
          cursor = writeCall(instruction, direction, owner, localIds, local, input, cursor);
        }

        local += 1;
      }

      instruction += 1;
    }

    assert(local == localCount);
    assert(imported == importedCount);
    return cursor;
  }

  /// Publishes one identity after both ordered relocation tables validate completely.
  public void publishRelocationIdentity(
    long function,
    long instructionCount,
    borrow mut words instructionRows,
    long localCount,
    borrow mut words localRows,
    borrow byteview localIdentities,
    long importedCount,
    borrow mut words importedRows,
    borrow byteview importedIdentities,
    borrow mut bytes identity
  ) {
    assert(-1 < function);
    assert(function < 64);
    assert(-1 < instructionCount);
    assert(instructionCount < INSTRUCTIONS + 1);
    assert(-1 < localCount);
    assert(localCount < instructionCount + 1);
    assert(-1 < importedCount);
    assert(importedCount < localCount + 1);
    assert(bufferLength(instructionRows) == 6 * INSTRUCTIONS);
    assert(bufferLength(localRows) == 2 * INSTRUCTIONS);
    assert(bufferLength(localIdentities) == INSTRUCTIONS * IDENTITY_BYTES);
    assert(bufferLength(importedRows) == 3 * INSTRUCTIONS);
    assert(bufferLength(importedIdentities) == INSTRUCTIONS * IDENTITY_BYTES);
    assert(bufferLength(identity) == IDENTITY_BYTES);

    region product = new region(INPUT_BYTES, 1);
    bytes input = allocateBytes(product, INPUT_BYTES);
    writeAscii(input, 0, "wheeler-callable-relocation-product-1");
    long end = stage(
      function,
      instructionCount,
      instructionRows,
      localCount,
      localRows,
      localIdentities,
      importedCount,
      importedRows,
      importedIdentities,
      input
    );
    long selected = (end - HEADER_BYTES) / CALL_BYTES;
    assert(writeProductWord(selected, input, 37) == HEADER_BYTES);

    region hash = new region(1200, 3);
    hashSha256Range(input, 0, end, identity, hash);
    drop(hash);
    drop(input);
    drop(product);
  }
}
