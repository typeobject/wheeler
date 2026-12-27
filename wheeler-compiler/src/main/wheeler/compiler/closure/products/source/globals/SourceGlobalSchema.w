//! Defines declared state columns and their canonical name-reference extension.

module wheeler.compiler.closure.source_global_schema;

import wheeler.compiler.compiler_token_limits;
import wheeler.compiler.opcodes;

classical class SourceGlobalSchema {
  /// A source-local artifact must fit the native interpreter.
  public const long MAX_SOURCE_GLOBALS = INTERPRETER_GLOBAL_COUNT;
  /// Keep the name limit here so the schema depends only on constant tables.
  public const long MAX_SOURCE_MODULE_STRINGS = 256;
  /// Linked state shares a source name directory with the class and methods.
  public const long LINKED_STATE_ROWS = MAX_SOURCE_MODULE_STRINGS;
  /// Counts copied name start, name length, signed value, and source declaration start.
  public const long SOURCE_GLOBAL_COLUMNS = 4;
  /// Sizes the complete source-global declaration window.
  public const long SOURCE_GLOBAL_ROWS = MAX_SOURCE_GLOBALS * SOURCE_GLOBAL_COLUMNS;
  /// Starts copied name lengths after copied name starts.
  public const long SOURCE_GLOBAL_LENGTH_ROW = MAX_SOURCE_GLOBALS;
  /// Starts signed initial values after the two name columns.
  public const long SOURCE_GLOBAL_VALUE_ROW = SOURCE_GLOBAL_LENGTH_ROW + MAX_SOURCE_GLOBALS;
  /// Retains the declaration name's byte start in the immutable module source.
  public const long SOURCE_GLOBAL_DECLARATION_ROW = SOURCE_GLOBAL_VALUE_ROW + MAX_SOURCE_GLOBALS;
  /// Bounds the copied name of each source state declaration.
  public const long SOURCE_GLOBAL_NAME_BYTES = MAX_QUALIFIED_NAME_BYTES;
  /// Reserves the largest admitted copied name for every source global.
  public const long SOURCE_GLOBAL_NAMES = MAX_SOURCE_GLOBALS * SOURCE_GLOBAL_NAME_BYTES;
  /// Starts canonical name IDs after the complete declaration-product columns.
  public const long SOURCE_GLOBAL_NAME_ID_ROW = SOURCE_GLOBAL_ROWS;
  /// Sizes the complete declaration and canonical-name window.
  public const long SOURCE_GLOBAL_PUBLICATION_ROWS = SOURCE_GLOBAL_NAME_ID_ROW + MAX_SOURCE_GLOBALS;
}
