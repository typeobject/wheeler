//! Defines the shared retained source-call argument table profile.

module wheeler.compiler.closure.source_call_argument_layouts;

classical class SourceCallArgumentLayouts {
  private const long EVALUATION_LOCALS = 1;
  private const long TRANSFER_LOCALS = 1;
  /// Each argument has one evaluation local and one ABI transfer local.
  public const long SOURCE_CALL_ARGUMENT_PHASES = EVALUATION_LOCALS + TRANSFER_LOCALS;
  /// Maximum source-call rows in one module product.
  public const long SOURCE_CALL_COUNT_LIMIT = 256;
  /// A literal uses the operand column for its bits and has no value row.
  public const long SOURCE_CALL_LITERAL = -1;
  /// A state read carries the declaration ordinal, never its initial value.
  public const long SOURCE_CALL_GLOBAL = -2;
  /// Maximum ordered operands in one call.
  public const long SOURCE_CALL_ARITY_LIMIT = 64;
  /// Capacity of each argument column across all source calls.
  public const long SOURCE_CALL_ARGUMENT_LIMIT = SOURCE_CALL_COUNT_LIMIT * SOURCE_CALL_ARITY_LIMIT;
  /// Start of the type or defining-value offset column.
  public const long SOURCE_CALL_ARGUMENT_TYPE_ROW = SOURCE_CALL_ARGUMENT_LIMIT;
  /// Words in one two-column argument or defining-value table.
  public const long SOURCE_CALL_ARGUMENT_ROWS = SOURCE_CALL_ARGUMENT_LIMIT * 2;
}
