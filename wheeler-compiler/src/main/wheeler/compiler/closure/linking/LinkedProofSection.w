//! Emits canonical proof certificates from counted closure products.

module wheeler.compiler.closure.linked_proof_section;

import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.encoding;
import wheeler.compiler.proof_rules;

classical class LinkedProofSection {
  private const long MAX_FUNCTIONS = 4096;
  private const long MAX_STRINGS = 16384;

  /// Source and closure writers use the same six words. The caller checks
  /// the argument and maps the name and subject into the output tables.
  public void writeProofDescriptor(
    borrow mut bytes output,
    long table,
    long index,
    long name,
    long rule,
    long subject,
    long low,
    long high
  ) {
    long start = table + PROOF_WORD_BYTES + index * CLASSICAL_PROOF_DESCRIPTOR_BYTES;
    long cursor = writeUnsignedLittleEndian(output, start, index, PROOF_WORD_BYTES);
    cursor = writeUnsignedLittleEndian(output, cursor, name, PROOF_WORD_BYTES);
    cursor = writeUnsignedLittleEndian(output, cursor, rule, PROOF_WORD_BYTES);
    cursor = writeUnsignedLittleEndian(output, cursor, subject, PROOF_WORD_BYTES);
    cursor = writeUnsignedLittleEndian(output, cursor, low, PROOF_WORD_BYTES);
    cursor = writeUnsignedLittleEndian(output, cursor, high, PROOF_WORD_BYTES);
    assert(cursor == start + CLASSICAL_PROOF_DESCRIPTOR_BYTES);
  }

  /// Emits section type 10 after validating all final names and subjects.
  public long emitLinkedProofSection(
    long proofCount,
    long functionCount,
    long circuitCount,
    long closureStringCount,
    borrow mut words proofRows,
    borrow mut words finalStringRows,
    borrow mut bytes output,
    long outputStart
  ) {
    assert(0 < proofCount);
    assert(proofCount < MAX_CLASSICAL_PROOFS + 1);
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS + 1);
    assert(-1 < circuitCount);
    assert(circuitCount < MAX_FUNCTIONS + 1);
    assert(0 < closureStringCount);
    assert(closureStringCount < MAX_STRINGS + 1);
    assert(bufferLength(proofRows) == CLASSICAL_PROOF_ROWS);
    assert(bufferLength(finalStringRows) == MAX_STRINGS);
    assert(-1 < outputStart);

    long sectionBytes = PROOF_WORD_BYTES + proofCount * CLASSICAL_PROOF_DESCRIPTOR_BYTES;
    assert(outputStart < bufferLength(output) + 1);
    assert(sectionBytes < bufferLength(output) - outputStart + 1);
    long proof = 0;
    while (proof < proofCount) limit MAX_CLASSICAL_PROOFS {
      long sourceName = proofRows[PROOF_NAME_ROW + proof];
      long rule = proofRows[PROOF_RULE_ROW + proof];
      long subject = proofRows[PROOF_SUBJECT_ROW + proof];
      assert(-1 < sourceName);
      assert(sourceName < closureStringCount);
      assert(-1 < finalStringRows[sourceName]);
      assert(finalStringRows[sourceName] < closureStringCount);
      long low = proofRows[PROOF_ARGUMENT_LOW_ROW + proof];
      long high = proofRows[PROOF_ARGUMENT_HIGH_ROW + proof];
      assert(-1 < subject);
      if (rule == PROOF_CIRCUIT_EQUIVALENCE) {
        assert(subject < circuitCount);
        assert(high == 0);
        assert(-1 < low);
        assert(low < circuitCount);
      } else {
        if (rule == PROOF_GENERATED_ADJOINT) {
          assert(subject < circuitCount);
          assert(low == 4294967295);
          assert(high == 4294967295);
        } else {
          assert(subject < functionCount);
          assert(classicalProofArgumentValid(rule, low, high));
        }
      }

      proof += 1;
    }

    assert(
      writeUnsignedLittleEndian(output, outputStart, proofCount, PROOF_WORD_BYTES) == outputStart
        + PROOF_WORD_BYTES
    );
    proof = 0;
    while (proof < proofCount) limit MAX_CLASSICAL_PROOFS {
      writeProofDescriptor(
        output,
        outputStart,
        proof,
        finalStringRows[proofRows[PROOF_NAME_ROW + proof]],
        proofRows[PROOF_RULE_ROW + proof],
        proofRows[PROOF_SUBJECT_ROW + proof],
        proofRows[PROOF_ARGUMENT_LOW_ROW + proof],
        proofRows[PROOF_ARGUMENT_HIGH_ROW + proof]
      );
      proof += 1;
    }

    return sectionBytes;
  }
}
