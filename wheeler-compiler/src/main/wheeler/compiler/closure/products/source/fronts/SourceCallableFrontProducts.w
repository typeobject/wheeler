//! Stages callable coordinates through the shared class-member and signature fronts.

module wheeler.compiler.closure.source_callable_front_products;

import wheeler.compiler.closure.callable_signature_products;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.module_headers;
import wheeler.compiler.module_linker;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class SourceCallableFrontProducts {
  private const long MAX_CALLABLES = 4096;
  private const long MAX_SOURCE_CALLABLES = 64;
  private const long MAX_MODULES = 512;
  private const long MAX_SOURCE_BYTES = 32768;
  private const long MAX_SOURCE_COORDINATE = 9223372036854775807;
  private const long CLASS_PREFIX_TOKENS = 4;

  /// Count type declarations independently of callables. A dependency can
  /// contribute descriptors even when it has no function window.
  public record SourceCallableStage(
    long count,
    long nominals,
    boolean executable,
    boolean rootOnly
  ) {}

  private SourceCallableStage invalidStage() {
    return new SourceCallableStage(-1, 0, false, false);
  }

  private record Members(long nominals, boolean claims, boolean executable, boolean rootOnly) {}

  // The symbol pass binds constants from every member position. Only
  // mutable state needs an entry module to own the global declarations.
  private Members classify(Members before, long kind) {
    if (kind == TOKEN_CONST) {
      return before;
    }

    long nominals = before.nominals;
    boolean executable = before.executable;
    if (kind == TOKEN_STATE) {
      return new Members(nominals, before.claims, executable, true);
    }

    boolean claims = before.claims;
    if (sourceNominalMember(kind)) {
      nominals += 1;
    } else {
      if (kind == TOKEN_THEOREM) {
        claims = true;
      } else {
        if (kind != 0) {
          executable = false;
        }
      }
    }

    return new Members(nominals, claims, executable, before.rootOnly);
  }

  private SourceCallableStage finish(long count, Members members) {
    // A module without bodies has no local subject for a claim.
    boolean executable = members.executable;
    if (count == 0) {
      if (members.claims) {
        executable = false;
      }
    }

    return new SourceCallableStage(count, members.nominals, executable, members.rootOnly);
  }

  private record ClassWindow(long count, long first, boolean workflow) {}

  // A wrong initial window must leave even the scanner columns untouched.
  private ClassWindow scanClass(
    borrow utf8 source,
    long start,
    long owner,
    long firstCallable,
    borrow mut words moduleRange,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words names,
    borrow mut words nameLengths,
    borrow mut words signatures,
    borrow mut words signatureLengths,
    borrow mut words bodies,
    borrow mut words bodyLengths,
    borrow mut words counts,
    borrow mut words first,
    borrow mut words results,
    borrow mut words resultLengths,
    borrow mut words effects,
    borrow mut words slots,
    borrow mut words parameterTypes,
    borrow mut words parameterLengths,
    borrow mut words modes,
    borrow mut words total
  ) {
    long size = bufferLength(source);
    assert(0 < size);
    assert(size < MAX_SOURCE_BYTES + 1);
    assert(-1 < start);
    assert(start < MAX_SOURCE_COORDINATE - size + 1);
    assert(-1 < owner);
    assert(owner < MAX_MODULES);
    assert(-1 < firstCallable);
    assert(firstCallable < MAX_CALLABLES + 1);

    assert(bufferLength(moduleRange) == 2);
    assert(bufferLength(kinds) == MAX_COMPILER_TOKENS);
    assert(bufferLength(starts) == MAX_COMPILER_TOKENS);
    assert(bufferLength(lengths) == MAX_COMPILER_TOKENS);

    assert(bufferLength(owners) == MAX_CALLABLES);
    assert(bufferLength(visibility) == MAX_CALLABLES);
    assert(bufferLength(names) == MAX_CALLABLES);
    assert(bufferLength(nameLengths) == MAX_CALLABLES);
    assert(bufferLength(signatures) == MAX_CALLABLES);
    assert(bufferLength(signatureLengths) == MAX_CALLABLES);
    assert(bufferLength(bodies) == MAX_CALLABLES);
    assert(bufferLength(bodyLengths) == MAX_CALLABLES);
    assert(bufferLength(counts) == MAX_CALLABLES);
    assert(bufferLength(first) == MAX_CALLABLES);
    assert(bufferLength(results) == MAX_CALLABLES);
    assert(bufferLength(resultLengths) == MAX_CALLABLES);
    assert(bufferLength(effects) == MAX_CALLABLES);
    assert(bufferLength(slots) == MAX_CALLABLES);

    assert(bufferLength(parameterTypes) == MAX_CLOSURE_PARAMETERS);
    assert(bufferLength(parameterLengths) == MAX_CLOSURE_PARAMETERS);
    assert(bufferLength(modes) == MAX_CLOSURE_PARAMETERS);
    assert(bufferLength(total) == 1);
    assert(-1 < total[0]);
    assert(total[0] < MAX_CLOSURE_PARAMETERS + 1);

    long count = scanSemanticTokens(source, kinds, starts, lengths);
    long cursor = firstMember(source, kinds, starts, lengths, moduleRange, count);
    if (cursor < 0) {
      return new ClassWindow(0, -1, false);
    }

    boolean workflow = 0 < classDomain(sourceTokenCode(source, starts, lengths, 0));
    return new ClassWindow(count, cursor, workflow);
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

    return body + CLASS_PREFIX_TOKENS;
  }

  private boolean stageCallable(
    borrow utf8 source,
    long base,
    long owner,
    long row,
    long declaration,
    SourceMemberFront front,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words owners,
    borrow mut words visibility,
    borrow mut words names,
    borrow mut words nameLengths,
    borrow mut words signatures,
    borrow mut words signatureLengths,
    borrow mut words bodies,
    borrow mut words bodyLengths,
    borrow mut words counts,
    borrow mut words first,
    borrow mut words results,
    borrow mut words resultLengths,
    borrow mut words effects,
    borrow mut words slots,
    borrow mut words parameterTypes,
    borrow mut words parameterLengths,
    borrow mut words modes,
    borrow mut words total
  ) {
    if (MAX_CALLABLES < row + 1) {
      return false;
    }

    long name = front.nameToken;
    CallableHeader header = callableHeader(source, starts, lengths, declaration, name);
    if (header.valid == false) {
      return false;
    }

    long count = parameterCount(source, kinds, starts, name + 1, front.parameterClose);
    if (count < 0) {
      return false;
    }

    long next = writeParameterProducts(
      source,
      base,
      kinds,
      starts,
      lengths,
      name + 1,
      front.parameterClose,
      count,
      total[0],
      parameterTypes,
      parameterLengths,
      modes
    );
    if (next < 0) {
      return false;
    }

    long exported = 0;
    if (header.exported) {
      exported = 1;
    }

    long result = header.resultTypeToken;
    long width = 0;
    if (header.effects / MEMBER_REV % 2 == 1) {
      if (sourceTokenCode(source, starts, lengths, result) != TOKEN_VOID) {
        width = 2;
      }
    }

    // The body includes its braces. The signature ends just before the
    // opening brace, so both ranges still address the archive after release.
    long body = starts[front.bodyOpen];
    long last = front.nextToken - 1;
    set(owners, row, owner);
    set(visibility, row, exported);
    set(names, row, base + starts[name]);
    set(nameLengths, row, lengths[name]);
    set(signatures, row, base + starts[declaration]);
    set(signatureLengths, row, body - starts[declaration]);
    set(bodies, row, base + body);
    set(bodyLengths, row, starts[last] + lengths[last] - body);

    set(counts, row, count);
    set(first, row, total[0]);
    set(results, row, base + starts[result]);
    set(resultLengths, row, starts[name - 1] + lengths[name - 1] - starts[result]);
    set(effects, row, header.effects);
    set(slots, row, width);
    set(total, 0, next);
    return true;
  }

  /// Stages one class in private columns. A negative count rejects the
  /// whole class, including earlier rows in the same window.
  public SourceCallableStage stageSourceCallableProducts(
    borrow utf8 source,
    long sourceStart,
    long owner,
    long firstCallable,
    borrow mut words tokenKinds,
    borrow mut words tokenStarts,
    borrow mut words tokenLengths,
    borrow mut words moduleRange,
    borrow mut words callableOwners,
    borrow mut words callableVisibilities,
    borrow mut words callableNameStarts,
    borrow mut words callableNameLengths,
    borrow mut words callableSignatureStarts,
    borrow mut words callableSignatureLengths,
    borrow mut words callableBodyStarts,
    borrow mut words callableBodyLengths,
    borrow mut words callableParameterCounts,
    borrow mut words callableFirstParameters,
    borrow mut words callableResultTypeStarts,
    borrow mut words callableResultTypeLengths,
    borrow mut words callableEffects,
    borrow mut words callableResultSlotWidths,
    borrow mut words parameterTypeStarts,
    borrow mut words parameterTypeLengths,
    borrow mut words parameterModes,
    borrow mut words parameterTotal
  ) {
    ClassWindow window = scanClass(
      source,
      sourceStart,
      owner,
      firstCallable,
      moduleRange,
      tokenKinds,
      tokenStarts,
      tokenLengths,
      callableOwners,
      callableVisibilities,
      callableNameStarts,
      callableNameLengths,
      callableSignatureStarts,
      callableSignatureLengths,
      callableBodyStarts,
      callableBodyLengths,
      callableParameterCounts,
      callableFirstParameters,
      callableResultTypeStarts,
      callableResultTypeLengths,
      callableEffects,
      callableResultSlotWidths,
      parameterTypeStarts,
      parameterTypeLengths,
      parameterModes,
      parameterTotal
    );

    long tokenCount = window.count;
    long cursor = window.first;
    if (cursor < 0) {
      return invalidStage();
    }

    Members members = new Members(0, false, true, window.workflow);
    long count = 0;
    while (cursor < tokenCount) limit MAX_COMPILER_TOKENS {
      if (
        punctuationAt(source, tokenKinds, tokenStarts, cursor, PUNCTUATION_CLOSE_BRACE)
      ) {
        if (cursor + 1 == tokenCount) {
          return finish(count, members);
        }

        return invalidStage();
      }

      SourceMemberFront front = sourceMemberFront(
        source,
        tokenKinds,
        tokenStarts,
        tokenLengths,
        tokenCount,
        cursor
      );
      if (front.valid == false) {
        return invalidStage();
      }

      // Keep circuit and register ordinals independent of the classical
      // signature rows. Both still pass through the same member checks.
      if (window.workflow) {
        if (front.kind == TOKEN_QREG) {
          cursor = front.nextToken;
          continue;
        }

        if (circuitMethod(front.effects)) {
          cursor = front.nextToken;
          continue;
        }
      }

      if (front.kind == 0) {
        if (count == MAX_SOURCE_CALLABLES) {
          return invalidStage();
        }

        boolean valid = stageCallable(
          source,
          sourceStart,
          owner,
          firstCallable + count,
          cursor,
          front,
          tokenKinds,
          tokenStarts,
          tokenLengths,
          callableOwners,
          callableVisibilities,
          callableNameStarts,
          callableNameLengths,
          callableSignatureStarts,
          callableSignatureLengths,
          callableBodyStarts,
          callableBodyLengths,
          callableParameterCounts,
          callableFirstParameters,
          callableResultTypeStarts,
          callableResultTypeLengths,
          callableEffects,
          callableResultSlotWidths,
          parameterTypeStarts,
          parameterTypeLengths,
          parameterModes,
          parameterTotal
        );
        if (valid == false) {
          return invalidStage();
        }

        count += 1;
      }

      members = classify(members, front.kind);
      cursor = front.nextToken;
    }

    return invalidStage();
  }
}
