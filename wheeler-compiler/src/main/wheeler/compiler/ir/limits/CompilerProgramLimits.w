//! Names the source and linked program windows used by compiler passes.

module wheeler.compiler.compiler_program_limits;

classical class CompilerProgramLimits {
  /// Caps source statements in one bounded entry or helper body.
  public const long MAX_MINIMAL_STATEMENTS = 64;
  /// Holds two parameter names before a full helper statement table.
  public const long MAX_HELPER_RESOLUTION_STARTS = MAX_MINIMAL_STATEMENTS + 2;

  /// Counts descriptors across all modules of one linked program.
  public const long MAX_CLOSURE_FUNCTIONS = 4096;
  /// Counts both forward and inverse instructions in the closure.
  public const long MAX_CLOSURE_INSTRUCTIONS = 131072;
  /// Includes serialized result prefixes as well as frame locals.
  public const long MAX_CLOSURE_LOCAL_TYPES = 1048576;
  /// Caps the final code section, including generated inverses.
  public const long MAX_LINKED_CODE_BYTES = 4194304;
  /// All four aggregate kinds share one closure table.
  public const long MAX_AGGREGATES = 4096;
  /// Each variant owns a contiguous range of case rows.
  public const long MAX_CASES = 8192;
  /// Counts global slots in closure order.
  public const long MAX_GLOBALS = 4096;
  /// Counts record fields, sequence elements and case payload fields.
  public const long MAX_MEMBERS = 16384;
}
