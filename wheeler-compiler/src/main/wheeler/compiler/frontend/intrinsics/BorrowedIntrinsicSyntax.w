//! Share intrinsic argument positions between syntax and local resolution.

module wheeler.compiler.borrowed_intrinsic_syntax;

import wheeler.compiler.borrowed_intrinsic_kinds;
import wheeler.compiler.source_scalars;
import wheeler.compiler.tokens;

classical class BorrowedIntrinsicSyntax {
  /// The first argument names the storage. Each later name follows a
  /// separator. Keep the offset relative so every use shares the same form.
  public record IntrinsicForm(long opcode, long first, long count) {}

  /// Indexing places the owner before `[`. A call places it after `(`.
  /// A declaration adds two tokens to the corresponding return form.
  public IntrinsicForm intrinsicForm(long kind) {
    if (kind == STATEMENT_SET_WORD_NAMED) {
      return new IntrinsicForm(STATEMENT_SET_WORD, 2, 3);
    }

    if (kind == STATEMENT_SET_BYTE_NAMED) {
      return new IntrinsicForm(STATEMENT_SET_BYTE, 2, 3);
    }

    if (kind == STATEMENT_MAP_PUT_NAMED) {
      return new IntrinsicForm(STATEMENT_MAP_PUT, 2, 3);
    }

    if (kind == STATEMENT_RETURN_BUFFER_GET_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_BUFFER_GET, 1, 2);
    }

    if (kind == STATEMENT_LOCAL_BUFFER_GET_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_BUFFER_GET, 3, 2);
    }

    if (kind == STATEMENT_RETURN_BUFFER_LENGTH_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_BUFFER_LENGTH, 3, 1);
    }

    if (kind == STATEMENT_LOCAL_BUFFER_LENGTH_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_BUFFER_LENGTH, 5, 1);
    }

    if (kind == STATEMENT_RETURN_UTF8_SCALAR_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_UTF8_SCALAR, 3, 2);
    }

    if (kind == STATEMENT_LOCAL_UTF8_SCALAR_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_UTF8_SCALAR, 5, 2);
    }

    if (kind == STATEMENT_RETURN_UTF8_WIDTH_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_UTF8_WIDTH, 3, 2);
    }

    if (kind == STATEMENT_LOCAL_UTF8_WIDTH_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_UTF8_WIDTH, 5, 2);
    }

    if (kind == STATEMENT_RETURN_MAP_GET_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_MAP_GET, 3, 2);
    }

    if (kind == STATEMENT_LOCAL_MAP_GET_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_MAP_GET, 5, 2);
    }

    if (kind == STATEMENT_RETURN_MAP_HAS_NAMED) {
      return new IntrinsicForm(STATEMENT_RETURN_MAP_HAS, 3, 2);
    }

    if (kind == STATEMENT_LOCAL_MAP_HAS_NAMED) {
      return new IntrinsicForm(STATEMENT_LOCAL_MAP_HAS, 5, 2);
    }

    return new IntrinsicForm(-1, 0, 0);
  }

  /// Leave unrelated statements to their own width parser.
  public boolean borrowedIntrinsicSourceStatement(long kind) {
    IntrinsicForm form = intrinsicForm(kind);
    return 0 < form.count;
  }

  /// The head classifier has selected the operation. Check both delimiters
  /// and the exact number of names before advancing to the next statement.
  public long borrowedIntrinsicStatementWidth(
    borrow utf8 source,
    borrow mut words kinds,
    borrow mut words starts,
    long head,
    long kind
  ) {
    IntrinsicForm form = intrinsicForm(kind);
    if (form.count == 0) {
      return -1;
    }

    // A local subscript starts at the same offset as a returned call.
    // Only the local form needs a destination and an assignment sign.
    boolean indexed = form.opcode == STATEMENT_RETURN_BUFFER_GET;
    boolean declaration = form.first == 5;
    if (form.opcode == STATEMENT_LOCAL_BUFFER_GET) {
      indexed = true;
      declaration = true;
    }

    if (declaration) {
      if (kinds[head + 1] != 1) {
        return -1;
      }

      if (
        punctuationAt(source, kinds, starts, head + 2, PUNCTUATION_ASSIGN) == false
      ) {
        return -1;
      }
    }

    long owner = head + form.first;
    if (kinds[owner] != 1) {
      return -1;
    }

    if (indexed) {
      if (
        punctuationAt(source, kinds, starts, owner + 1, PUNCTUATION_OPEN_SQUARE) == false
      ) {
        return -1;
      }

      if (kinds[owner + 2] != 1) {
        return -1;
      }

      if (punctuationAt(source, kinds, starts, owner + 3, PUNCTUATION_CLOSE_SQUARE)) {
        return terminatedWidth(source, kinds, starts, head, owner + 4);
      }

      return -1;
    }

    if (
      punctuationAt(source, kinds, starts, owner - 1, PUNCTUATION_OPEN_PAREN) == false
    ) {
      return -1;
    }

    long argument = 1;
    long cursor = owner + 1;
    while (argument < form.count) limit 2 {
      if (punctuationAt(source, kinds, starts, cursor, PUNCTUATION_COMMA) == false) {
        return -1;
      }

      if (kinds[cursor + 1] != 1) {
        return -1;
      }

      argument += 1;
      cursor += 2;
    }

    return closedStatementWidth(source, kinds, starts, head, cursor);
  }
}
