//! Binds resolved counted scalar products into stable module identities.

module wheeler.compiler.closure.scalar_module_identities;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.plan;
import wheeler.compiler.encoding;
import wheeler.crypto.sha256;

classical class ScalarModuleIdentities {
  private const long IDENTITY_BYTES = 32;
  private const long MAX_CLASS_CONSTANTS = 256;
  private const long MAX_DIRECT_IMPORTS = 64;
  private const long MAX_LOCAL_MODULES = 512;
  private const long MODULE_IDENTITY_STORAGE_BYTES = MAX_LOCAL_MODULES * IDENTITY_BYTES;

  // Three two-byte counts precede the name, direct imports and constants.
  // Each constant adds a digest, a resolution flag and one signed word.
  private const long HEADER_BYTES = 31 + 2 * IDENTITY_BYTES + 6 + 256;
  private const long SYMBOL_BYTES = MAX_CLASS_CONSTANTS * (IDENTITY_BYTES + 9);
  private const long MAX_IDENTITY_INPUT_BYTES = HEADER_BYTES + MAX_DIRECT_IMPORTS * IDENTITY_BYTES
    + SYMBOL_BYTES;
  private const long ARENA_BYTES = MAX_LOCAL_MODULES * 8 + MODULE_IDENTITY_STORAGE_BYTES
    + MAX_IDENTITY_INPUT_BYTES + IDENTITY_BYTES;

  /// Reports whether every dependency had a local completed scalar product.
  public record ScalarModuleIdentityPlan(boolean valid, long moduleCount) {}

  private long writeHeader(
    borrow byteview archive,
    borrow byteview manifest,
    long source,
    long name,
    long length,
    borrow byteview packageIdentity,
    borrow mut bytes input
  ) {
    if (length < 1) {
      return -1;
    }

    if (256 < length) {
      return -1;
    }

    if (!artifactRange(name, length, bufferLength(archive))) {
      return -1;
    }

    writeAscii(input, 0, "wheeler-scalar-module-product-1");
    long cursor = writeProductOwner(packageIdentity, 0, manifest, source, input, 31);
    if (cursor < 0) {
      return -1;
    }

    cursor = writeUnsignedLittleEndian(input, cursor, length, 2);
    long copied = 0;
    while (copied < length) limit 256 {
      setByte(input, cursor + copied, archive[name + copied]);
      copied += 1;
    }

    return cursor + length;
  }

  // A target needs a completed product. Negative external references and
  // dependencies later in the order have no digest in this local table.
  private long writeImports(
    CountedClosurePlan plan,
    long first,
    long count,
    borrow mut words targets,
    borrow mut words processed,
    borrow byteview identities,
    borrow mut bytes input,
    long cursor
  ) {
    if (MAX_DIRECT_IMPORTS < count) {
      return -1;
    }

    if (!artifactRange(first, count, plan.importCount)) {
      return -1;
    }

    cursor = writeUnsignedLittleEndian(input, cursor, count, 2);
    long rank = 0;
    while (rank < count) limit MAX_DIRECT_IMPORTS {
      long dependency = targets[first + rank];
      if (!artifactRange(dependency, 1, plan.moduleCount)) {
        return -1;
      }

      if (processed[dependency] != 1) {
        return -1;
      }

      cursor = writeProductIdentities(identities, dependency, 1, input, cursor);
      rank += 1;
    }

    return cursor;
  }

  private long writeSymbols(
    long first,
    long count,
    borrow byteview identities,
    borrow mut words values,
    borrow mut words resolved,
    borrow mut bytes input,
    long cursor
  ) {
    if (MAX_CLASS_CONSTANTS < count) {
      return -1;
    }

    if (!artifactRange(first, count, 16384)) {
      return -1;
    }

    long end = first + count;
    if (bufferLength(values) < end) {
      return -1;
    }

    if (bufferLength(resolved) < end) {
      return -1;
    }

    if (bufferLength(identities) / IDENTITY_BYTES < end) {
      return -1;
    }

    cursor = writeUnsignedLittleEndian(input, cursor, count, 2);
    long symbol = first;
    while (symbol < end) limit MAX_CLASS_CONSTANTS {
      if (resolved[symbol] != 1) {
        return -1;
      }

      cursor = writeProductIdentities(identities, symbol, 1, input, cursor);
      setByte(input, cursor, 1);
      cursor = writeProductWord(values[symbol], input, cursor + 1);
      symbol += 1;
    }

    return cursor;
  }

  private long writeModuleInput(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    long module,
    borrow mut words moduleIdentityStarts,
    borrow mut words moduleNameStarts,
    borrow mut words moduleNameLengths,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words edgeTargets,
    borrow mut words moduleFirstSymbols,
    borrow mut words moduleSymbolCounts,
    borrow byteview packageIdentity,
    borrow byteview symbolIdentities,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut words processed,
    borrow byteview staged,
    borrow mut bytes input
  ) {
    long cursor = writeHeader(
      archive,
      manifest,
      moduleIdentityStarts[module],
      moduleNameStarts[module],
      moduleNameLengths[module],
      packageIdentity,
      input
    );
    if (cursor < 0) {
      return -1;
    }

    cursor = writeImports(
      plan,
      firstImports[module],
      directImportCounts[module],
      edgeTargets,
      processed,
      staged,
      input,
      cursor
    );
    if (cursor < 0) {
      return -1;
    }

    return writeSymbols(
      moduleFirstSymbols[module],
      moduleSymbolCounts[module],
      symbolIdentities,
      symbolValues,
      symbolResolved,
      input,
      cursor
    );
  }

  private boolean fits(
    CountedClosurePlan plan,
    borrow mut words order,
    borrow mut words digests,
    borrow mut words names,
    borrow mut words lengths,
    borrow mut words firstImports,
    borrow mut words imports,
    borrow mut words targets,
    borrow mut words firstSymbols,
    borrow mut words symbols
  ) {
    long count = plan.moduleCount;
    if (count < 1) {
      return false;
    }

    if (MAX_LOCAL_MODULES < count) {
      return false;
    }

    if (!artifactRange(0, plan.importCount, 3072)) {
      return false;
    }

    if (bufferLength(targets) < plan.importCount) {
      return false;
    }

    if (bufferLength(order) < count) {
      return false;
    }

    if (bufferLength(digests) < count) {
      return false;
    }

    if (bufferLength(names) < count) {
      return false;
    }

    if (bufferLength(lengths) < count) {
      return false;
    }

    if (bufferLength(firstImports) < count) {
      return false;
    }

    if (bufferLength(imports) < count) {
      return false;
    }

    if (bufferLength(firstSymbols) < count) {
      return false;
    }

    return !(bufferLength(symbols) < count);
  }

  /// Publishes one identity per resolved local module after the complete leaf-first pass.
  public ScalarModuleIdentityPlan publishScalarModuleIdentities(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    borrow mut words leafFirstOrder,
    borrow mut words moduleIdentityStarts,
    borrow mut words moduleNameStarts,
    borrow mut words moduleNameLengths,
    borrow mut words firstImports,
    borrow mut words directImportCounts,
    borrow mut words edgeTargets,
    borrow mut words moduleFirstSymbols,
    borrow mut words moduleSymbolCounts,
    borrow mut bytes packageIdentity,
    borrow mut bytes symbolIdentities,
    borrow mut words symbolValues,
    borrow mut words symbolResolved,
    borrow mut bytes moduleIdentities
  ) {
    if (bufferLength(packageIdentity) != IDENTITY_BYTES) {
      return new ScalarModuleIdentityPlan(false, 0);
    }

    if (bufferLength(moduleIdentities) != MODULE_IDENTITY_STORAGE_BYTES) {
      return new ScalarModuleIdentityPlan(false, 0);
    }

    if (
      !fits(
        plan,
        leafFirstOrder,
        moduleIdentityStarts,
        moduleNameStarts,
        moduleNameLengths,
        firstImports,
        directImportCounts,
        edgeTargets,
        moduleFirstSymbols,
        moduleSymbolCounts
      )
    ) {
      return new ScalarModuleIdentityPlan(false, 0);
    }

    region arena = new region(ARENA_BYTES, 4);
    words processed = allocate(arena, MAX_LOCAL_MODULES);
    bytes staged = allocateBytes(arena, MODULE_IDENTITY_STORAGE_BYTES);
    bytes input = allocateBytes(arena, MAX_IDENTITY_INPUT_BYTES);
    bytes digest = allocateBytes(arena, IDENTITY_BYTES);
    region hash = new region(1200, 3);
    long position = 0;
    while (position < plan.moduleCount) limit MAX_LOCAL_MODULES {
      long module = leafFirstOrder[position];
      if (!artifactRange(module, 1, plan.moduleCount)) {
        break;
      }

      if (processed[module] != 0) {
        break;
      }

      long length = writeModuleInput(
        archive,
        manifest,
        plan,
        module,
        moduleIdentityStarts,
        moduleNameStarts,
        moduleNameLengths,
        firstImports,
        directImportCounts,
        edgeTargets,
        moduleFirstSymbols,
        moduleSymbolCounts,
        packageIdentity,
        symbolIdentities,
        symbolValues,
        symbolResolved,
        processed,
        staged,
        input
      );
      if (length < 0) {
        break;
      }

      hashSha256Range(input, 0, length, digest, hash);
      long end = writeProductIdentities(digest, 0, 1, staged, module * IDENTITY_BYTES);
      assert(end == (module + 1) * IDENTITY_BYTES);
      set(processed, module, 1);
      position += 1;
    }

    drop(hash);
    drop(digest);
    drop(input);
    drop(processed);
    if (position != plan.moduleCount) {
      drop(staged);
      drop(arena);
      return new ScalarModuleIdentityPlan(false, 0);
    }

    ScalarModuleIdentityPlan report = new ScalarModuleIdentityPlan(true, position);
    long published = 0;
    while (published < position * IDENTITY_BYTES) limit MODULE_IDENTITY_STORAGE_BYTES {
      setByte(moduleIdentities, published, staged[published]);
      published += 1;
    }

    drop(staged);
    drop(arena);
    return report;
  }
}
