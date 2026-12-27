//! Emits and publishes one canonical container from final counted semantic products.

module wheeler.compiler.closure.canonical_product_emitter;

import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.compiled_function_names;
import wheeler.compiler.closure.linked_aggregate_sections;
import wheeler.compiler.closure.linked_container;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.linked_proof_section;
import wheeler.compiler.closure.linked_string_section;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.verifier;
import wheeler.core.encoding.binary;

classical class CanonicalProductEmitter {
  /// Reports the unaligned section archive extent and canonical section count.
  public record CanonicalProductSections(long length, long sectionCount) {}

  /// The root stages both sections after its last classical instruction.
  /// Register and circuit names occupy the final two string windows.
  public record QuantumWindow(
    long registers,
    long circuits,
    long workflowBytes,
    long quantumBytes
  ) {}

  /// Classical programs leave both optional section windows empty.
  public QuantumWindow noWorkflow() {
    return new QuantumWindow(0, 0, 0, 0);
  }

  // All sections except proofs use consecutive type IDs. Keep their
  // unaligned archive coordinates separate from the final file layout.
  private CanonicalProductSections directory(
    borrow mut words types,
    borrow mut words starts,
    borrow mut words lengths,
    long strings,
    long aggregates,
    long variants,
    long functions,
    long code,
    QuantumWindow workflow,
    long proofs
  ) {
    set(lengths, 0, 24);
    set(lengths, 1, strings);
    set(lengths, 2, aggregates);
    set(lengths, 3, variants);
    set(lengths, 4, functions);
    set(lengths, 5, code);

    long count = 6;
    if (0 < workflow.registers) {
      set(lengths, count, workflow.workflowBytes);
      set(lengths, count + 1, workflow.quantumBytes);
      count += 2;
    }

    long consecutive = count;
    if (0 < proofs) {
      set(lengths, count, proofs);
      set(types, count, 10);
      count += 1;
    }

    long index = 0;
    long cursor = 0;
    while (index < count) limit 9 {
      if (index < consecutive) {
        set(types, index, index + 1);
      }

      set(starts, index, cursor);
      cursor += lengths[index];
      index += 1;
    }

    return new CanonicalProductSections(cursor, count);
  }

  private void copyCode(borrow byteview code, long length, borrow mut bytes archive, long start) {
    assert(length < bufferLength(archive) - start + 1);
    long index = 0;
    while (index < length) limit MAX_LINKED_CODE_BYTES {
      setByte(archive, start + index, code[index]);
      index += 1;
    }
  }

  // Global, function and proof products carry closure rows. Aggregate names
  // still refer to the declaring module's string window.
  private void markNames(
    borrow mut words selected,
    borrow mut words source,
    long column,
    long count
  ) {
    long index = 0;
    while (index < count) limit MAX_CLOSURE_FUNCTIONS {
      set(selected, source[column + index], 1);
      index += 1;
    }
  }

  private void markLocal(borrow mut words selected, long base, long local) {
    assert(-1 < base);
    assert(-1 < local);
    assert(local < bufferLength(selected) - base);
    set(selected, base + local, 1);
  }

  private void markAggregates(
    borrow mut words selected,
    long aggregateCount,
    long caseCount,
    borrow mut words moduleBases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members
  ) {
    assert(-1 < aggregateCount);
    assert(aggregateCount < MAX_AGGREGATES + 1);
    assert(-1 < caseCount);
    assert(caseCount < MAX_CASES + 1);

    long aggregate = 0;
    while (aggregate < aggregateCount) limit MAX_AGGREGATES {
      long kind = aggregates[aggregate];
      boolean named = kind == 1;
      if (kind == 4) {
        named = true;
      }

      // Arrays and slices carry an element type instead of a field name.
      // A variant's member window covers all its cases in declaration order.
      if (named) {
        long base = moduleBases[aggregates[4096 + aggregate]];
        markLocal(selected, base, aggregates[12288 + aggregate]);

        long first = aggregates[24576 + aggregate];
        long fields = aggregates[28672 + aggregate];
        assert(-1 < first);
        assert(-1 < fields);
        assert(fields < MAX_MEMBERS - first + 1);

        long field = 0;
        while (field < fields) limit MAX_MEMBERS {
          markLocal(selected, base, members[32768 + first + field]);
          field += 1;
        }
      }

      aggregate += 1;
    }

    long row = 0;
    while (row < caseCount) limit MAX_CASES {
      long owner = cases[row];
      assert(-1 < owner);
      assert(owner < aggregateCount);
      assert(aggregates[owner] == 4);
      markLocal(selected, moduleBases[aggregates[4096 + owner]], cases[8192 + row]);
      row += 1;
    }
  }

  // A dependency's class name and synthetic library entry are useful to
  // its own verifier. Only a reference from a final product makes either
  // name part of the linked program.
  private long emitNames(
    borrow byteview archive,
    long archiveBytes,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words finalRows,
    long count,
    long rootBase,
    long rootName,
    QuantumWindow workflow,
    long globalCount,
    borrow mut words globals,
    long aggregateCount,
    long caseCount,
    borrow mut words moduleBases,
    borrow mut words aggregates,
    borrow mut words cases,
    borrow mut words members,
    long functionCount,
    borrow mut words functionNames,
    long proofCount,
    borrow mut words proofs,
    borrow mut words functionIds,
    borrow mut bytes output
  ) {
    // Leave the manifest prefix free until the name ranks are final.
    assert(23 < bufferLength(output));
    assert(0 < count);
    assert(count < 16385);
    assert(-1 < globalCount);
    assert(globalCount < MAX_GLOBALS + 1);
    assert(0 < functionCount);
    assert(functionCount < MAX_CLOSURE_FUNCTIONS + 1);
    assert(-1 < proofCount);
    assert(proofCount < MAX_CLASSICAL_PROOFS + 1);

    region arena = new region(/* bytes= */ 131072, /* allocations= */ 1);
    words selected = allocate(arena, count);
    long row = count - workflow.registers - workflow.circuits;
    assert(-1 < row);
    while (row < count) limit 16384 {
      set(selected, row, 1);
      row += 1;
    }

    markLocal(selected, rootBase, rootName);
    markNames(selected, globals, 0, globalCount);
    markNames(selected, functionNames, 0, functionCount);
    markNames(selected, proofs, PROOF_NAME_ROW, proofCount);
    markAggregates(
      selected,
      aggregateCount,
      caseCount,
      moduleBases,
      aggregates,
      cases,
      members
    );

    long extent = emitSelectedStringSectionAt(
      archive,
      archiveBytes,
      count,
      starts,
      lengths,
      selected,
      finalRows,
      output,
      /* outputStart= */ 24
    );
    drop(arena);

    resolveLinkedFunctionNameIds(functionCount, count, functionNames, finalRows, functionIds);
    return extent;
  }

  // Only register and circuit headers carry string references. The source
  // pass has already resolved all operands to declaration ordinals.
  private void bindQuantumNames(
    QuantumWindow workflow,
    borrow mut bytes archive,
    long start,
    long count,
    borrow mut words finalRows
  ) {
    long name = count - workflow.registers - workflow.circuits;
    long end = start + workflow.quantumBytes;
    long cursor = start + 4;
    long row = 0;
    while (row < workflow.registers) limit 16384 {
      assert(cursor + 11 < end);
      assert(writeUnsignedLittleEndian(archive, cursor + 4, finalRows[name], 4) == cursor + 8);
      name += 1;
      cursor += 12;
      row += 1;
    }

    cursor += 4;
    row = 0;
    while (row < workflow.circuits) limit MAX_CLOSURE_FUNCTIONS {
      assert(cursor + 15 < end);
      assert(writeUnsignedLittleEndian(archive, cursor + 4, finalRows[name], 4) == cursor + 8);
      name += 1;
      long operations = readUnsigned(archive, cursor + 12, 4);
      cursor += 16;
      while (0 < operations) limit MAX_CLOSURE_INSTRUCTIONS {
        assert(cursor + 7 < end);
        cursor += 8 + readUnsigned(archive, cursor + 4, 4) * 8;
        operations -= 1;
      }

      row += 1;
    }

    assert(cursor == end);
  }

  private void requirePayload(long kind, long capacity, long length, QuantumWindow workflow) {
    assert(-1 < length);
    assert(length < MAX_LINKED_CODE_BYTES + 1);
    assert(length < capacity + 1);
    assert(-1 < kind);
    assert(kind < 3);
    if (kind == 0) {
      assert(workflow == noWorkflow());
    } else {
      assert(0 < workflow.registers);
      assert(workflow.registers < 16385);
      assert(-1 < workflow.circuits);
      assert(workflow.circuits < MAX_CLOSURE_FUNCTIONS + 1);
      assert(35 < workflow.workflowBytes);
      assert(7 < workflow.quantumBytes);
      long space = capacity - length;
      assert(workflow.workflowBytes < space + 1);
      assert(workflow.quantumBytes < space - workflow.workflowBytes + 1);
    }
  }

  private long emitPayload(
    borrow byteview code,
    long length,
    QuantumWindow workflow,
    long count,
    borrow mut words finalRows,
    borrow mut bytes archive,
    long cursor
  ) {
    long payload = length + workflow.workflowBytes + workflow.quantumBytes;
    copyCode(code, payload, archive, cursor);
    long end = cursor + payload;
    if (0 < workflow.registers) {
      bindQuantumNames(workflow, archive, end - workflow.quantumBytes, count, finalRows);
    }

    return end;
  }

  /// Writes final sections into a private archive. The caller can release
  /// the source artifacts after copying their last string, type, and code ranges.
  public CanonicalProductSections emitCanonicalProductSections(
    ModuleManifestProduct rootManifest,
    long rootModule,
    long rootStringBase,
    long rootStringCount,
    borrow byteview stringArchive,
    long stringArchiveBytes,
    long closureStringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words finalStringRows,
    borrow mut words moduleFirstFunctions,
    borrow mut words moduleFunctionCounts,
    long globalCount,
    borrow mut words globalRows,
    long aggregateCount,
    long caseCount,
    borrow mut words moduleStringBases,
    borrow mut words aggregateRows,
    borrow mut words caseRows,
    borrow mut words memberRows,
    borrow mut words finalDescriptorRows,
    long functionCount,
    borrow mut words closureFunctionRows,
    borrow mut words closureFunctionNameRows,
    borrow mut words finalFunctionNameIds,
    long linkedTypeCount,
    borrow byteview linkedTypes,
    borrow byteview linkedCode,
    long linkedCodeBytes,
    QuantumWindow workflow,
    long proofCount,
    borrow mut words proofRows,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes sectionArchive
  ) {
    requirePayload(rootManifest.kind, bufferLength(linkedCode), linkedCodeBytes, workflow);

    long stringBytes = emitNames(
      stringArchive,
      stringArchiveBytes,
      stringStarts,
      stringLengths,
      finalStringRows,
      closureStringCount,
      rootStringBase,
      rootManifest.nameString,
      workflow,
      globalCount,
      globalRows,
      aggregateCount,
      caseCount,
      moduleStringBases,
      aggregateRows,
      caseRows,
      memberRows,
      functionCount,
      closureFunctionNameRows,
      proofCount,
      proofRows,
      finalFunctionNameIds,
      sectionArchive
    );
    long cursor = 24 + stringBytes;

    long manifestBytes = emitLinkedManifestSection(
      rootManifest,
      rootModule,
      rootStringBase,
      rootStringCount,
      closureStringCount,
      finalStringRows,
      moduleFirstFunctions,
      moduleFunctionCounts,
      sectionArchive,
      /* outputStart= */ 0
    );
    assert(manifestBytes == 24);

    long typeBytes = emitLinkedTypeSection(
      globalCount,
      globalRows,
      aggregateCount,
      closureStringCount,
      moduleStringBases,
      finalStringRows,
      aggregateRows,
      memberRows,
      finalDescriptorRows,
      sectionArchive,
      cursor
    );
    cursor += typeBytes;

    long variantBytes = emitLinkedVariantSection(
      aggregateCount,
      caseCount,
      closureStringCount,
      moduleStringBases,
      finalStringRows,
      aggregateRows,
      caseRows,
      memberRows,
      finalDescriptorRows,
      sectionArchive,
      cursor
    );
    cursor += variantBytes;

    long functionBytes = emitLinkedFunctionSectionAt(
      functionCount,
      closureFunctionRows,
      closureStringCount,
      finalFunctionNameIds,
      linkedTypeCount,
      linkedTypes,
      linkedCodeBytes,
      sectionArchive,
      cursor
    );
    cursor += functionBytes;

    cursor = emitPayload(
      linkedCode,
      linkedCodeBytes,
      workflow,
      closureStringCount,
      finalStringRows,
      sectionArchive,
      cursor
    );

    long proofBytes = 0;
    if (0 < proofCount) {
      proofBytes = emitLinkedProofSection(
        proofCount,
        functionCount,
        workflow.circuits,
        closureStringCount,
        proofRows,
        finalStringRows,
        sectionArchive,
        cursor
      );
    }

    return directory(
      sectionTypes,
      sectionStarts,
      sectionLengths,
      stringBytes,
      typeBytes,
      variantBytes,
      functionBytes,
      linkedCodeBytes,
      workflow,
      proofBytes
    );
  }

  /// Both publication paths verify the same private bytes. The identity
  /// publisher hashes these bytes before changing either caller buffer.
  public bytes stageCanonicalProduct(
    borrow byteview sectionArchive,
    CanonicalProductSections sections,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut region staging,
    long length
  ) {
    bytes artifact = allocateBytes(staging, length);
    long emitted = emitCanonicalContainer(
      sectionArchive,
      sections.length,
      sections.sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      artifact
    );
    assert(emitted == length);
    assert(verifyLinkedArtifact(artifact, length) == 1);
    return artifact;
  }

  /// Assembles and semantically verifies private bytes before changing caller output.
  public long publishCanonicalProductContainer(
    borrow byteview sectionArchive,
    CanonicalProductSections sections,
    borrow mut words sectionTypes,
    borrow mut words sectionStarts,
    borrow mut words sectionLengths,
    borrow mut bytes output
  ) {
    long artifactBytes = canonicalContainerLength(
      sectionArchive,
      sections.length,
      sections.sectionCount,
      sectionTypes,
      sectionStarts,
      sectionLengths
    );
    assert(artifactBytes < bufferLength(output) + 1);

    region staging = new region(/* bytes= */ CANONICAL_CONTAINER_BYTE_LIMIT, /* allocations= */ 1);
    bytes stagedArtifact = stageCanonicalProduct(
      sectionArchive,
      sections,
      sectionTypes,
      sectionStarts,
      sectionLengths,
      staging,
      artifactBytes
    );

    long outputByte = 0;
    while (outputByte < artifactBytes) limit CANONICAL_CONTAINER_BYTE_LIMIT {
      setByte(output, outputByte, stagedArtifact[outputByte]);
      outputByte += 1;
    }

    drop(stagedArtifact);
    drop(staging);
    return artifactBytes;
  }
}
