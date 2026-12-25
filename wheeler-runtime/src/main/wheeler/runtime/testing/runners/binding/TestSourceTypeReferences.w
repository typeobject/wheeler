//! Collects the type names a class uses in its fields and method signatures.

module wheeler.runtime.testing.runners.test_source_type_references;

import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_front_windows;
import wheeler.compiler.source_member_fronts;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_parameter_modes;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.tokens;

classical class TestSourceTypeReferences {
  /// Every type reference consumes at least one token.
  public const long MAX_MEMBER_TYPE_REFERENCES = MAX_COMPILER_TOKENS;
  /// Sizes the two name-token columns and declaring-member visibility column.
  public const long MEMBER_TYPE_REFERENCE_ROWS = MAX_MEMBER_TYPE_REFERENCES * 3;

  /// Counts nominal references and declarations after the complete class-member walk.
  public record MemberTypeReferences(long count, long declarations, boolean valid) {}

  private long appendReference(SourceTypeFront type, borrow mut words rows, long count) {
    if (type.valid == false) {
      return -1;
    }

    if (-1 < type.baseType) {
      return count;
    }

    if (MAX_MEMBER_TYPE_REFERENCES < count + 1) {
      return -1;
    }

    set(rows, count, type.nameStartToken);
    set(rows, MAX_MEMBER_TYPE_REFERENCES + count, type.nameEndToken);
    return count + 1;
  }

  // Fields and parameters both come in lists of type/name pairs. Only a
  // parameter can start with a loan mode. The member parser already checked
  // the names and commas, so we can step over them after reading each type.
  private long listReferences(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long open,
    long close,
    boolean parameters,
    borrow mut words rows,
    long first
  ) {
    long cursor = open + 1;
    long used = first;
    while (cursor < close) limit MAX_COMPILER_TOKENS {
      if (parameters) {
        ParameterPrefix prefix = sourceParameterPrefix(source, starts, lengths, cursor, close);
        if (prefix.valid == false) {
          return -1;
        }

        cursor = prefix.typeToken;
      }

      SourceTypeFront type = sourceTypeFront(
        source,
        kinds,
        starts,
        lengths,
        close,
        cursor,
        false
      );
      used = appendReference(type, rows, used);
      if (used < 0) {
        return -1;
      }

      cursor = type.nextToken + 1;
      if (cursor < close) {
        cursor += 1;
      }
    }

    return used;
  }

  private long callableReferences(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long cursor,
    SourceMemberFront member,
    borrow mut words rows,
    long first
  ) {
    MemberModifiers modifiers = sourceCallableModifiers(
      source,
      starts,
      lengths,
      cursor,
      member.nameToken
    );
    SourceTypeFront result = sourceTypeFront(
      source,
      kinds,
      starts,
      lengths,
      member.nameToken,
      modifiers.nextToken,
      /* allowVoid= */ true
    );
    long used = appendReference(result, rows, first);
    if (used < 0) {
      return -1;
    }

    return listReferences(
      source,
      kinds,
      starts,
      lengths,
      member.nameToken + 1,
      member.parameterClose,
      /* parameters= */ true,
      rows,
      used
    );
  }

  private long variantReferences(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long firstCase,
    long end,
    borrow mut words rows,
    long first
  ) {
    long cursor = firstCase;
    long used = first;
    while (cursor < end) limit MAX_COMPILER_TOKENS {
      long open = cursor + 2;
      long close = closingToken(
        source,
        kinds,
        starts,
        open,
        end,
        PUNCTUATION_OPEN_PAREN,
        PUNCTUATION_CLOSE_PAREN
      );
      if (close < 0) {
        return -1;
      }

      used = listReferences(
        source,
        kinds,
        starts,
        lengths,
        open,
        close,
        /* parameters= */ false,
        rows,
        used
      );
      if (used < 0) {
        return -1;
      }

      cursor = close + 2;
    }

    return used;
  }

  /// A type can refer to a later declaration or even to itself. Save its
  /// token range and visibility here so lookup can see the whole class.
  public MemberTypeReferences materializeMemberTypeReferences(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long firstMember,
    borrow mut words rows
  ) {
    if (bufferLength(rows) != MEMBER_TYPE_REFERENCE_ROWS) {
      return new MemberTypeReferences(0, 0, false);
    }

    if (sourceFrontWindowValid(kinds, starts, lengths, count, firstMember) == false) {
      return new MemberTypeReferences(0, 0, false);
    }

    long cursor = firstMember;
    long used = 0;
    long declarations = 0;
    boolean complete = false;
    boolean valid = true;
    while (cursor < count) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_CLOSE_BRACE)) {
        complete = cursor + 1 == count;
        break;
      }

      SourceMemberFront member = sourceMemberFront(
        source,
        kinds,
        starts,
        lengths,
        count,
        cursor
      );
      if (member.valid == false) {
        valid = false;
        break;
      }

      long firstReference = used;
      if (member.kind == 0) {
        used = callableReferences(
          source,
          kinds,
          starts,
          lengths,
          cursor,
          member,
          rows,
          used
        );
      }

      if (member.kind == TOKEN_RECORD) {
        declarations += 1;
        used = listReferences(
          source,
          kinds,
          starts,
          lengths,
          member.nameToken + 1,
          member.nextToken - 3,
          /* parameters= */ false,
          rows,
          used
        );
      }

      if (member.kind == TOKEN_VARIANT) {
        declarations += 1;
        used = variantReferences(
          source,
          kinds,
          starts,
          lengths,
          member.nameToken + 2,
          member.nextToken - 1,
          rows,
          used
        );
      }

      if (member.kind == TOKEN_ENUM) {
        declarations += 1;
      }

      if (used < 0) {
        valid = false;
        break;
      }

      if (used == firstReference) {
        cursor = member.nextToken;
        continue;
      }

      MemberModifiers visibility = sourceVisibilityModifiers(
        source,
        starts,
        lengths,
        cursor,
        count
      );
      long exported = 0;
      if (visibility.exported) {
        exported = 1;
      }

      long reference = firstReference;
      while (reference < used) limit MAX_MEMBER_TYPE_REFERENCES {
        set(rows, 2 * MAX_MEMBER_TYPE_REFERENCES + reference, exported);
        reference += 1;
      }

      cursor = member.nextToken;
    }

    if (complete == false) {
      valid = false;
    }

    return new MemberTypeReferences(used, declarations, valid);
  }
}
