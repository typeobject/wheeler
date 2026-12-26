//! Publishes stable identities for validated counted callable signatures.

module wheeler.compiler.closure.callable_identities;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.crypto.sha256;

classical class CallableProductIdentities {
  private const long IDENTITY_BYTES = 32;
  private const long MAX_CALLABLES = 4096;
  private const long MAX_PARAMETERS = 16384;
  private const long MAX_IDENTITY_INPUT_BYTES = 33500;
  private const long CALLABLE_IDENTITY_STORAGE_BYTES = MAX_CALLABLES * IDENTITY_BYTES;

  private long hexNibble(long scalar) {
    if (47 < scalar) {
      if (scalar < 58) {
        return scalar - 48;
      }
    }

    if (96 < scalar) {
      if (scalar < 103) {
        return scalar - 87;
      }
    }

    return -1;
  }

  private void copyDigest(
    borrow byteview source,
    long first,
    borrow mut bytes output,
    long cursor
  ) {
    long i = 0;
    while (i < IDENTITY_BYTES) limit IDENTITY_BYTES {
      setByte(output, cursor + i, source[first + i]);
      i += 1;
    }
  }

  // Module rows identify the package. Function order cannot do that:
  // dependency-first traversal can alternate between both packages.
  private long writeOwner(
    long owner,
    long moduleCount,
    long localModules,
    borrow byteview packages,
    borrow byteview manifest,
    borrow mut words starts,
    borrow mut bytes input
  ) {
    if (owner < 0) {
      return -1;
    }

    if (moduleCount - 1 < owner) {
      return -1;
    }

    long start = starts[owner];
    if (start < 0) {
      return -1;
    }

    if (bufferLength(manifest) - 2 * IDENTITY_BYTES < start) {
      return -1;
    }

    writeAscii(input, 0, "wheeler-callable-signature-1");
    long cursor = 28;
    long first = 0;
    if (localModules - 1 < owner) {
      first = IDENTITY_BYTES;
    }

    copyDigest(packages, first, input, cursor);
    cursor += IDENTITY_BYTES;
    long i = 0;
    while (i < IDENTITY_BYTES) limit IDENTITY_BYTES {
      long high = hexNibble(manifest[start + i * 2]);
      long low = hexNibble(manifest[start + i * 2 + 1]);
      if (high < 0) {
        return -1;
      }

      if (low < 0) {
        return -1;
      }

      setByte(input, cursor + i, high * 16 + low);
      i += 1;
    }

    return cursor + IDENTITY_BYTES;
  }

  private long writeCount(long value, borrow mut bytes input, long cursor) {
    setByte(input, cursor, value % 256);
    setByte(input, cursor + 1, value / 256);
    return cursor + 2;
  }

  private long writeRange(
    borrow byteview archive,
    long start,
    long length,
    borrow mut bytes input,
    long cursor
  ) {
    if (start < 0) {
      return -1;
    }

    if (length < 1) {
      return -1;
    }

    if (32768 < length) {
      return -1;
    }

    if (bufferLength(archive) - length < start) {
      return -1;
    }

    if (MAX_IDENTITY_INPUT_BYTES - cursor - 2 < length) {
      return -1;
    }

    cursor = writeCount(length, input, cursor);
    long copied = 0;
    while (copied < length) limit 32768 {
      setByte(input, cursor + copied, archive[start + copied]);
      copied += 1;
    }

    return cursor + length;
  }

  private long writeHead(
    long row,
    borrow byteview archive,
    borrow mut words visibilities,
    borrow mut words effects,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words resultStarts,
    borrow mut words resultLengths,
    borrow mut bytes input,
    long cursor
  ) {
    long visibility = visibilities[row];
    long effect = effects[row];
    if (visibility < 0) {
      return -1;
    }

    if (1 < visibility) {
      return -1;
    }

    if (effect < 0) {
      return -1;
    }

    if (15 < effect) {
      return -1;
    }

    setByte(input, cursor, visibility);
    setByte(input, cursor + 1, effect);
    cursor = writeRange(archive, nameStarts[row], nameLengths[row], input, cursor + 2);
    if (cursor < 0) {
      return -1;
    }

    return writeRange(archive, resultStarts[row], resultLengths[row], input, cursor);
  }

  private long writeParameters(
    borrow byteview archive,
    long first,
    long count,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words modes,
    borrow mut bytes input,
    long cursor
  ) {
    if (count < 0) {
      return -1;
    }

    if (MAX_CALLABLE_PARAMETERS < count) {
      return -1;
    }

    if (first < 0) {
      return -1;
    }

    if (MAX_PARAMETERS - count < first) {
      return -1;
    }

    if (MAX_IDENTITY_INPUT_BYTES - 2 < cursor) {
      return -1;
    }

    cursor = writeCount(count, input, cursor);
    long row = first;
    while (row < first + count) limit MAX_CALLABLE_PARAMETERS {
      long mode = modes[row];
      if (mode < 0) {
        return -1;
      }

      if (2 < mode) {
        return -1;
      }

      if (cursor == MAX_IDENTITY_INPUT_BYTES) {
        return -1;
      }

      setByte(input, cursor, mode);
      cursor = writeRange(archive, starts[row], lengths[row], input, cursor + 1);
      if (cursor < 0) {
        return -1;
      }

      row += 1;
    }

    return cursor;
  }

  private boolean callableColumnsFit(
    long count,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words resultStarts,
    borrow mut words resultLengths,
    borrow mut words effects,
    borrow mut words first,
    borrow mut words arities
  ) {
    if (bufferLength(owners) < count) {
      return false;
    }

    if (bufferLength(visibility) < count) {
      return false;
    }

    if (bufferLength(nameStarts) < count) {
      return false;
    }

    if (bufferLength(nameLengths) < count) {
      return false;
    }

    if (bufferLength(resultStarts) < count) {
      return false;
    }

    if (bufferLength(resultLengths) < count) {
      return false;
    }

    if (bufferLength(effects) < count) {
      return false;
    }

    if (bufferLength(first) < count) {
      return false;
    }

    return count < bufferLength(arities) + 1;
  }

  /// Bind one package digest per owner and one source digest per module.
  /// Publish only after every signature fits the private encoding window.
  public boolean publishCallableIdentities(
    borrow byteview archive,
    borrow byteview manifest,
    long moduleCount,
    long localModules,
    long callableCount,
    borrow mut words moduleIdentityStarts,
    borrow mut words callableOwners,
    borrow mut words callableVisibilities,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableResultTypeStarts,
    borrow mut words callableResultTypeLengths,
    borrow mut words callableEffects,
    borrow mut words callableFirstParameters,
    borrow mut words callableParameterCounts,
    borrow mut words parameterTypeStarts,
    borrow mut words parameterTypeLengths,
    borrow mut words parameterModes,
    borrow byteview packages,
    borrow mut bytes callableIdentities
  ) {
    if (localModules < 1) {
      return false;
    }

    if (moduleCount < localModules) {
      return false;
    }

    if (512 < moduleCount) {
      return false;
    }

    if (bufferLength(moduleIdentityStarts) < moduleCount) {
      return false;
    }

    if (callableCount < 0) {
      return false;
    }

    if (MAX_CALLABLES < callableCount) {
      return false;
    }

    if (
      callableColumnsFit(
        callableCount,
        callableOwners,
        callableVisibilities,
        callableNameStarts,
        callableNameLengths,
        callableResultTypeStarts,
        callableResultTypeLengths,
        callableEffects,
        callableFirstParameters,
        callableParameterCounts
      ) == false
    ) {
      return false;
    }

    long size = IDENTITY_BYTES;
    if (localModules < moduleCount) {
      size += IDENTITY_BYTES;
    }

    if (bufferLength(packages) != size) {
      return false;
    }

    if (bufferLength(callableIdentities) != CALLABLE_IDENTITY_STORAGE_BYTES) {
      return false;
    }

    if (bufferLength(parameterTypeStarts) != MAX_PARAMETERS) {
      return false;
    }

    if (bufferLength(parameterTypeLengths) != MAX_PARAMETERS) {
      return false;
    }

    if (bufferLength(parameterModes) != MAX_PARAMETERS) {
      return false;
    }

    region arena = new region(/* bytes= */ 165000, /* allocations= */ 3);
    bytes staged = allocateBytes(arena, CALLABLE_IDENTITY_STORAGE_BYTES);
    bytes input = allocateBytes(arena, MAX_IDENTITY_INPUT_BYTES);
    bytes digest = allocateBytes(arena, IDENTITY_BYTES);
    region hash = new region(/* bytes= */ 1200, /* allocations= */ 3);

    long row = 0;
    while (row < callableCount) limit MAX_CALLABLES {
      long cursor = writeOwner(
        callableOwners[row],
        moduleCount,
        localModules,
        packages,
        manifest,
        moduleIdentityStarts,
        input
      );
      if (cursor < 0) {
        break;
      }

      cursor = writeHead(
        row,
        archive,
        callableVisibilities,
        callableEffects,
        callableNameStarts,
        callableNameLengths,
        callableResultTypeStarts,
        callableResultTypeLengths,
        input,
        cursor
      );
      if (cursor < 0) {
        break;
      }

      cursor = writeParameters(
        archive,
        callableFirstParameters[row],
        callableParameterCounts[row],
        parameterTypeStarts,
        parameterTypeLengths,
        parameterModes,
        input,
        cursor
      );
      if (cursor < 0) {
        break;
      }

      hashSha256Range(input, 0, cursor, digest, hash);
      copyDigest(digest, /* first= */ 0, staged, row * IDENTITY_BYTES);
      row += 1;
    }

    boolean valid = row == callableCount;
    if (valid) {
      long published = 0;
      while (published < callableCount * IDENTITY_BYTES) limit CALLABLE_IDENTITY_STORAGE_BYTES {
        setByte(callableIdentities, published, staged[published]);
        published += 1;
      }
    }

    drop(hash);
    drop(digest);
    drop(input);
    drop(staged);
    drop(arena);
    return valid;
  }
}
