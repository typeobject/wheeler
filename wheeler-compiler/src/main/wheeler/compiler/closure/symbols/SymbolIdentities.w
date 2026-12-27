//! Publishes package-bound identities for validated counted symbol products.

module wheeler.compiler.closure.symbol_identities;

import wheeler.compiler.closure.manifest_assertions;
import wheeler.compiler.closure.plan;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class CountedSymbolIdentities {
  private const long MAX_CLOSURE_SYMBOLS = 16384;
  private const long MODULE_SYMBOL_CONSTANT = 1;
  private const long SYMBOL_IDENTITY_BYTES = 32;
  private const long SYMBOL_IDENTITY_INPUT_BYTES = 350;
  private const long SYMBOL_IDENTITY_STORAGE_BYTES = 524288;

  private void writeIdentityInput(
    borrow byteview archive,
    borrow byteview manifest,
    borrow mut bytes packageIdentity,
    long moduleIdentityStart,
    long symbol,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes,
    borrow mut bytes input
  ) {
    writeAscii(input, 0, "wheeler-module-symbol-1");
    assert(
      writeProductOwner(packageIdentity, 0, manifest, moduleIdentityStart, input, 23) == 87
    );

    setByte(input, 87, symbolKinds[symbol]);
    setByte(input, 88, symbolVisibilities[symbol]);
    setByte(input, 89, symbolTypes[symbol]);
    long nameLength = symbolLengths[symbol];
    assert(0 < nameLength);
    assert(nameLength < 257);
    setByte(input, 90, nameLength % 256);
    setByte(input, 91, nameLength / 256 % 256);
    setByte(input, 92, 0);
    setByte(input, 93, 0);

    long cursor = 0;
    while (cursor < nameLength) limit 256 {
      setByte(input, 94 + cursor, archive[symbolStarts[symbol] + cursor]);
      cursor += 1;
    }
  }

  /// Publishes package-bound symbol identities after every product range validates.
  public void publishCountedSymbolIdentities(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    long symbolCount,
    borrow mut words moduleIdentityStarts,
    borrow mut words symbolOwners,
    borrow mut words symbolStarts,
    borrow mut words symbolLengths,
    borrow mut words symbolKinds,
    borrow mut words symbolVisibilities,
    borrow mut words symbolTypes,
    borrow mut bytes packageIdentity,
    borrow mut bytes symbolIdentities
  ) {
    requireMetadata(-1 < symbolCount);
    requireMetadata(symbolCount < MAX_CLOSURE_SYMBOLS + 1);
    requireMetadata(bufferLength(packageIdentity) == SYMBOL_IDENTITY_BYTES);
    requireMetadata(bufferLength(symbolIdentities) == SYMBOL_IDENTITY_STORAGE_BYTES);
    region identityArena = new region(/* bytes= */ 540000, /* allocations= */ 4);
    bytes scratchPackageIdentity = allocateBytes(identityArena, SYMBOL_IDENTITY_BYTES);
    bytes scratchIdentities = allocateBytes(identityArena, SYMBOL_IDENTITY_STORAGE_BYTES);
    bytes identityInput = allocateBytes(identityArena, SYMBOL_IDENTITY_INPUT_BYTES);
    bytes digest = allocateBytes(identityArena, SYMBOL_IDENTITY_BYTES);
    region hashArena = new region(/* bytes= */ 1200, /* allocations= */ 3);
    hashSha256(archive, scratchPackageIdentity, hashArena);
    long symbol = 0;
    while (symbol < symbolCount) limit MAX_CLOSURE_SYMBOLS {
      long owner = symbolOwners[symbol];
      requireMetadata(-1 < owner);
      requireMetadata(owner < plan.moduleCount);
      long nameStart = symbolStarts[symbol];
      long nameLength = symbolLengths[symbol];
      requireMetadata(-1 < nameStart);
      requireMetadata(0 < nameLength);
      requireMetadata(nameLength < 257);
      requireMetadata(nameStart < bufferLength(archive));
      requireMetadata(nameLength < bufferLength(archive) - nameStart + 1);
      requireMetadata(symbolKinds[symbol] == MODULE_SYMBOL_CONSTANT);
      requireMetadata(-1 < symbolVisibilities[symbol]);
      requireMetadata(symbolVisibilities[symbol] < 2);
      requireMetadata(0 < symbolTypes[symbol]);
      requireMetadata(symbolTypes[symbol] < 3);
      writeIdentityInput(
        archive,
        manifest,
        scratchPackageIdentity,
        moduleIdentityStarts[owner],
        symbol,
        symbolStarts,
        symbolLengths,
        symbolKinds,
        symbolVisibilities,
        symbolTypes,
        identityInput
      );
      hashSha256Range(identityInput, 0, 94 + nameLength, digest, hashArena);
      long digestByte = 0;
      while (digestByte < SYMBOL_IDENTITY_BYTES) limit SYMBOL_IDENTITY_BYTES {
        setByte(
          scratchIdentities,
          symbol * SYMBOL_IDENTITY_BYTES + digestByte,
          digest[digestByte]
        );
        digestByte += 1;
      }

      symbol += 1;
    }

    long packageByte = 0;
    while (packageByte < SYMBOL_IDENTITY_BYTES) limit SYMBOL_IDENTITY_BYTES {
      setByte(packageIdentity, packageByte, scratchPackageIdentity[packageByte]);
      packageByte += 1;
    }

    long publishedByte = 0;
    while (publishedByte < symbolCount
      * SYMBOL_IDENTITY_BYTES) limit SYMBOL_IDENTITY_STORAGE_BYTES {
      setByte(symbolIdentities, publishedByte, scratchIdentities[publishedByte]);
      publishedByte += 1;
    }

    drop(hashArena);
    drop(digest);
    drop(identityInput);
    drop(scratchIdentities);
    drop(scratchPackageIdentity);
    drop(identityArena);
  }
}
