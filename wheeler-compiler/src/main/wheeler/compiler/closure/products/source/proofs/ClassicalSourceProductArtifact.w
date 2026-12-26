//! Adds generated inverses and classical proofs to a verified forward artifact.

module wheeler.compiler.closure.classical_source_product_artifact;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.linked_proof_section;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_product_artifact;
import wheeler.compiler.closure.source_proof_strings;
import wheeler.compiler.encoding;
import wheeler.compiler.verifier;
import wheeler.core.encoding.binary;

classical class ClassicalSourceProductArtifact {
  private const long ARTIFACT_BYTES = 32768;
  private const long MAX_CALLABLES = 64;
  private const long CALLABLE_ROWS = 320;
  private const long INVERSE_ROWS = 192;
  private const long MAX_CODE_BYTES = 262144;
  private const long DIRECTORY_ROWS = 64;
  private const long STAGING_WORDS = DIRECTORY_ROWS * 2 + MAX_SOURCE_PROOF_STRINGS
    + SOURCE_PROOF_STRING_ROWS;
  private const long STAGING_BYTES = ARTIFACT_BYTES + STAGING_WORDS * 8;
  private const long WORD_RADIX = 4294967296;

  private void word(borrow mut bytes output, long start, long value) {
    assert(writeUnsignedLittleEndian(output, start, value, 4) == start + 4);
  }

  private void copyBytes(
    borrow byteview source,
    long start,
    long length,
    borrow mut bytes output,
    long target
  ) {
    assert(artifactRange(start, length, bufferLength(source)));
    assert(artifactRange(target, length, bufferLength(output)));

    long index = 0;
    while (index < length) limit ARTIFACT_BYTES {
      setByte(output, target + index, source[start + index]);
      index += 1;
    }
  }

  private void rename(borrow mut bytes output, long offset, long count, borrow mut words ids) {
    long name = readUnsigned(output, offset, 4);
    assert(name < count);
    word(output, offset, ids[name]);
  }

  // Records and variant arms both contain a field count followed by the
  // same name/type pairs. The verifier already checked their byte ranges.
  private long renameFields(
    borrow mut bytes output,
    long offset,
    long count,
    borrow mut words ids
  ) {
    long fields = readUnsigned(output, offset, 4);
    long cursor = offset + 4;
    long field = 0;
    while (field < fields) limit 4096 {
      rename(output, cursor, count, ids);
      cursor += 8;
      field += 1;
    }

    return cursor;
  }

  private void renameTypes(
    borrow mut bytes output,
    long start,
    long count,
    borrow mut words ids
  ) {
    long globals = readUnsigned(output, start, 4);
    long cursor = start + 4;
    long index = 0;
    while (index < globals) limit 4096 {
      rename(output, cursor, count, ids);
      cursor += 16;
      index += 1;
    }

    // Arrays and slices follow the records. They have no name IDs.
    long records = readUnsigned(output, cursor, 4);
    cursor += 4;
    index = 0;
    while (index < records) limit 4096 {
      rename(output, cursor + 4, count, ids);
      cursor = renameFields(output, cursor + 8, count, ids);
      index += 1;
    }
  }

  private void renameVariants(
    borrow mut bytes output,
    long start,
    long count,
    borrow mut words ids
  ) {
    long variants = readUnsigned(output, start, 4);
    long cursor = start + 4;
    long index = 0;
    while (index < variants) limit 4096 {
      rename(output, cursor + 4, count, ids);
      long cases = readUnsigned(output, cursor + 8, 4);
      cursor += 12;

      long arm = 0;
      while (arm < cases) limit 4096 {
        rename(output, cursor, count, ids);
        cursor = renameFields(output, cursor + 4, count, ids);
        arm += 1;
      }

      index += 1;
    }
  }

  private long writeTables(
    borrow byteview source,
    borrow byteview names,
    long proofCount,
    borrow mut words proofs,
    borrow mut words proofIds,
    borrow mut words ids,
    borrow mut bytes output,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    // Copy each table up to and including the function descriptors. Only
    // the string table changes size. Patch IDs after its merge has finished.
    long cursor = 0;
    long index = 0;
    while (index < 5) limit 5 {
      Section section = sectionAt(source, index);
      set(starts, index, cursor);
      long length = section.length;
      if (index == 1) {
        length = mergeSourceProofStrings(
          source,
          section,
          names,
          proofCount,
          proofs,
          ids,
          proofIds,
          output,
          cursor
        );
      } else {
        copyBytes(source, section.start, length, output, cursor);
      }

      set(lengths, index, length);
      cursor += length;
      index += 1;
    }

    Section strings = sectionAt(source, 1);
    long count = readUnsigned(source, strings.start, 4);
    rename(output, starts[0], count, ids);
    renameTypes(output, starts[2], count, ids);
    renameVariants(output, starts[3], count, ids);
    set(starts, 5, cursor);
    return count;
  }

  private void checkGenerated(
    Descriptor descriptor,
    long index,
    long inverse,
    borrow mut words callables,
    borrow mut words inverses
  ) {
    assert(descriptor.inverseBytes == 0);
    if (descriptor.flags != 0) {
      assert(descriptor.flags == 12);
    }

    // Each generated body mirrors exactly the forward window. The second
    // column in each product holds the byte count for that callable.
    assert(descriptor.forward == callables[index]);
    assert(descriptor.forwardBytes == callables[MAX_CALLABLES + index]);
    assert(inverses[index] == inverse);
    assert(inverses[MAX_CALLABLES + index] == descriptor.forwardBytes);
  }

  private long writeBodies(
    borrow byteview source,
    long callableCount,
    long generated,
    borrow mut words callables,
    borrow mut words inverses,
    borrow byteview inverseCode,
    long strings,
    borrow mut words ids,
    borrow mut bytes output,
    long functions,
    long code
  ) {
    Section original = sectionAt(source, 5);
    long count = readUnsigned(output, functions, 4);
    assert(callableCount < count + 1);
    assert(count < MAX_CALLABLES + 2);

    long cursor = 0;
    long inverse = 0;
    long inserted = 0;
    long index = 0;
    while (index < count) limit 65 {
      long row = functions + 4 + index * DESCRIPTOR_BYTES;
      Descriptor body = readDescriptor(output, row);
      rename(output, row + 4, strings, ids);
      word(output, row + 12, cursor);
      copyBytes(
        source,
        original.start + body.forward,
        body.forwardBytes,
        output,
        code + cursor
      );
      cursor += body.forwardBytes;

      // An inserted inverse shifts all later bodies. Rebase the inverse
      // offset even for a stub whose inverse came from the forward file.
      boolean generate = false;
      if (0 < generated) {
        if (index < callableCount) {
          generate = 0 < inverses[MAX_CALLABLES + index];
        }
      }

      if (generate) {
        checkGenerated(body, index, inverse, callables, inverses);
        inserted += 1;
        word(output, row + 8, body.flags + 1);
        word(output, row + 20, cursor);
        word(output, row + 24, body.forwardBytes);
        copyBytes(inverseCode, inverse, body.forwardBytes, output, code + cursor);
        cursor += body.forwardBytes;
        inverse += body.forwardBytes;
      } else {
        if (0 < body.inverseBytes) {
          assert(body.inverseBytes == body.forwardBytes);
          word(output, row + 20, cursor);
          copyBytes(
            source,
            original.start + body.inverse,
            body.inverseBytes,
            output,
            code + cursor
          );
          cursor += body.inverseBytes;
        }
      }

      index += 1;
    }

    assert(inserted == generated);
    return cursor;
  }

  private long writeClaims(
    long count,
    long callableCount,
    borrow mut words proofs,
    borrow mut words ids,
    borrow mut bytes output,
    long start
  ) {
    long length = PROOF_WORD_BYTES + count * CLASSICAL_PROOF_DESCRIPTOR_BYTES;
    assert(artifactRange(start, length, bufferLength(output)));
    word(output, start, count);

    long index = 0;
    while (index < count) limit MAX_SOURCE_PROOFS {
      long subject = proofs[SOURCE_PROOF_SUBJECT_ROW + index];
      long rule = proofs[SOURCE_PROOF_RULE_ROW + index];
      long argument = proofs[SOURCE_PROOF_ARGUMENT_ROW + index];
      long low = argument % WORD_RADIX;
      long high = argument / WORD_RADIX;
      if (argument == -1) {
        low = WORD_RADIX - 1;
        high = WORD_RADIX - 1;
      }

      assert(-1 < subject);
      assert(subject < callableCount);
      assert(classicalProofArgumentValid(rule, low, high));
      writeProofDescriptor(output, start, index, ids[index], rule, subject, low, high);
      index += 1;
    }

    return length;
  }

  /// Stages the complete rewrite before publishing the artifact or its identity.
  public SourceProductArtifactPlan publishClassicalSourceProductArtifact(
    long relocationCount,
    borrow byteview forwardArtifact,
    long forwardArtifactLength,
    long callableCount,
    long reversibleCallableCount,
    borrow mut words callableRows,
    borrow mut words inverseRows,
    borrow byteview inverseCode,
    borrow byteview proofNames,
    long proofCount,
    borrow mut words proofs,
    borrow mut bytes output,
    borrow mut bytes identity
  ) {
    // The verifier checks directory order and code windows. Require the
    // six forward sections so an earlier proof table cannot disappear.
    assert(forwardArtifactLength < ARTIFACT_BYTES + 1);
    assert(verifyLinkedArtifact(forwardArtifact, forwardArtifactLength) == 1);
    assert(readUnsigned(forwardArtifact, 24, 4) == 6);
    assert(0 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(-1 < reversibleCallableCount);
    if (0 < reversibleCallableCount) {
      assert(reversibleCallableCount < callableCount + 1);
      assert(bufferLength(callableRows) == CALLABLE_ROWS);
      assert(bufferLength(inverseRows) == INVERSE_ROWS);
      assert(bufferLength(inverseCode) == MAX_CODE_BYTES);
    }

    assert(bufferLength(output) == ARTIFACT_BYTES);
    assert(bufferLength(identity) == 32);
    region staging = new region(/* bytes= */ STAGING_BYTES, /* allocations= */ 5);
    bytes sections = allocateBytes(staging, ARTIFACT_BYTES);
    words starts = allocate(staging, DIRECTORY_ROWS);
    words lengths = allocate(staging, DIRECTORY_ROWS);
    words ids = allocate(staging, MAX_SOURCE_PROOF_STRINGS);
    words proofIds = allocate(staging, SOURCE_PROOF_STRING_ROWS);
    long strings = writeTables(
      forwardArtifact,
      proofNames,
      proofCount,
      proofs,
      proofIds,
      ids,
      sections,
      starts,
      lengths
    );
    long codeLength = writeBodies(
      forwardArtifact,
      callableCount,
      reversibleCallableCount,
      callableRows,
      inverseRows,
      inverseCode,
      strings,
      ids,
      sections,
      starts[4],
      starts[5]
    );
    set(lengths, 5, codeLength);

    long cursor = starts[5] + codeLength;
    long count = 6;
    if (0 < proofCount) {
      long length = writeClaims(proofCount, callableCount, proofs, proofIds, sections, cursor);
      set(starts, 6, cursor);
      set(lengths, 6, length);
      cursor += length;
      count += 1;
    }

    SourceProductArtifactPlan result = publishSourceProductArtifact(
      relocationCount,
      sections,
      cursor,
      count,
      starts,
      lengths,
      output,
      identity
    );
    drop(proofIds);
    drop(ids);
    drop(lengths);
    drop(starts);
    drop(sections);
    drop(staging);
    return result;
  }
}
