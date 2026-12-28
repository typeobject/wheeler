//! Appends original body products to the private executable before verification.

module wheeler.compiler.closure.executable_bodies;

import wheeler.compiler.closure.body_catalog;
import wheeler.compiler.closure.body_expressions;
import wheeler.compiler.closure.body_frame;
import wheeler.compiler.closure.body_statements;
import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.closure.classical_proof_products;
import wheeler.compiler.closure.executable_layouts;
import wheeler.compiler.closure.executable_products;
import wheeler.compiler.closure.generated_inverse_products;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.packed_frame;
import wheeler.compiler.closure.quantum_products;
import wheeler.compiler.closure.source_classical_coverage;
import wheeler.compiler.closure.source_classical_proofs;
import wheeler.compiler.closure.source_global_schema;
import wheeler.compiler.closure.source_module_name_products;
import wheeler.compiler.closure.source_module_strings;
import wheeler.compiler.closure.source_string_ranges;
import wheeler.compiler.compiler_program_limits;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.encoding;
import wheeler.compiler.module_headers;
import wheeler.compiler.opcodes;
import wheeler.compiler.proof_rules;
import wheeler.compiler.proof_verifier;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.type_codes;
import wheeler.core.encoding.binary;

classical class ExecutableBodies {
  private const long FUNCTIONS = 64;
  private const long MAX_INSTRUCTIONS_PER_MODULE = 4096;
  private const long STRINGS = 16384;
  private const long PACK_BYTES = 8 * PACKED_FRAME_ROWS + PACKED_SOURCE_BYTES;
  private const long METADATA_BYTES = 8 * (
    2 * MAX_SOURCE_MODULE_STRINGS + FUNCTIONS + LINKED_MODULE_NAME_ROWS + SOURCE_PROOF_ROWS
  ) + MAX_SOURCE_STRING_BYTES + SOURCE_PROOF_NAMES;
  private const long BODY_BYTES = 8 * (4 * MAX_COMPILER_TOKENS + BODY_FRAME_ROWS)
    + MAX_SOURCE_STRING_BYTES;

  /// Positions in the original archive. Entries and function ordinals are
  /// local to this module until the closure assigns the function prefix.
  public record BodySource(
    long owner,
    long modules,
    long start,
    long length,
    long moduleStart,
    long moduleLength,
    long classStart,
    long classLength,
    long first,
    long count,
    long entry,
    boolean root,
    boolean packed
  ) {}

  private record SourceNames(long count, long size, long globals, long proofs, long classId) {}

  private void appendGlobals(
    BodySource input,
    long base,
    long count,
    borrow mut words products,
    borrow mut words globals,
    borrow mut words frame,
    borrow mut bytes scratch
  ) {
    if (input.root == false) {
      assert(count == 0);
    }

    set(frame, STATE_COUNT, count);
    long row = 0;
    while (row < count) limit LINKED_STATE_ROWS {
      long product = SOURCE_MODULE_GLOBAL_START + row;
      long start = products[product + 3 * LINKED_STATE_ROWS];
      set(frame, STATE_START + row, input.start + start);
      set(frame, STATE_SIZE + row, products[product + LINKED_STATE_ROWS]);

      // Split signed values through the canonical writer. Division would
      // truncate a negative high word towards zero.
      long value = products[product + 2 * LINKED_STATE_ROWS];
      assert(writeSignedLittleEndian(scratch, 0, value, 8) == 8);
      set(globals, row, base + products[product + SOURCE_GLOBAL_COLUMNS * LINKED_STATE_ROWS]);
      set(globals, MAX_GLOBALS + row, TYPE_SIGNED);
      set(globals, 2 * MAX_GLOBALS + row, readUnsigned(scratch, 0, 4));
      set(globals, 3 * MAX_GLOBALS + row, readUnsigned(scratch, 4, 4));
      set(globals, 4 * MAX_GLOBALS + row, input.owner);
      row += 1;
    }
  }

  private SourceNames appendNames(
    BodySource input,
    ExecutableWindow before,
    SourceModuleNamePlan names,
    borrow byteview local,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words ids,
    borrow mut words functionNames,
    borrow mut bytes strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths
  ) {
    long base = before.strings;
    long cursor = before.nameBytes;
    assert(names.stringCount < STRINGS - base + 1);
    assert(names.stringBytes < bufferLength(strings) - cursor + 1);
    long row = 0;
    while (row < names.stringCount) limit MAX_SOURCE_MODULE_STRINGS {
      set(stringStarts, base + row, cursor + starts[row]);
      set(stringLengths, base + row, lengths[row]);
      row += 1;
    }

    long offset = 0;
    while (offset < names.stringBytes) limit MAX_SOURCE_STRING_BYTES {
      setByte(strings, cursor + offset, local[offset]);
      offset += 1;
    }

    long function = 0;
    while (function < input.count) limit FUNCTIONS {
      set(functionNames, input.first + function, base + ids[function]);
      function += 1;
    }

    return new SourceNames(
      base + names.stringCount,
      cursor + names.stringBytes,
      names.globalCount,
      before.proofs,
      names.classNameId
    );
  }

  private SourceNames appendProofs(
    BodySource input,
    SourceNames before,
    borrow byteview archive,
    long count,
    borrow byteview names,
    borrow mut words products,
    borrow mut words proofs,
    borrow mut bytes strings,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes scratch
  ) {
    assert(count < MAX_CLASSICAL_PROOFS - before.proofs + 1);
    assert(count < STRINGS - before.count + 1);
    long cursor = before.size;
    long index = 0;
    while (index < count) limit MAX_SOURCE_PROOFS {
      long name = before.count + index;
      long width = products[SOURCE_PROOF_LENGTH_ROW + index];
      set(starts, name, cursor);
      set(lengths, name, width);
      long offset = 0;
      while (offset < width) limit MAX_QUALIFIED_NAME_BYTES {
        setByte(strings, cursor + offset, names[products[index] + offset]);
        offset += 1;
      }

      cursor += width;
      if (input.root == false) {
        cursor = qualifyExecutableName(
          archive,
          input.moduleStart,
          input.moduleLength,
          name,
          name,
          cursor,
          starts,
          lengths,
          strings
        );
      }

      long row = before.proofs + index;
      long argument = products[SOURCE_PROOF_ARGUMENT_ROW + index];
      assert(writeSignedLittleEndian(scratch, 0, argument, 8) == 8);
      set(proofs, row, input.owner);
      set(proofs, PROOF_NAME_ROW + row, name);
      set(proofs, PROOF_RULE_ROW + row, products[SOURCE_PROOF_RULE_ROW + index]);
      set(
        proofs,
        PROOF_SUBJECT_ROW + row,
        input.first + products[SOURCE_PROOF_SUBJECT_ROW + index]
      );
      set(proofs, PROOF_ARGUMENT_LOW_ROW + row, readUnsigned(scratch, 0, 4));
      set(proofs, PROOF_ARGUMENT_HIGH_ROW + row, readUnsigned(scratch, 4, 4));
      index += 1;
    }

    return new SourceNames(
      before.count + count,
      cursor,
      before.globals,
      before.proofs + count,
      before.classId
    );
  }

  private SourceNames metadata(
    BodySource input,
    ExecutableWindow before,
    borrow utf8 source,
    borrow byteview archive,
    borrow byteview names,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words effects,
    borrow mut words constants,
    borrow mut words frame,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words pairs,
    borrow mut words functionNames,
    borrow mut bytes strings,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words globals,
    borrow mut words proofs
  ) {
    region scratch = new region(/* bytes= */ METADATA_BYTES, /* allocations= */ 7);
    bytes local = allocateBytes(scratch, MAX_SOURCE_STRING_BYTES);
    words offsets = allocate(scratch, MAX_SOURCE_MODULE_STRINGS);
    words widths = allocate(scratch, MAX_SOURCE_MODULE_STRINGS);
    words ids = allocate(scratch, FUNCTIONS);
    words products = allocate(scratch, LINKED_MODULE_NAME_ROWS);

    // The delimiter map is empty until body scanning. Its rows can hold
    // all state fronts without borrowing the smaller function ID column.
    SourceModuleNamePlan plan = materializeSourceModuleNames(
      input.entry,
      source,
      archive,
      input.classStart,
      input.classLength,
      archive,
      input.moduleStart,
      input.moduleLength,
      input.first,
      input.count,
      names,
      nameStarts,
      nameLengths,
      names,
      constants,
      kinds,
      starts,
      lengths,
      pairs,
      LINKED_STATE_ROWS,
      local,
      offsets,
      widths,
      ids,
      products
    );

    // The library name occupies source row zero before sorting. Save its
    // final ID while the permutation is live. It has no source callable.
    if (input.root) {
      if (input.entry < 0) {
        assert(input.count < FUNCTIONS);
        assert(input.first + input.count < MAX_CLOSURE_FUNCTIONS);
        set(functionNames, input.first + input.count, before.strings + products[0]);
      }
    }

    set(frame, TOKEN_END, plan.tokenCount);
    bytes proofNames = allocateBytes(scratch, SOURCE_PROOF_NAMES);
    words claims = allocate(scratch, SOURCE_PROOF_ROWS);
    SourceClassicalCoveragePlan coverage = bindScannedClassicalCoverage(
      input.entry,
      source,
      input.first,
      input.count,
      effects,
      local,
      plan.stringBytes,
      plan.stringCount,
      offsets,
      widths,
      ids,
      names,
      constants,
      kinds,
      starts,
      lengths,
      plan.tokenCount,
      plan.hasClaims,
      proofNames,
      claims
    );
    assert(coverage.valid);

    SourceNames result = appendNames(
      input,
      before,
      plan,
      local,
      offsets,
      widths,
      ids,
      functionNames,
      strings,
      stringStarts,
      stringLengths
    );
    appendGlobals(input, before.strings, plan.globalCount, products, globals, frame, local);
    result = appendProofs(
      input,
      result,
      archive,
      coverage.proofCount,
      proofNames,
      claims,
      proofs,
      strings,
      stringStarts,
      stringLengths,
      local
    );
    drop(claims);
    drop(proofNames);
    drop(products);
    drop(ids);
    drop(widths);
    drop(offsets);
    drop(local);
    drop(scratch);
    return result;
  }

  // Header binding already established the type spans. Walk backwards
  // from each comma or closing parenthesis to find the parameter name.
  private void parameters(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    long function,
    long open
  ) {
    long close = open - 1;
    assert(frame[SYMBOL + close] == PUNCTUATION_CLOSE_PAREN);
    long token = frame[MATE + close] + 1;
    long first = table[BODY_FIRST + function];
    long count = table[BODY_ARITY + function];
    long index = 0;
    while (index < count) limit MAX_CALLABLE_PARAMETERS {
      long start = token;
      while (token < close) limit MAX_COMPILER_TOKENS {
        if (frame[SYMBOL + token] == PUNCTUATION_COMMA) {
          break;
        }

        token += 1;
      }

      assert(start + 1 < token);
      long type = table[BODY_PARAMETER + first + index];
      assert(bodyBinding(frame, archive, token - 1, type) == index);
      index += 1;
      if (index < count) {
        assert(token < close);
        token += 1;
      }
    }

    assert(token == close);
  }

  private long descriptor(
    BodySource input,
    long function,
    long start,
    long cursor,
    borrow mut words frame,
    borrow mut words table,
    borrow mut words functions,
    borrow mut bytes types
  ) {
    long flags = 0;
    long first = cursor;
    if (0 < frame[EXPECTED_TYPE]) {
      storeLinkedType(types, cursor, frame[EXPECTED_TYPE], true);
      cursor += 1;
      flags = 4;
    }

    long local = 0;
    while (local < frame[LOCAL_END]) limit INTERPRETER_LOCAL_WIDTH {
      storeLinkedType(types, cursor, frame[LOCAL_TYPE + local], true);
      local += 1;
      cursor += 1;
    }

    // Both directions share the descriptor and its type prefix. The
    // inverse occupies the next code range and counts toward both limits.
    long forward = frame[CODE_END] - start;
    long effect = table[BODY_EFFECT + function];
    if (reversibleMethod(effect)) {
      if (flags == 0) {
        // The descriptor stores the reversible and coherent bits one
        // place below their positions in the source modifier mask.
        flags = effect / MEMBER_REV;
      } else {
        flags = 13;
      }

      long end = frame[CODE_END];
      set(functions, 6 * MAX_CLOSURE_FUNCTIONS + function, end);
      set(functions, 7 * MAX_CLOSURE_FUNCTIONS + function, forward);
    }

    set(functions, function, input.owner);
    set(functions, MAX_CLOSURE_FUNCTIONS + function, function - input.first);
    set(functions, 2 * MAX_CLOSURE_FUNCTIONS + function, flags);
    set(functions, 3 * MAX_CLOSURE_FUNCTIONS + function, input.owner);
    set(functions, 4 * MAX_CLOSURE_FUNCTIONS + function, start);
    set(functions, 5 * MAX_CLOSURE_FUNCTIONS + function, forward);
    set(functions, 8 * MAX_CLOSURE_FUNCTIONS + function, table[BODY_ARITY + function]);
    set(functions, 9 * MAX_CLOSURE_FUNCTIONS + function, local);
    set(functions, 10 * MAX_CLOSURE_FUNCTIONS + function, first);
    set(functions, 11 * MAX_CLOSURE_FUNCTIONS + function, cursor - first);
    return cursor;
  }

  private void writeCallable(
    borrow mut words frame,
    borrow mut words table,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut bytes code,
    long function,
    long open,
    long close,
    boolean entry
  ) {
    set(frame, LOCAL_END, 0);
    set(frame, BODY_PC, 0);
    set(frame, EXPECTED_TYPE, table[BODY_RESULT + function]);
    parameters(frame, table, archive, function, open);
    boolean reversible = reversibleMethod(table[BODY_EFFECT + function]);
    boolean slot = false;
    if (reversible) {
      slot = 0 < frame[EXPECTED_TYPE];
      if (slot == false) {
        assert(frame[LOCAL_END] == 0);
      }
    }

    // A workflow owns its entry statements. The classical function
    // directory still needs a single halt at the declared entry ID.
    if (entry) {
      if (0 < classDomain(frame[SYMBOL])) {
        close = open + 1;
      }
    }

    if (slot) {
      writeBodyResult(frame, table, archive, code, open + 1, close);
    } else {
      writeBodyStatements(
        frame,
        table,
        archive,
        names,
        strings,
        code,
        open + 1,
        close,
        reversible
      );
    }

    if (frame[EXPECTED_TYPE] == 0) {
      long opcode = OPCODE_RETURN;
      if (entry) {
        opcode = OPCODE_HALT;
      }

      bodyInstruction(
        frame,
        writeInstructionHeader(code, frame[CODE_END], opcode, INSTRUCTION_FORM_NULLARY)
      );
    }
  }

  // Declaration order lets the next search resume after the previous
  // body. Check both endpoints against the original source coordinates.
  private long bodyToken(borrow mut words frame, long token, long position, long length) {
    while (token < frame[TOKEN_END]) limit MAX_COMPILER_TOKENS {
      if (position == frame[POSITION + token]) {
        break;
      }

      token += 1;
    }

    assert(token < frame[TOKEN_END]);
    assert(frame[SYMBOL + token] == PUNCTUATION_OPEN_BRACE);
    long close = frame[MATE + token];
    assert(frame[POSITION + close] + 1 == position + length);
    return token;
  }

  // The graph selects the manifest owner. A library root has no entry
  // until all declared functions have their final instruction ranges.
  private ExecutableWindow finishModule(
    BodySource input,
    ExecutableWindow before,
    SourceNames published,
    long instructions,
    long codeEnd,
    long typeCount
  ) {
    assert(instructions < MAX_CLOSURE_INSTRUCTIONS - before.instructions + 1);
    ModuleManifestProduct root = before.root;
    if (input.root) {
      // Charge the final library halt to this module as well as the link.
      if (input.entry < 0) {
        assert(instructions < MAX_INSTRUCTIONS_PER_MODULE);
      }

      root = new ModuleManifestProduct(published.classId, input.entry, 4000000, 0, 4000000, 0);
    }

    return new ExecutableWindow(
      input.first + input.count,
      before.instructions + instructions,
      codeEnd,
      typeCount,
      published.count,
      published.size,
      published.globals,
      published.proofs,
      root,
      before.strings,
      published.count - before.strings,
      before.layouts,
      before.workflow
    );
  }

  // Removing even one read can make a false claim appear true. Check the
  // original instruction stream before the packer discards its scratch.
  private void checkOriginalSteps(
    borrow byteview raw,
    long length,
    long function,
    borrow mut words proofs,
    long first,
    long end
  ) {
    long count = -1;
    long row = first;
    while (row < end) limit MAX_SOURCE_PROOFS {
      if (proofs[PROOF_SUBJECT_ROW + row] == function) {
        if (proofs[PROOF_RULE_ROW + row] == PROOF_STATIC_STEP_BOUND) {
          if (count < 0) {
            count = straightLineInstructionCount(raw, 0, length);
            assert(0 < count);
          }

          assert(proofs[PROOF_ARGUMENT_HIGH_ROW + row] == 0);
          assert(count < proofs[PROOF_ARGUMENT_LOW_ROW + row] + 1);
        }
      }

      row += 1;
    }
  }

  private ExecutableWindow writeFunctions(
    BodySource input,
    ExecutableWindow before,
    SourceNames published,
    borrow byteview archive,
    borrow byteview names,
    borrow byteview strings,
    borrow mut words frame,
    borrow mut words table,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words functions,
    borrow mut words proofs,
    borrow mut bytes types,
    borrow mut bytes code
  ) {
    // Unpacked code can be larger than the entire caller output. Stage
    // one function separately and charge only its final layout to the link.
    long scratchRows = 1;
    long scratchBytes = 1;
    if (input.packed) {
      scratchRows = PACKED_FRAME_ROWS;
      scratchBytes = PACKED_SOURCE_BYTES;
    }

    region scratch = new region(/* bytes= */ PACK_BYTES, /* allocations= */ 2);
    words plan = allocate(scratch, scratchRows);
    bytes raw = allocateBytes(scratch, scratchBytes);
    set(frame, CODE_END, before.codeBytes);
    set(frame, BODY_OWNER, input.owner);
    long instructions = 0;
    long typeCount = before.typeCount;
    long token = 0;
    long row = 0;
    while (row < input.count) limit FUNCTIONS {
      long function = input.first + row;
      long start = frame[CODE_END];
      token = bodyToken(frame, token, bodyStarts[function], bodyLengths[function]);
      long close = frame[MATE + token];

      boolean reversible = reversibleMethod(table[BODY_EFFECT + function]);
      boolean pack = input.packed;
      if (reversible) {
        pack = false;
      }

      if (pack) {
        set(frame, CODE_END, 0);
        writeCallable(
          frame,
          table,
          archive,
          names,
          strings,
          raw,
          function,
          token,
          close,
          row == input.entry
        );
        if (before.proofs < published.proofs) {
          checkOriginalSteps(
            raw,
            frame[CODE_END],
            function,
            proofs,
            before.proofs,
            published.proofs
          );
        }

        packBodyFrame(plan, frame, raw, code, start, table[BODY_ARITY + function]);
      } else {
        writeCallable(
          frame,
          table,
          archive,
          names,
          strings,
          code,
          function,
          token,
          close,
          row == input.entry
        );
      }

      typeCount = descriptor(
        input,
        function,
        start,
        typeCount,
        frame,
        table,
        functions,
        types
      );
      instructions += frame[BODY_PC];
      if (reversible) {
        long next = appendGeneratedInverse(code, start, frame[CODE_END], frame[BODY_PC]);
        set(frame, CODE_END, next);
        instructions += frame[BODY_PC];
      }

      assert(instructions < MAX_INSTRUCTIONS_PER_MODULE + 1);
      token = close + 1;
      row += 1;
    }

    drop(raw);
    drop(plan);
    drop(scratch);
    return finishModule(input, before, published, instructions, frame[CODE_END], typeCount);
  }

  /// Consume the original module once its dependencies have final IDs.
  /// No source-local artifact can describe an imported descriptor on its
  /// own. Keep code private until verification sees the complete layouts.
  public ExecutableWindow appendTypedModule(
    BodySource input,
    ExecutableWindow before,
    borrow byteview archive,
    borrow mut words table,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow byteview names,
    borrow mut words nameStarts,
    borrow mut words nameLengths,
    borrow mut words bodyStarts,
    borrow mut words bodyLengths,
    borrow mut words effects,
    borrow mut words constants,
    borrow mut words functions,
    borrow mut words functionNames,
    borrow mut bytes types,
    borrow mut bytes code,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut bytes strings,
    borrow mut words globals,
    borrow mut words proofs
  ) {
    assert(input.first == before.functions);
    assert(input.count < FUNCTIONS + 1);
    region scratch = new region(/* bytes= */ BODY_BYTES, /* allocations= */ 6);
    bytes raw = allocateBytes(scratch, input.length);
    copyArchiveSource(archive, input.start, raw);
    utf8 source = freezeUtf8(raw);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    words pairs = allocate(scratch, MAX_COMPILER_TOKENS);
    words frame = allocate(scratch, BODY_FRAME_ROWS);
    SourceNames published = metadata(
      input,
      before,
      source,
      archive,
      names,
      nameStarts,
      nameLengths,
      effects,
      constants,
      frame,
      kinds,
      starts,
      lengths,
      pairs,
      functionNames,
      strings,
      stringStarts,
      stringLengths,
      globals,
      proofs
    );

    indexBodyTokens(
      source,
      input.start,
      kinds,
      starts,
      lengths,
      pairs,
      frame,
      table,
      strings,
      input.owner
    );
    bindBodyQualifiers(
      frame,
      archive,
      input.start,
      starts,
      lengths,
      input.modules,
      moduleStarts,
      moduleLengths
    );
    drop(pairs);

    ExecutableWindow result = writeFunctions(
      input,
      before,
      published,
      archive,
      names,
      strings,
      frame,
      table,
      bodyStarts,
      bodyLengths,
      functions,
      proofs,
      types,
      code
    );

    long domain = classDomain(frame[SYMBOL]);
    if (0 < domain) {
      assert(input.root);
      assert(input.modules == 1);
      assert(input.packed == false);
      assert(-1 < input.entry);
      result = appendQuantumProducts(
        result,
        domain,
        source,
        kinds,
        starts,
        lengths,
        frame,
        table,
        archive,
        names,
        constants,
        proofs,
        stringStarts,
        stringLengths,
        strings,
        code
      );
    }

    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(source);
    drop(frame);
    drop(scratch);
    return result;
  }
}
