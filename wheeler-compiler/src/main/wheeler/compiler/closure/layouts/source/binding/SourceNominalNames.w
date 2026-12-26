//! Finds a record or variant by its exact name in a source file.

module wheeler.compiler.closure.source_nominal_names;

import wheeler.compiler.compiler_token_limits;

classical class SourceNominalNames {
  /// A source plan can hold up to 4,096 record and variant names.
  public const long MAX_SOURCE_NOMINAL_NAMES = 4096;
  private const long MAX_NAME_BYTES = 32768;

  /// Only a single match sets row. A negative count means the input was invalid.
  public record SourceNominalSelection(long row, long count) {}

  /// Spaces and comments may separate the parts of a qualified name. Compare
  /// the scanner tokens in order against the module name in the archive.
  public boolean sameQualifiedModule(
    borrow byteview input,
    long moduleStart,
    long moduleLength,
    long sourceStart,
    borrow mut words starts,
    borrow mut words lengths,
    long first,
    long end
  ) {
    long token = first;
    long matched = 0;
    while (token < end) limit MAX_COMPILER_TOKENS {
      long offset = 0;
      while (offset < lengths[token]) limit MAX_NAME_BYTES {
        if (moduleLength < matched + 1) {
          return false;
        }

        if (
          input[moduleStart + matched] != input[sourceStart + starts[token] + offset]
        ) {
          return false;
        }

        matched += 1;
        offset += 1;
      }

      token += 1;
    }

    return matched == moduleLength;
  }

  private boolean nameWindowValid(borrow byteview source, long start, long length, long limit) {
    if (start < 0) {
      return false;
    }

    if (length < 1) {
      return false;
    }

    if (limit < length) {
      return false;
    }

    return start < bufferLength(source) - length + 1;
  }

  private boolean sameName(borrow byteview source, long left, long right, long length) {
    long offset = 0;
    while (offset < length) limit MAX_NAME_BYTES {
      if (source[left + offset] != source[right + offset]) {
        return false;
      }

      offset += 1;
    }

    return true;
  }

  /// Finds a unique record or variant among count rows starting at first.
  /// Columns hold the kind, name start, and name length. The caller chooses
  /// which rows are visible and how many bytes a name can use.
  public SourceNominalSelection sourceNominalNameSelection(
    borrow byteview source,
    long start,
    long length,
    borrow mut words rows,
    long stride,
    long first,
    long count,
    long nameLimit
  ) {
    if (stride < 1) {
      return new SourceNominalSelection(-1, -1);
    }

    if (MAX_SOURCE_NOMINAL_NAMES < stride) {
      return new SourceNominalSelection(-1, -1);
    }

    if (bufferLength(rows) < 3 * stride) {
      return new SourceNominalSelection(-1, -1);
    }

    if (first < 0) {
      return new SourceNominalSelection(-1, -1);
    }

    if (stride < first) {
      return new SourceNominalSelection(-1, -1);
    }

    if (count < 0) {
      return new SourceNominalSelection(-1, -1);
    }

    if (stride - first < count) {
      return new SourceNominalSelection(-1, -1);
    }

    if (nameLimit < 1) {
      return new SourceNominalSelection(-1, -1);
    }

    if (MAX_NAME_BYTES < nameLimit) {
      return new SourceNominalSelection(-1, -1);
    }

    if (nameWindowValid(source, start, length, nameLimit) == false) {
      return new SourceNominalSelection(-1, -1);
    }

    // Records and variants share a namespace. Keep looking after the first
    // match so a later declaration cannot silently change which type wins.
    long selected = -1;
    long matches = 0;
    long row = first;
    while (row < first + count) limit MAX_SOURCE_NOMINAL_NAMES {
      long kind = rows[row];
      boolean named = kind == 1;
      if (kind == 4) {
        named = true;
      }

      if (named) {
        long candidateStart = rows[stride + row];
        long candidateLength = rows[2 * stride + row];
        if (candidateLength == length) {
          if (
            nameWindowValid(source, candidateStart, candidateLength, nameLimit) == false
          ) {
            return new SourceNominalSelection(-1, -1);
          }

          if (sameName(source, start, candidateStart, length)) {
            selected = row;
            matches += 1;
          }
        }
      }

      row += 1;
    }

    if (matches != 1) {
      selected = -1;
    }

    return new SourceNominalSelection(selected, matches);
  }
}
