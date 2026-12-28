//! Binds classical claims to source-local callables and scoped constants.

module wheeler.compiler.closure.source_classical_proofs;

import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.constant_expressions;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.proof_rules;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceClassicalProofs {
  /// Limits claims in one source independently of the closure certificate table.
  public const long MAX_SOURCE_PROOFS = 64;
  /// Counts the name start, name length, rule, subject and argument columns.
  public const long SOURCE_PROOF_COLUMNS = 5;
  /// Sizes the local claim table in words.
  public const long SOURCE_PROOF_ROWS = MAX_SOURCE_PROOFS * SOURCE_PROOF_COLUMNS;
  /// Counts source-relative declaration byte starts and lengths.
  public const long SOURCE_PROOF_ORIGIN_COLUMNS = 2;
  /// Sizes the separate origin table joined by claim ordinal.
  public const long SOURCE_PROOF_ORIGIN_ROWS = MAX_SOURCE_PROOFS * SOURCE_PROOF_ORIGIN_COLUMNS;
  /// Starts the declaration length column.
  public const long SOURCE_PROOF_ORIGIN_LENGTH_ROW = MAX_SOURCE_PROOFS;
  /// Reserves the largest admitted name for every source-local claim.
  public const long SOURCE_PROOF_NAMES = MAX_SOURCE_PROOFS * MAX_QUALIFIED_NAME_BYTES;
  /// Starts the copied name length column.
  public const long SOURCE_PROOF_LENGTH_ROW = MAX_SOURCE_PROOFS;
  /// Starts the proof rule column.
  public const long SOURCE_PROOF_RULE_ROW = SOURCE_PROOF_LENGTH_ROW + MAX_SOURCE_PROOFS;
  /// Starts the local callable subject column.
  public const long SOURCE_PROOF_SUBJECT_ROW = SOURCE_PROOF_RULE_ROW + MAX_SOURCE_PROOFS;
  /// Starts the signed argument column. An inverse has argument -1.
  public const long SOURCE_PROOF_ARGUMENT_ROW = SOURCE_PROOF_SUBJECT_ROW + MAX_SOURCE_PROOFS;

  private const long MAX_SOURCE_BYTES = 32768;
  private const long MAX_CALLABLES = 64;
  private const long MAX_STRINGS = 256;
  private const long MAX_FUNCTION_NAME_BYTES = MAX_QUALIFIED_NAME_BYTES * 2 + 2;
  private const long STAGED_ROWS = SOURCE_PROOF_ROWS + SOURCE_PROOF_ORIGIN_ROWS;

  /// Six buffers hold the module range, claims, subjects and copied names.
  public const long PROOF_BINDING_BYTES = (2 + STAGED_ROWS + MAX_CALLABLES * 3) * 8
    + SOURCE_PROOF_NAMES;
  private const long SCRATCH_BYTES = MAX_COMPILER_TOKENS * 3 * 8 + PROOF_BINDING_BYTES;

  /// Reports copied names and bound claims. Only the verifier checks the final code.
  public record SourceClassicalProofPlan(long proofCount, long nameBytes, boolean valid) {}

  private SourceClassicalProofPlan rejected() {
    return new SourceClassicalProofPlan(0, 0, false);
  }

  private long firstMember(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words moduleRange,
    long count
  ) {
    if (count < 1) {
      return -1;
    }

    long body = moduleBodyStart(source, kinds, starts, lengths, moduleRange, count);
    if (body < 0) {
      return -1;
    }

    if (classPrefixValid(source, kinds, starts, lengths, body, count) == false) {
      return -1;
    }

    return body + 4;
  }

  /// Checks the claim-free path in the caller's scratch. Walking full member
  /// fronts keeps a local named theorem from starting a declaration.
  public boolean sourceClassicalClaimsAbsent(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words moduleRange
  ) {
    assert(bufferLength(kinds) == MAX_COMPILER_TOKENS);
    assert(bufferLength(starts) == MAX_COMPILER_TOKENS);
    assert(bufferLength(lengths) == MAX_COMPILER_TOKENS);
    assert(1 < bufferLength(moduleRange));

    long count = scanSemanticTokens(source, kinds, starts, lengths);
    boolean absent = scannedClaimsAbsent(source, count, kinds, starts, lengths, moduleRange);
    clearProofScratch(kinds, starts, lengths, moduleRange);
    return absent;
  }

  /// Check member fronts without consuming the tokens a claim binder may need.
  public boolean scannedClaimsAbsent(
    borrow utf8 source,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words moduleRange
  ) {
    long cursor = firstMember(source, kinds, starts, lengths, moduleRange, count);
    boolean absent = false;
    while (-1 < cursor) limit MAX_COMPILER_TOKENS {
      if (count < cursor + 1) {
        break;
      }

      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        absent = cursor + 1 == count;
        break;
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (front.valid == false) {
        break;
      }

      if (front.kind == TOKEN_THEOREM) {
        break;
      }

      cursor = front.nextToken;
    }

    return absent;
  }

  /// Restore the empty columns that the structured target pass lends us.
  public void clearProofScratch(
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words moduleRange
  ) {
    long clear = 0;
    while (clear < MAX_COMPILER_TOKENS) limit MAX_COMPILER_TOKENS {
      set(kinds, clear, 0);
      set(starts, clear, 0);
      set(lengths, clear, 0);
      clear += 1;
    }

    set(moduleRange, 0, 0);
    set(moduleRange, 1, 0);
  }

  private boolean matches(
    borrow utf8 source,
    long start,
    long length,
    borrow byteview names,
    long offset,
    long size
  ) {
    if (length != size) {
      return false;
    }

    if (MAX_QUALIFIED_NAME_BYTES < size) {
      return false;
    }

    long index = 0;
    while (index < size) limit MAX_QUALIFIED_NAME_BYTES {
      if (utf8Scalar(source, start + index) != names[offset + index]) {
        return false;
      }

      index += 1;
    }

    return true;
  }

  // Accept a bare local name or strip exactly the current module's prefix.
  // A name from a different module must never bind by its final component.
  private long localStart(
    borrow utf8 source,
    borrow mut words moduleRange,
    borrow byteview strings,
    long start,
    long length,
    long end
  ) {
    if (start < 0) {
      return -1;
    }

    if (length < 1) {
      return -1;
    }

    if (MAX_FUNCTION_NAME_BYTES < length) {
      return -1;
    }

    if (end - start < length) {
      return -1;
    }

    long offset = 0;
    long local = start;
    while (offset < length) limit MAX_FUNCTION_NAME_BYTES {
      long value = strings[start + offset];
      if (value < 1) {
        return -1;
      }

      if (127 < value) {
        return -1;
      }

      if (value == PUNCTUATION_COLON) {
        if (offset == 0) {
          return -1;
        }

        if (length < offset + 3) {
          return -1;
        }

        if (strings[start + offset + 1] != PUNCTUATION_COLON) {
          return -1;
        }

        if (
          matches(source, moduleRange[0], moduleRange[1], strings, start, offset) == false
        ) {
          return -1;
        }

        local = start + offset + 2;
        offset += 1;
      }

      offset += 1;
    }

    return local;
  }

  private boolean indexSubjects(
    borrow utf8 source,
    borrow mut words moduleRange,
    long count,
    borrow mut words effects,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words ids,
    borrow mut words localStarts,
    borrow mut words localLengths
  ) {
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      long id = ids[row];
      if (id < 0) {
        return false;
      }

      if (stringCount - 1 < id) {
        return false;
      }

      long effect = effects[row];
      if (effect != 0) {
        if (reversibleMethod(effect) == false) {
          if (effect != MEMBER_ENTRY) {
            return false;
          }
        }
      }

      long start = localStart(
        source,
        moduleRange,
        strings,
        starts[id],
        lengths[id],
        stringBytes
      );
      if (start < 0) {
        return false;
      }

      set(localStarts, row, start);
      set(localLengths, row, starts[id] + lengths[id] - start);
      row += 1;
    }

    return true;
  }

  private long subject(
    borrow utf8 source,
    long start,
    long length,
    long count,
    borrow byteview strings,
    borrow mut words localStarts,
    borrow mut words localLengths
  ) {
    long selected = -1;
    long row = 0;
    while (row < count) limit MAX_CALLABLES {
      if (
        matches(source, start, length, strings, localStarts[row], localLengths[row])
      ) {
        if (-1 < selected) {
          return -1;
        }

        selected = row;
      }

      row += 1;
    }

    return selected;
  }

  private long appendName(
    borrow utf8 source,
    long start,
    long length,
    long row,
    long cursor,
    borrow mut words staged,
    borrow mut bytes names
  ) {
    if (length < 1) {
      return -1;
    }

    if (MAX_QUALIFIED_NAME_BYTES < length) {
      return -1;
    }

    long earlier = 0;
    while (earlier < row) limit MAX_SOURCE_PROOFS {
      if (
        matches(
          source,
          start,
          length,
          names,
          staged[earlier],
          staged[SOURCE_PROOF_LENGTH_ROW + earlier]
        )
      ) {
        return -1;
      }

      earlier += 1;
    }

    long index = 0;
    while (index < length) limit MAX_QUALIFIED_NAME_BYTES {
      long value = utf8Scalar(source, start + index);
      if (127 < value) {
        return -1;
      }

      setByte(names, cursor + index, value);
      index += 1;
    }

    set(staged, row, cursor);
    set(staged, SOURCE_PROOF_LENGTH_ROW + row, length);
    return cursor + length;
  }

  // The front has checked the delimiters in "theorem name proves rule(...)".
  // Evaluate a step expression only within its argument window. Keep the
  // full declaration range separately so projection can erase modifiers too.
  private boolean bindClaim(
    borrow utf8 source,
    borrow mut words steps,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    SourceMemberFront front,
    long row,
    long target,
    long effect,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words staged
  ) {
    long name = front.nameToken;
    long rule = sourceTokenCode(source, starts, lengths, name + 2);
    long code = PROOF_GENERATED_INVERSE;
    long argument = -1;
    if (rule == TOKEN_INVERSE) {
      if (reversibleMethod(effect) == false) {
        return false;
      }
    } else {
      if (rule != TOKEN_STEPS) {
        return false;
      }

      code = PROOF_STATIC_STEP_BOUND;
      ExpressionValue bound = evaluateScalarExpressionWithProducts(
        source,
        starts,
        lengths,
        /* firstDeclaration= */ 0,
        /* memberStart= */ 0,
        name + 6,
        front.nextToken - 2,
        constantNames,
        constants,
        steps
      );
      if (bound.valid == false) {
        return false;
      }

      if (bound.signed == false) {
        return false;
      }

      if (bound.value < 1) {
        return false;
      }

      argument = bound.value;
    }

    long last = front.nextToken - 1;
    long size = starts[last] + lengths[last] - starts[first];
    set(staged, SOURCE_PROOF_ROWS + row, starts[first]);
    set(staged, SOURCE_PROOF_ROWS + SOURCE_PROOF_ORIGIN_LENGTH_ROW + row, size);
    set(staged, SOURCE_PROOF_RULE_ROW + row, code);
    set(staged, SOURCE_PROOF_SUBJECT_ROW + row, target);
    set(staged, SOURCE_PROOF_ARGUMENT_ROW + row, argument);
    return true;
  }

  // A workflow numbers function claims first. The circuit pass binds
  // adjoints and equivalence after all circuit IDs are known.
  private boolean circuitMember(
    SourceMemberFront front,
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths
  ) {
    if (front.kind == TOKEN_THEOREM) {
      long rule = sourceTokenCode(source, starts, lengths, front.nameToken + 2);
      if (rule == TOKEN_ADJOINT) {
        return true;
      }

      return rule == TOKEN_EQUIVALENT;
    }

    return circuitMethod(front.effects);
  }

  private SourceClassicalProofPlan bindMembers(
    borrow utf8 source,
    long count,
    long cursor,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long callableCount,
    borrow mut words effects,
    borrow byteview strings,
    borrow mut words localStarts,
    borrow mut words localLengths,
    borrow mut words declared,
    borrow mut words steps,
    borrow byteview constantNames,
    borrow mut words constants,
    borrow mut words staged,
    borrow mut bytes names
  ) {
    boolean workflow = 0 < classDomain(sourceTokenCode(source, starts, lengths, 0));
    long matched = 0;
    long row = 0;
    long used = 0;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        if (cursor + 1 != count) {
          return rejected();
        }

        if (matched != callableCount) {
          return rejected();
        }

        return new SourceClassicalProofPlan(row, used, true);
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (front.valid == false) {
        return rejected();
      }

      if (workflow) {
        if (circuitMember(front, source, starts, lengths)) {
          cursor = front.nextToken;
          continue;
        }
      }

      long name = front.nameToken;
      if (front.kind == TOKEN_THEOREM) {
        if (row == MAX_SOURCE_PROOFS) {
          return rejected();
        }

        long target = subject(
          source,
          starts[name + 4],
          lengths[name + 4],
          callableCount,
          strings,
          localStarts,
          localLengths
        );
        if (target < 0) {
          return rejected();
        }

        // Subject indexing has finished with the module range. Count
        // expression steps there so the body pass sees every token intact.
        if (
          bindClaim(
            source,
            steps,
            starts,
            lengths,
            cursor,
            front,
            row,
            target,
            effects[target],
            constantNames,
            constants,
            staged
          ) == false
        ) {
          return rejected();
        }

        used = appendName(source, starts[name], lengths[name], row, used, staged, names);
        if (used < 0) {
          return rejected();
        }

        row += 1;
      }

      // Claims may precede their subjects. Every selected name still has
      // to match one declaration with the recorded effect before publication.
      if (front.kind == 0) {
        long selected = subject(
          source,
          starts[name],
          lengths[name],
          callableCount,
          strings,
          localStarts,
          localLengths
        );
        if (-1 < selected) {
          if (declared[selected] != 0) {
            return rejected();
          }

          if (front.effects != effects[selected]) {
            return rejected();
          }

          set(declared, selected, 1);
          matched += 1;
        }
      }

      cursor = front.nextToken;
    }

    return rejected();
  }

  private void publish(
    SourceClassicalProofPlan plan,
    borrow mut words staged,
    borrow byteview names,
    borrow mut words rows,
    borrow mut words origins,
    borrow mut bytes output
  ) {
    long column = 0;
    while (column < SOURCE_PROOF_COLUMNS + SOURCE_PROOF_ORIGIN_COLUMNS) limit 7 {
      long row = 0;
      while (row < plan.proofCount) limit MAX_SOURCE_PROOFS {
        long cell = column * MAX_SOURCE_PROOFS + row;
        if (column < SOURCE_PROOF_COLUMNS) {
          set(rows, cell, staged[cell]);
        } else {
          set(origins, cell - SOURCE_PROOF_ROWS, staged[cell]);
        }

        row += 1;
      }

      column += 1;
    }

    long copied = 0;
    while (copied < plan.nameBytes) limit SOURCE_PROOF_NAMES {
      setByte(output, copied, names[copied]);
      copied += 1;
    }
  }

  /// Binds claims in declaration order against the selected callable names.
  /// Names must be unique. Multiple claims may refer to the same subject.
  public SourceClassicalProofPlan materializeSourceClassicalProofs(
    borrow utf8 source,
    long callableCount,
    borrow mut words callableEffects,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow byteview constantNames,
    borrow mut words constantRows,
    borrow mut bytes proofNames,
    borrow mut words proofRows,
    borrow mut words proofOrigins
  ) {
    region scratch = new region(/* bytes= */ SCRATCH_BYTES, /* allocations= */ 9);
    words kinds = allocate(scratch, MAX_COMPILER_TOKENS);
    words starts = allocate(scratch, MAX_COMPILER_TOKENS);
    words lengths = allocate(scratch, MAX_COMPILER_TOKENS);
    long count = scanSemanticTokens(source, kinds, starts, lengths);
    SourceClassicalProofPlan result = bindScannedClassicalProofs(
      scratch,
      source,
      count,
      kinds,
      starts,
      lengths,
      callableCount,
      callableEffects,
      strings,
      stringBytes,
      stringCount,
      stringStarts,
      stringLengths,
      functionNameIds,
      constantNames,
      constantRows,
      proofNames,
      proofRows,
      proofOrigins
    );

    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(scratch);
    return result;
  }

  /// Bind claims from a complete semantic scan. Keep the token columns
  /// intact for the caller that indexes the original bodies next.
  /// Effects: borrow six buffers from the caller's region until publication.
  public SourceClassicalProofPlan bindScannedClassicalProofs(
    borrow mut region scratch,
    borrow utf8 source,
    long count,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long callableCount,
    borrow mut words callableEffects,
    borrow byteview strings,
    long stringBytes,
    long stringCount,
    borrow mut words stringStarts,
    borrow mut words stringLengths,
    borrow mut words functionNameIds,
    borrow byteview constantNames,
    borrow mut words constantRows,
    borrow mut bytes proofNames,
    borrow mut words proofRows,
    borrow mut words proofOrigins
  ) {
    assert(count < MAX_COMPILER_TOKENS + 1);
    assert(-1 < callableCount);
    assert(callableCount < MAX_CALLABLES + 1);
    assert(bufferLength(callableEffects) == MAX_CALLABLES);
    assert(-1 < stringBytes);
    assert(stringBytes < bufferLength(strings) + 1);
    assert(-1 < stringCount);
    assert(stringCount < MAX_STRINGS + 1);
    assert(bufferLength(stringStarts) == MAX_STRINGS);
    assert(bufferLength(stringLengths) == MAX_STRINGS);
    assert(bufferLength(functionNameIds) == MAX_CALLABLES);
    assert(bufferLength(proofNames) == SOURCE_PROOF_NAMES);
    assert(bufferLength(proofRows) == SOURCE_PROOF_ROWS);
    assert(bufferLength(proofOrigins) == SOURCE_PROOF_ORIGIN_ROWS);

    words moduleRange = allocate(scratch, 2);
    words staged = allocate(scratch, STAGED_ROWS);
    words declared = allocate(scratch, MAX_CALLABLES);
    words localStarts = allocate(scratch, MAX_CALLABLES);
    words localLengths = allocate(scratch, MAX_CALLABLES);
    bytes names = allocateBytes(scratch, SOURCE_PROOF_NAMES);

    long first = firstMember(source, kinds, starts, lengths, moduleRange, count);
    SourceClassicalProofPlan result = rejected();
    if (-1 < first) {
      if (
        indexSubjects(
          source,
          moduleRange,
          callableCount,
          callableEffects,
          strings,
          stringBytes,
          stringCount,
          stringStarts,
          stringLengths,
          functionNameIds,
          localStarts,
          localLengths
        )
      ) {
        result = bindMembers(
          source,
          count,
          first,
          kinds,
          starts,
          lengths,
          callableCount,
          callableEffects,
          strings,
          localStarts,
          localLengths,
          declared,
          moduleRange,
          constantNames,
          constantRows,
          staged,
          names
        );
      }
    }

    if (result.valid) {
      publish(result, staged, names, proofRows, proofOrigins, proofNames);
    }

    drop(names);
    drop(localLengths);
    drop(localStarts);
    drop(declared);
    drop(staged);
    drop(moduleRange);
    return result;
  }

  private boolean byteBoundary(borrow byteview source, long offset, long length) {
    if (offset == length) {
      return true;
    }

    long value = source[offset];
    if (value < 128) {
      return true;
    }

    return 191 < value;
  }

  /// Erases only complete claim ranges. Preserve every byte coordinate and
  /// line ending so the body pass can still use the original source spans.
  public boolean projectSourceClaimOrigins(
    long sourceLength,
    long proofCount,
    borrow mut words origins,
    borrow mut bytes source
  ) {
    if (sourceLength < 0) {
      return false;
    }

    if (MAX_SOURCE_BYTES < sourceLength) {
      return false;
    }

    if (proofCount < 0) {
      return false;
    }

    if (MAX_SOURCE_PROOFS < proofCount) {
      return false;
    }

    if (bufferLength(origins) != SOURCE_PROOF_ORIGIN_ROWS) {
      return false;
    }

    if (bufferLength(source) != MAX_SOURCE_BYTES) {
      return false;
    }

    long previousEnd = 0;
    long proof = 0;
    while (proof < proofCount) limit MAX_SOURCE_PROOFS {
      long start = origins[proof];
      long length = origins[SOURCE_PROOF_ORIGIN_LENGTH_ROW + proof];
      if (start < previousEnd) {
        return false;
      }

      if (length < 1) {
        return false;
      }

      if (sourceLength - start < length) {
        return false;
      }

      long end = start + length;
      if (byteBoundary(source, start, sourceLength) == false) {
        return false;
      }

      if (byteBoundary(source, end, sourceLength) == false) {
        return false;
      }

      previousEnd = end;
      proof += 1;
    }

    proof = 0;
    while (proof < proofCount) limit MAX_SOURCE_PROOFS {
      long cursor = origins[proof];
      long last = cursor + origins[SOURCE_PROOF_ORIGIN_LENGTH_ROW + proof];
      while (cursor < last) limit MAX_SOURCE_BYTES {
        long value = source[cursor];
        if (value != 10) {
          if (value != 13) {
            setByte(source, cursor, 32);
          }
        }

        cursor += 1;
      }

      proof += 1;
    }

    return true;
  }
}
