//! Locates class members without scanning method bodies for declaration words.

module wheeler.compiler.source_member_fronts;

import wheeler.compiler.closure.source_aggregate_syntax;
import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.keyword_tokens;
import wheeler.compiler.source_front_windows;
import wheeler.compiler.source_member_modifiers;
import wheeler.compiler.source_member_names;
import wheeler.compiler.source_nominal_fronts;
import wheeler.compiler.source_parameter_modes;
import wheeler.compiler.source_scalar_member_fronts;
import wheeler.compiler.source_scalars;
import wheeler.compiler.source_type_syntax;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceMemberFronts {
  /// Zero kind denotes a callable. Other members carry their declaration word.
  public record SourceMemberFront(
    long kind,
    long nameToken,
    long parameterClose,
    long bodyOpen,
    long nextToken,
    long effects,
    boolean valid
  ) {}

  private SourceMemberFront invalidMemberFront() {
    return new SourceMemberFront(-1, 0, 0, 0, 0, 0, false);
  }

  /// These members introduce named descriptors even when no function uses them.
  public boolean sourceNominalMember(long kind) {
    if (kind == TOKEN_RECORD) {
      return true;
    }

    if (kind == TOKEN_VARIANT) {
      return true;
    }

    return kind == TOKEN_ENUM;
  }

  private boolean uniqueParameterName(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long open,
    long name
  ) {
    long cursor = open + 1;
    while (cursor < name) limit MAX_COMPILER_TOKENS {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COMMA)) {
        if (sameTokenText(source, starts, lengths, cursor - 1, name)) {
          return false;
        }
      }

      cursor += 1;
    }

    return true;
  }

  private long checkedParameterCount(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long open,
    long close,
    long effects
  ) {
    long cursor = open + 1;
    long parameters = 0;
    long firstMode = 0;
    long firstType = 0;
    while (cursor < close) limit MAX_COMPILER_TOKENS {
      long mode = sourceParameterMode(source, starts, lengths, cursor, close);
      if (mode < 0) {
        return -1;
      }

      SourceTypeFront type = sourceTypeFront(
        source,
        kinds,
        starts,
        lengths,
        close,
        cursor + mode,
        false
      );
      if (type.valid == false) {
        return -1;
      }

      long name = type.nextToken;
      if (close - 1 < name) {
        return -1;
      }

      if (sourceValueNameValid(source, kinds, starts, lengths, name) == false) {
        return -1;
      }

      if (sourceParameterModeValid(type.baseType, type.compound, mode) == false) {
        return -1;
      }

      if (uniqueParameterName(source, kinds, starts, lengths, open, name) == false) {
        return -1;
      }

      if (effects == MEMBER_TEST) {
        if (mode != 0) {
          return -1;
        }

        if (type.compound) {
          return -1;
        }

        if (type.baseType == TYPE_SIGNED) {} else {
          if (type.baseType != TYPE_BOOLEAN) {
            return -1;
          }
        }
      }

      if (effects == MEMBER_ENTRY) {
        if (type.compound) {
          return -1;
        }

        if (parameters == 0) {
          boolean input = mode == 1;
          if (type.baseType == TYPE_UTF8) {} else {
            if (type.baseType != TYPE_BYTE_VIEW) {
              input = false;
            }
          }

          boolean output = mode == 2;
          if (type.baseType != TYPE_BYTES) {
            output = false;
          }

          if (input == false) {
            if (output == false) {
              return -1;
            }
          }
        } else {
          if (parameters != 1) {
            return -1;
          }

          if (firstMode != 1) {
            return -1;
          }

          if (firstType == TYPE_UTF8) {} else {
            if (firstType != TYPE_BYTE_VIEW) {
              return -1;
            }
          }

          if (mode != 2) {
            return -1;
          }

          if (type.baseType != TYPE_BYTES) {
            return -1;
          }
        }
      }

      if (parameters == 0) {
        firstMode = mode;
        firstType = type.baseType;
      }

      parameters += 1;
      cursor = name + 1;
      if (cursor < close) {
        if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COMMA) == false) {
          return -1;
        }

        cursor += 1;
        if (cursor == close) {
          return -1;
        }
      }
    }

    return parameters;
  }

  private long testBodyOpen(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long start
  ) {
    long cursor = start;
    long previous = 0;
    while (cursor < count) limit 4 {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_OPEN_BRACE)) {
        return cursor;
      }

      long code = sourceTokenCode(source, starts, lengths, cursor);
      long section = 0;
      if (code == TOKEN_CASES) {
        section = 1;
      }

      if (code == TOKEN_TAGS) {
        section = 2;
      }

      if (code == TOKEN_LIMITS) {
        section = 3;
      }

      if (section < previous + 1) {
        return -1;
      }

      if (count < cursor + 2) {
        return -1;
      }

      if (
        punctuationAt(source, kinds, starts, cursor + 1, PUNCTUATION_OPEN_PAREN) == false
      ) {
        return -1;
      }

      long close = closingToken(
        source,
        kinds,
        starts,
        cursor + 1,
        count,
        PUNCTUATION_OPEN_PAREN,
        PUNCTUATION_CLOSE_PAREN
      );
      if (close < 0) {
        return -1;
      }

      cursor = close + 1;
      previous = section;
    }

    return -1;
  }

  // Parameter syntax is complete here. Check the relationships between
  // the effect, arity and result without allocating a second front.
  private boolean signatureValid(
    long effects,
    long name,
    long parameters,
    SourceTypeFront result
  ) {
    if (parameters < 0) {
      return false;
    }

    boolean plainVoid = result.baseType == 0;
    if (result.compound) {
      plainVoid = false;
    }

    if (effects == MEMBER_ENTRY) {
      if (name != TOKEN_MAIN) {
        return false;
      }

      return plainVoid;
    }

    if (effects == MEMBER_TEST) {
      return plainVoid;
    }

    boolean unparameterized = effects / MEMBER_COHERENT % 2 == 1;
    if (effects == MEMBER_UNITARY) {
      unparameterized = true;
    }

    if (effects == MEMBER_DYNAMIC) {
      unparameterized = true;
    }

    if (unparameterized) {
      if (parameters != 0) {
        return false;
      }

      return plainVoid;
    }

    if (effects / MEMBER_REV % 2 == 1) {
      if (plainVoid) {
        return parameters == 0;
      }

      if (result.compound) {
        return false;
      }

      if (result.baseType != TYPE_SIGNED) {
        return result.baseType == TYPE_BOOLEAN;
      }
    }

    return true;
  }

  private long parameterClose(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long effects,
    SourceTypeFront result
  ) {
    long name = result.nextToken;
    if (count < name + 3) {
      return -1;
    }

    if (sourceValueNameValid(source, kinds, starts, lengths, name) == false) {
      return -1;
    }

    long code = sourceTokenCode(source, starts, lengths, name);
    if (code == TOKEN_SLICE) {
      return -1;
    }

    long open = name + 1;
    if (punctuationAt(source, kinds, starts, open, PUNCTUATION_OPEN_PAREN) == false) {
      return -1;
    }

    long close = closingToken(
      source,
      kinds,
      starts,
      open,
      count,
      PUNCTUATION_OPEN_PAREN,
      PUNCTUATION_CLOSE_PAREN
    );
    if (close < 0) {
      return -1;
    }

    long parameters = checkedParameterCount(
      source,
      kinds,
      starts,
      lengths,
      open,
      close,
      effects
    );
    if (signatureValid(effects, code, parameters, result) == false) {
      return -1;
    }

    return close;
  }

  private SourceMemberFront callableFront(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long start
  ) {
    MemberModifiers modifiers = sourceCallableModifiers(source, starts, lengths, start, count);
    if (modifiers.valid == false) {
      return invalidMemberFront();
    }

    SourceTypeFront result = sourceTypeFront(
      source,
      kinds,
      starts,
      lengths,
      count,
      modifiers.nextToken,
      true
    );
    if (result.valid == false) {
      return invalidMemberFront();
    }

    long effects = modifiers.effects;
    long close = parameterClose(source, kinds, starts, lengths, count, effects, result);
    if (close < 0) {
      return invalidMemberFront();
    }

    // Skip test metadata as one envelope. The runner checks its values.
    long body = close + 1;
    if (effects == MEMBER_TEST) {
      body = testBodyOpen(source, kinds, starts, lengths, count, body);
    }

    if (body < 0) {
      return invalidMemberFront();
    }

    if (count < body + 1) {
      return invalidMemberFront();
    }

    if (punctuationAt(source, kinds, starts, body, PUNCTUATION_OPEN_BRACE) == false) {
      return invalidMemberFront();
    }

    long bodyClose = closingToken(
      source,
      kinds,
      starts,
      body,
      count,
      PUNCTUATION_OPEN_BRACE,
      PUNCTUATION_CLOSE_BRACE
    );
    if (bodyClose < 0) {
      return invalidMemberFront();
    }

    return new SourceMemberFront(
      0,
      result.nextToken,
      close,
      body,
      bodyClose + 1,
      effects,
      true
    );
  }

  /// Locates a complete member front without resolving names, initializers, or method bodies.
  public SourceMemberFront sourceMemberFront(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    borrow mut words lengths,
    long count,
    long start
  ) {
    if (sourceFrontWindowValid(kinds, starts, lengths, count, start) == false) {
      return invalidMemberFront();
    }

    MemberModifiers visibility = sourceVisibilityModifiers(
      source,
      starts,
      lengths,
      start,
      count
    );
    if (visibility.valid == false) {
      return invalidMemberFront();
    }

    long keyword = visibility.nextToken;
    if (keyword == count) {
      return invalidMemberFront();
    }

    long code = sourceTokenCode(source, starts, lengths, keyword);
    boolean scalar = code == TOKEN_STATE;
    if (code == TOKEN_CONST) {
      scalar = true;
    }

    if (code == TOKEN_QREG) {
      scalar = true;
    }

    if (code == TOKEN_THEOREM) {
      scalar = true;
    }

    if (scalar) {
      long scalarEnd = sourceScalarMemberEnd(source, kinds, starts, lengths, count, keyword);
      if (scalarEnd < 0) {
        return invalidMemberFront();
      }

      long scalarName = keyword + 1;
      if (code == TOKEN_STATE) {
        scalarName += 1;
      }

      if (code == TOKEN_CONST) {
        scalarName += 1;
      }

      return new SourceMemberFront(code, scalarName, 0, 0, scalarEnd, 0, true);
    }

    if (sourceNominalMember(code)) {
      long nominalEnd = sourceNominalMemberEnd(source, kinds, starts, lengths, count, keyword);
      if (nominalEnd < 0) {
        return invalidMemberFront();
      }

      return new SourceMemberFront(code, keyword + 1, 0, 0, nominalEnd, 0, true);
    }

    return callableFront(source, kinds, starts, lengths, count, start);
  }
}
