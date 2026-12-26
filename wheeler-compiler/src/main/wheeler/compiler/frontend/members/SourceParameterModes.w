//! Separates parameter loan prefixes from source type syntax.

module wheeler.compiler.source_parameter_modes;

import wheeler.compiler.keyword_tokens;
import wheeler.compiler.tokens;
import wheeler.compiler.type_codes;

classical class SourceParameterModes {
  /// Returns the loan mode and prefix width in tokens. A value uses zero,
  /// borrow uses one and borrow mut uses two. A missing type returns -1.
  public long sourceParameterMode(
    borrow utf8 source,
    borrow mut words starts,
    borrow mut words lengths,
    long start,
    long end
  ) {
    if (start < 0) {
      return -1;
    }

    if (end < 1) {
      return -1;
    }

    if (end - 1 < start) {
      return -1;
    }

    if (bufferLength(starts) < end) {
      return -1;
    }

    if (bufferLength(lengths) < end) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, start) != TOKEN_BORROW) {
      return 0;
    }

    if (start + 1 == end) {
      return -1;
    }

    if (sourceTokenCode(source, starts, lengths, start + 1) != TOKEN_MUT) {
      return 1;
    }

    if (start + 2 == end) {
      return -1;
    }

    return 2;
  }

  /// Checks the source parameter mode after primitive or nominal type classification.
  /// Nominal names still require binding. A compound type is never a storage loan.
  public boolean sourceParameterModeValid(long baseType, boolean compound, long mode) {
    if (mode == 0) {
      if (compound) {
        return true;
      }

      return baseType != TYPE_BYTE_VIEW;
    }

    if (compound) {
      return false;
    }

    if (mode == 1) {
      if (baseType == TYPE_UTF8) {
        return true;
      }

      if (baseType == TYPE_BYTES) {
        return true;
      }

      return baseType == TYPE_BYTE_VIEW;
    }

    if (mode == 2) {
      if (baseType == TYPE_REGION) {
        return true;
      }

      if (baseType == TYPE_WORDS) {
        return true;
      }

      if (baseType == TYPE_BYTES) {
        return true;
      }

      return baseType == TYPE_LONG_MAP;
    }

    return false;
  }
}
