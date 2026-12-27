//! Append the root's workflow, circuits and claims to the private link products.

module wheeler.compiler.closure.quantum_products;

import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.canonical_product_emitter;
import wheeler.compiler.closure.circuit_operations;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.executable_products;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.quantum_members;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_workflow;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.proof_rules;
import wheeler.core.encoding.binary;

classical class QuantumProducts {
  private const long RESUME = QUANTUM_ROWS;
  private const long STACK_WORDS = RESUME + QUANTUM_ROWS;
  private const long ARENA = 8 * (QUANTUM_MEMBERS + OPERATION_ROWS + STACK_WORDS);
  private const long VISITS = 3 * MAX_CLOSURE_INSTRUCTIONS;

  private long word(borrow mut bytes code, long start, long value) {
    long end = writeUnsignedLittleEndian(code, start, value, 4);
    assert(end == start + 4);
    return end;
  }

  // Every circuit has at least one direct operation on its register.
  // Each expansion therefore visits at most one call and one return
  // per operation. A saved cursor also marks a circuit on the stack.
  private long expand(
    borrow mut words products,
    borrow mut words stack,
    borrow mut bytes code,
    long start,
    long root,
    long remaining
  ) {
    long register = products[CIRCUIT_REGISTER + root];
    long circuit = root;
    long token = products[OPERATION_START + root];
    long cursor = start + 4;
    long count = 0;
    while (true) limit VISITS {
      if (token == products[OPERATION_END + circuit]) {
        if (circuit == root) {
          break;
        }

        circuit = stack[circuit];
        token = stack[RESUME + circuit];
        set(stack, RESUME + circuit, 0);
      } else {
        long header = products[token];
        if (header < 0) {
          long target = -1 - header;
          assert(products[CIRCUIT_REGISTER + target] == register);
          set(stack, RESUME + circuit, token + 1);
          assert(stack[RESUME + target] == 0);
          set(stack, target, circuit);
          circuit = target;
          token = products[OPERATION_START + circuit];
        } else {
          assert(count < remaining);
          long end = token + 1 + header / FIELD_UNIT;
          while (token < end) limit 5 {
            cursor = writeProductWord(products[token], code, cursor);
            token += 1;
          }

          count += 1;
        }
      }
    }

    assert(word(code, start, count) == start + 4);
    return cursor;
  }

  private long writeCircuits(
    borrow mut words members,
    borrow mut words products,
    borrow mut words stack,
    borrow mut bytes code,
    long start
  ) {
    // Register and circuit name IDs depend on the final string ranking.
    // Leave room for each ID alongside its declaration ordinal.
    long cursor = word(code, start, members[REGISTERS]);
    long row = 0;
    while (row < members[REGISTERS]) limit QUANTUM_ROWS {
      cursor = word(code, cursor, row);
      cursor = word(code, cursor + 4, members[REGISTER_WIDTH + row]);
      row += 1;
    }

    cursor = word(code, cursor, members[CIRCUITS]);
    row = 0;
    long remaining = MAX_CLOSURE_INSTRUCTIONS;
    while (row < members[CIRCUITS]) limit QUANTUM_ROWS {
      cursor = word(code, cursor, row);
      cursor = word(code, cursor + 4, products[CIRCUIT_REGISTER + row]);
      long next = expand(products, stack, code, cursor, row, remaining);
      remaining -= readUnsigned(code, cursor, 4);
      cursor = next;
      row += 1;
    }

    return cursor;
  }

  private void bindClaims(
    ExecutableWindow window,
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words proofs
  ) {
    assert(window.proofs + members[CLAIMS] < MAX_SOURCE_PROOFS + 1);
    long index = 0;
    while (index < members[CLAIMS]) limit MAX_SOURCE_PROOFS {
      long name = members[CLAIM_NAME + index];
      long row = window.proofs + index;
      long subject = quantumName(frame, archive, members, CIRCUIT_NAME, name + 4);
      assert(-1 < subject);
      set(proofs, PROOF_NAME_ROW + row, window.strings + index);
      set(proofs, PROOF_SUBJECT_ROW + row, subject);
      if (frame[SYMBOL + name + 2] == TOKEN_ADJOINT) {
        set(proofs, PROOF_RULE_ROW + row, PROOF_GENERATED_ADJOINT);
        set(proofs, PROOF_ARGUMENT_LOW_ROW + row, 4294967295);
        set(proofs, PROOF_ARGUMENT_HIGH_ROW + row, 4294967295);
      } else {
        assert(frame[SYMBOL + name + 2] == TOKEN_EQUIVALENT);
        long related = quantumName(frame, archive, members, CIRCUIT_NAME, name + 6);
        assert(-1 < related);
        set(proofs, PROOF_RULE_ROW + row, PROOF_CIRCUIT_EQUIVALENCE);
        set(proofs, PROOF_ARGUMENT_LOW_ROW + row, related);
        set(proofs, PROOF_ARGUMENT_HIGH_ROW + row, 0);
      }

      index += 1;
    }
  }

  private long appendNames(
    ExecutableWindow window,
    borrow mut words frame,
    borrow mut words members,
    borrow byteview archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes strings
  ) {
    long cursor = window.nameBytes;
    long claims = members[CLAIMS];
    long registers = claims + members[REGISTERS];
    long count = registers + members[CIRCUITS];
    assert(count < bufferLength(starts) - window.strings + 1);
    long row = 0;
    while (row < count) limit MAX_COMPILER_TOKENS {
      long token = 0;
      if (row < claims) {
        token = members[CLAIM_NAME + row];
      } else {
        if (row < registers) {
          token = members[REGISTER_NAME + row - claims];
        } else {
          token = members[CIRCUIT_NAME + row - registers];
        }
      }

      long size = frame[TOKEN_SIZE + token];
      assert(size < MAX_QUALIFIED_NAME_BYTES + 1);
      assert(size < bufferLength(strings) - cursor + 1);
      set(starts, window.strings + row, cursor);
      set(lengths, window.strings + row, size);
      long byteIndex = 0;
      while (byteIndex < size) limit MAX_QUALIFIED_NAME_BYTES {
        setByte(strings, cursor, archive[frame[POSITION + token] + byteIndex]);
        cursor += 1;
        byteIndex += 1;
      }

      row += 1;
    }

    return cursor;
  }

  /// Only the final root may own a workflow. Reuse the remaining code
  /// capacity for both sections. The function descriptors end before them.
  public ExecutableWindow appendQuantumProducts(
    ExecutableWindow window,
    long domain,
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow mut words constants,
    borrow mut words proofs,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut bytes code
  ) {
    region scratch = new region(/* bytes= */ ARENA, /* allocations= */ 3);
    words members = allocate(scratch, QUANTUM_MEMBERS);
    words products = allocate(scratch, OPERATION_ROWS);
    words stack = allocate(scratch, STACK_WORDS);
    indexQuantumMembers(source, kinds, starts, lengths, frame, names, constants, members);
    bindCircuitOperations(frame, members, table, archive, names, products);
    bindClaims(window, frame, members, archive, proofs);
    long nameEnd = appendNames(
      window,
      frame,
      members,
      archive,
      stringStarts,
      stringLengths,
      strings
    );
    long extra = members[CLAIMS] + members[REGISTERS] + members[CIRCUITS];
    long workflowEnd = writeSourceWorkflow(
      frame,
      members,
      table,
      archive,
      names,
      code,
      window.codeBytes
    );
    long end = writeCircuits(members, products, stack, code, workflowEnd);
    QuantumWindow workflow = new QuantumWindow(
      members[REGISTERS],
      members[CIRCUITS],
      workflowEnd - window.codeBytes,
      end - workflowEnd
    );
    long proofCount = window.proofs + members[CLAIMS];
    drop(stack);
    drop(products);
    drop(members);
    drop(scratch);

    ModuleManifestProduct root = window.root;
    return new ExecutableWindow(
      window.functions,
      window.instructions,
      window.codeBytes,
      window.typeCount,
      window.strings + extra,
      nameEnd,
      window.globals,
      proofCount,
      new ModuleManifestProduct(
        root.nameString,
        root.entryFunction,
        root.maxHistory,
        domain,
        root.maxStepsLow,
        root.maxStepsHigh
      ),
      window.rootBase,
      window.rootStrings + extra,
      window.layouts,
      workflow
    );
  }
}
