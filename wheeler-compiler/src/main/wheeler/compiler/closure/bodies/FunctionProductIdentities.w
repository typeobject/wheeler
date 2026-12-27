//! Binds validated callable bytecode products to semantic dependency identities.

module wheeler.compiler.closure.function_product_identities;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class FunctionProductIdentities {
  private const long FUNCTIONS = 64;
  private const long DEPENDENCIES = 64;
  private const long IDENTITY_BYTES = 32;
  private const long INPUT_BYTES = 31 + (7 + DEPENDENCIES) * IDENTITY_BYTES + 7 * 8;
  private const long ARENA_BYTES = INPUT_BYTES + IDENTITY_BYTES;

  // The decoder publishes absolute offsets and one type word per local.
  // A value result adds one word before the locals. Check that count before
  // converting it to bytes, even if the enclosing artifact has spare room.
  private void requireBody(long length, borrow mut words rows, long row) {
    assert(rows[row] == row);
    long flags = rows[FUNCTIONS + row];
    assert(artifactRange(flags, 1, 16));
    long parameters = rows[6 * FUNCTIONS + row];
    long locals = rows[7 * FUNCTIONS + row];
    assert(artifactRange(0, locals, 256));
    assert(artifactRange(0, parameters, locals));
    long types = rows[9 * FUNCTIONS + row];
    assert(types == locals + flags / 4 % 2);
    assert(artifactRange(rows[8 * FUNCTIONS + row], types * 4, length));

    long start = rows[2 * FUNCTIONS + row];
    long forward = rows[3 * FUNCTIONS + row];
    long inverse = rows[4 * FUNCTIONS + row];
    long width = rows[5 * FUNCTIONS + row];
    assert(artifactRange(start, forward, length));
    if (flags % 2 == 1) {
      assert(inverse == start + forward);
      assert(artifactRange(inverse, width, length));
    } else {
      assert(inverse == -1);
      assert(width == 0);
    }
  }

  private long writeBody(
    borrow byteview artifact,
    borrow mut words rows,
    long row,
    borrow mut bytes input,
    long cursor,
    borrow mut bytes digest,
    borrow mut region hash
  ) {
    // All three hashes enter the digest in order. A missing inverse hashes
    // the empty byte string and must never use its negative start as an index.
    long forward = rows[3 * FUNCTIONS + row];
    hashSha256Range(artifact, rows[2 * FUNCTIONS + row], forward, digest, hash);
    cursor = writeProductIdentities(digest, 0, 1, input, cursor);
    long inverse = rows[5 * FUNCTIONS + row];
    long start = 0;
    if (0 < inverse) {
      start = rows[4 * FUNCTIONS + row];
    }

    hashSha256Range(artifact, start, inverse, digest, hash);
    cursor = writeProductIdentities(digest, 0, 1, input, cursor);
    long types = rows[9 * FUNCTIONS + row];
    hashSha256Range(artifact, rows[8 * FUNCTIONS + row], types * 4, digest, hash);
    cursor = writeProductIdentities(digest, 0, 1, input, cursor);

    cursor = writeProductWord(rows[FUNCTIONS + row], input, cursor);
    cursor = writeProductWord(forward, input, cursor);
    cursor = writeProductWord(inverse, input, cursor);
    cursor = writeProductWord(rows[6 * FUNCTIONS + row], input, cursor);
    cursor = writeProductWord(rows[7 * FUNCTIONS + row], input, cursor);
    return writeProductWord(types, input, cursor);
  }

  /// Publishes one stable function body identity after all ranges validate.
  public void publishFunctionProductIdentity(
    borrow byteview artifact,
    long artifactLength,
    borrow mut words functionRows,
    long function,
    borrow byteview signatureIdentity,
    long dependencyCount,
    borrow byteview dependencyIdentities,
    borrow byteview aggregateIdentity,
    borrow byteview ownershipIdentity,
    borrow byteview relocationIdentity,
    borrow mut bytes identity
  ) {
    assert(0 < artifactLength);
    assert(artifactLength < bufferLength(artifact) + 1);
    assert(bufferLength(functionRows) == FUNCTIONS * 10);
    assert(artifactRange(function, 1, FUNCTIONS));
    assert(bufferLength(signatureIdentity) == IDENTITY_BYTES);
    assert(artifactRange(0, dependencyCount, DEPENDENCIES));
    assert(bufferLength(dependencyIdentities) == DEPENDENCIES * IDENTITY_BYTES);
    assert(bufferLength(aggregateIdentity) == IDENTITY_BYTES);
    assert(bufferLength(ownershipIdentity) == IDENTITY_BYTES);
    assert(bufferLength(relocationIdentity) == IDENTITY_BYTES);
    assert(bufferLength(identity) == IDENTITY_BYTES);
    requireBody(artifactLength, functionRows, function);

    region arena = new region(ARENA_BYTES, 2);
    bytes input = allocateBytes(arena, INPUT_BYTES);
    bytes digest = allocateBytes(arena, IDENTITY_BYTES);
    region hash = new region(1200, 3);
    writeAscii(input, 0, "wheeler-callable-body-product-1");
    long cursor = writeProductIdentities(signatureIdentity, 0, 1, input, 31);
    cursor = writeProductIdentities(aggregateIdentity, 0, 1, input, cursor);
    cursor = writeProductIdentities(ownershipIdentity, 0, 1, input, cursor);
    cursor = writeProductIdentities(relocationIdentity, 0, 1, input, cursor);
    cursor = writeProductWord(dependencyCount, input, cursor);
    cursor = writeProductIdentities(dependencyIdentities, 0, dependencyCount, input, cursor);

    cursor = writeBody(artifact, functionRows, function, input, cursor, digest, hash);
    drop(digest);
    hashSha256Range(input, 0, cursor, identity, hash);
    drop(hash);
    drop(input);
    drop(arena);
  }
}
