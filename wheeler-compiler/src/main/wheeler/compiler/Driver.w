//! Compiles binary inputs, separate source windows and scalar recovery sources.

module wheeler.compiler.driver;

import wheeler.compiler.closure.active_source_slots;
import wheeler.compiler.closure.aggregate_compiled_callable_bodies;
import wheeler.compiler.closure.aggregate_dependency_products;
import wheeler.compiler.closure.aggregate_descriptor_rows;
import wheeler.compiler.closure.aggregate_identities;
import wheeler.compiler.closure.aggregate_loan_verifier;
import wheeler.compiler.closure.aggregate_operand_relocations;
import wheeler.compiler.closure.aggregate_type_resolution;
import wheeler.compiler.closure.callable_dependency_products;
import wheeler.compiler.closure.callable_function_rows;
import wheeler.compiler.closure.callable_identities;
import wheeler.compiler.closure.canonical_product_emitter;
import wheeler.compiler.closure.compiled_aggregate_layouts;
import wheeler.compiler.closure.compiled_body_archive;
import wheeler.compiler.closure.compiled_callable_bodies;
import wheeler.compiler.closure.compiled_function_names;
import wheeler.compiler.closure.compiled_function_products;
import wheeler.compiler.closure.compiled_global_products;
import wheeler.compiler.closure.compiled_proof_products;
import wheeler.compiler.closure.compiled_string_products;
import wheeler.compiler.closure.compiler_execution;
import wheeler.compiler.closure.counted_aggregate_layouts;
import wheeler.compiler.closure.counted_constant_executor;
import wheeler.compiler.closure.counted_function_products;
import wheeler.compiler.closure.function_product_identities;
import wheeler.compiler.closure.identity_relocation_emitter;
import wheeler.compiler.closure.imported_call_relocations;
import wheeler.compiler.closure.imported_callable_stubs;
import wheeler.compiler.closure.instruction_ownership_products;
import wheeler.compiler.closure.linked_aggregate_sections;
import wheeler.compiler.closure.linked_container;
import wheeler.compiler.closure.linked_function_section;
import wheeler.compiler.closure.linked_instruction_code;
import wheeler.compiler.closure.linked_local_types;
import wheeler.compiler.closure.linked_manifest_section;
import wheeler.compiler.closure.linked_proof_section;
import wheeler.compiler.closure.linked_string_section;
import wheeler.compiler.closure.local_call_relocations;
import wheeler.compiler.closure.module_callables;
import wheeler.compiler.closure.module_symbols;
import wheeler.compiler.closure.ownership_product_identities;
import wheeler.compiler.closure.relocation_identities;
import wheeler.compiler.closure.scalar_module_identities;
import wheeler.compiler.closure.schedule;
import wheeler.compiler.closure.source_call_products;
import wheeler.compiler.compiler_core;

classical class CompilerDriver {
  /// Carries the exact bounds of one verified compiler artifact.
  public record Compilation(long length, long codeStart) {}

  /// Compiles a framed source or a counted archive from the binary host input.
  public Compilation compileInput(borrow byteview input, borrow mut bytes output) {
    CoreCompilation result = compileCompilerInput(input, output);
    assert(0 < result.length);
    return new Compilation(result.length, result.codeStart);
  }

  /// Compile one to eight modules in separate source windows. Paths order
  /// the input rows. The root and its imports determine the function IDs.
  public Compilation compileSourceSet(
    borrow byteview input,
    long root,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut bytes output
  ) {
    CoreCompilation result = compileSourceWindows(
      /* library= */ false,
      input,
      root,
      offsets,
      sizes,
      output
    );
    return new Compilation(result.length, result.codeStart);
  }

  /// Compile one scalar recovery source into caller-owned artifact storage.
  public Compilation compileMinimal(borrow utf8 source, borrow mut bytes output) {
    CoreCompilation compiled = compileMinimalCore(source, output);
    return new Compilation(compiled.length, compiled.codeStart);
  }
}
