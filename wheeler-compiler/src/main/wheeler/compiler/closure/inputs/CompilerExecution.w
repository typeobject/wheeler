//! Runs the compiler from one framed binary input and one caller-owned output.

module wheeler.compiler.closure.compiler_execution;

import wheeler.compiler.closure.compiler_inputs;
import wheeler.compiler.closure.counted_constant_executor;
import wheeler.compiler.closure.executable_compiler;
import wheeler.compiler.closure.module_symbols;
import wheeler.compiler.closure.plan;
import wheeler.compiler.compiler_core;
import wheeler.compiler.constant_product_schema;
import wheeler.core.encoding.binary;

classical class CompilerExecution {
  private const long MAX_SOURCE_BYTES = 32768;
  private const long MAX_MODULES = 512;
  private const long MAX_IMPORTS = 3072;
  private const long PLAN_BYTES = (7 * MAX_MODULES + 2 * MAX_IMPORTS) * 8;
  private const long SYMBOL_BYTES = (7 * MAX_MODULES + MAX_IMPORTS + 8 * MAX_CONSTANT_PRODUCTS) * 8;

  private CoreCompilation compileSourceRange(
    borrow byteview input,
    long start,
    long length,
    borrow mut bytes output
  ) {
    assert(0 < length);
    assert(length < MAX_SOURCE_BYTES + 1);
    assert(-1 < start);
    assert(start < bufferLength(input) - length + 1);

    region arena = new region(/* bytes= */ MAX_SOURCE_BYTES, /* allocations= */ 1);
    bytes copy = allocateBytes(arena, length);
    long offset = 0;
    while (offset < length) limit MAX_SOURCE_BYTES {
      setByte(copy, offset, input[start + offset]);
      offset += 1;
    }

    utf8 source = freezeUtf8(copy);
    CoreCompilation result = compileMinimalCore(source, output);
    drop(source);
    drop(arena);
    return result;
  }

  private CoreCompilation compileModules(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    boolean callableDependencies,
    borrow mut words identityStarts,
    borrow mut words targets,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words ranks,
    borrow mut words order,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut bytes output
  ) {
    region arena = new region(/* bytes= */ SYMBOL_BYTES, /* allocations= */ 16);
    words firstSymbols = allocate(arena, MAX_MODULES);
    words symbolCounts = allocate(arena, MAX_MODULES);
    words moduleStarts = allocate(arena, MAX_MODULES);
    words moduleLengths = allocate(arena, MAX_MODULES);
    words classStarts = allocate(arena, MAX_MODULES);
    words classLengths = allocate(arena, MAX_MODULES);
    words importedCounts = allocate(arena, MAX_MODULES);
    words edgeCounts = allocate(arena, MAX_IMPORTS);
    words owners = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words names = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words sizes = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words kinds = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words visibility = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words types = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words values = allocate(arena, MAX_CONSTANT_PRODUCTS);
    words resolved = allocate(arena, MAX_CONSTANT_PRODUCTS);

    CountedModuleSymbolPlan symbols = indexCountedModuleSymbols(
      archive,
      plan,
      targets,
      firstImports,
      directCounts,
      ranks,
      order,
      starts,
      lengths,
      firstSymbols,
      symbolCounts,
      moduleStarts,
      moduleLengths,
      classStarts,
      classLengths,
      importedCounts,
      edgeCounts,
      owners,
      names,
      sizes,
      kinds,
      visibility,
      types,
      values,
      resolved
    );

    // Every dependency must be complete, even if the root never reads a
    // particular constant. A missing or ambiguous value cannot become zero.
    long symbol = 0;
    while (symbol < symbols.symbolCount) limit MAX_CONSTANT_PRODUCTS {
      assert(resolved[symbol] == 1);
      symbol += 1;
    }

    CoreCompilation result = new CoreCompilation(0, 0);
    if (callableDependencies) {
      long length = compileExecutableArchive(
        archive,
        manifest,
        plan,
        identityStarts,
        targets,
        firstImports,
        directCounts,
        order,
        starts,
        lengths,
        firstSymbols,
        symbolCounts,
        moduleStarts,
        moduleLengths,
        classStarts,
        classLengths,
        names,
        sizes,
        visibility,
        types,
        values,
        resolved,
        output
      );

      // Section six starts at the offset in the verified code directory row.
      result = new CoreCompilation(length, readUnsigned(output, 208, 8));
    } else {
      CountedConstantExecution scalar = compileCountedConstantRoot(
        archive,
        plan.rootModule,
        1,
        starts,
        lengths,
        firstImports,
        directCounts,
        targets,
        edgeCounts,
        firstSymbols,
        symbolCounts,
        moduleStarts,
        moduleLengths,
        names,
        sizes,
        visibility,
        types,
        values,
        resolved,
        output
      );
      assert(scalar.attempted);
      result = new CoreCompilation(scalar.length, scalar.codeStart);
    }

    drop(resolved);
    drop(values);
    drop(types);
    drop(visibility);
    drop(kinds);
    drop(sizes);
    drop(names);
    drop(owners);
    drop(edgeCounts);
    drop(importedCounts);
    drop(classLengths);
    drop(classStarts);
    drop(moduleLengths);
    drop(moduleStarts);
    drop(symbolCounts);
    drop(firstSymbols);
    drop(arena);
    return result;
  }

  private CoreCompilation compilePlan(
    borrow byteview archive,
    borrow byteview manifest,
    CountedClosurePlan plan,
    borrow mut words identityStarts,
    borrow mut words targets,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words firstImports,
    borrow mut words directCounts,
    borrow mut words ranks,
    borrow mut words order,
    borrow mut words executable,
    borrow mut bytes output
  ) {
    long root = plan.rootModule;
    assert(plan.externalCount == 0);
    assert(executable[root] == 1);
    if (plan.moduleCount == 1) {
      return compileSourceRange(archive, starts[root], lengths[root], output);
    }

    // A dependency with code needs its own descriptor and linked calls.
    // Select the product path before attempting any scalar substitution.
    boolean callableDependencies = false;
    long module = 0;
    while (module < plan.moduleCount) limit MAX_MODULES {
      if (module != root) {
        if (executable[module] == 1) {
          callableDependencies = true;
        }
      }

      module += 1;

    }

    return compileModules(
      archive,
      manifest,
      plan,
      callableDependencies,
      identityStarts,
      targets,
      firstImports,
      directCounts,
      ranks,
      order,
      starts,
      lengths,
      output
    );
  }

  private CoreCompilation compileArchive(
    borrow byteview archive,
    borrow byteview manifest,
    borrow mut bytes output
  ) {
    region arena = new region(/* bytes= */ PLAN_BYTES, /* allocations= */ 9);
    words identities = allocate(arena, MAX_MODULES);
    words targets = allocate(arena, MAX_IMPORTS);
    words starts = allocate(arena, MAX_MODULES);
    words lengths = allocate(arena, MAX_MODULES);
    words firstImports = allocate(arena, MAX_MODULES);
    words directCounts = allocate(arena, MAX_MODULES);
    words ranks = allocate(arena, MAX_IMPORTS);
    words order = allocate(arena, MAX_MODULES);
    words executable = allocate(arena, MAX_MODULES);
    CompilerInputResult inputs = openCompilerInputs(
      archive,
      manifest,
      identities,
      targets,
      starts,
      lengths,
      firstImports,
      directCounts,
      ranks,
      order,
      executable
    );

    CoreCompilation compiled = new CoreCompilation(0, 0);
    match (inputs) {
      case CompilerInputResult.Value(CompilerInputPlan plan) {
        compiled = compilePlan(
          archive,
          manifest,
          plan.closure,
          identities,
          targets,
          starts,
          lengths,
          firstImports,
          directCounts,
          ranks,
          order,
          executable,
          output
        );
      }
      case CompilerInputResult.Error(long offset) {
        // Failure offsets are nonnegative. Trap before the caller can
        // mistake an invalid package for an empty compilation.
        assert(offset < 0);
      }
    }

    drop(executable);
    drop(order);
    drop(ranks);
    drop(directCounts);
    drop(firstImports);
    drop(lengths);
    drop(starts);
    drop(targets);
    drop(identities);
    drop(arena);
    return compiled;
  }

  /// A zero archive length selects one strict UTF-8 source. A nonzero
  /// length selects the archive and manifest transport used by the planner.
  public CoreCompilation compileCompilerInput(borrow byteview source, borrow mut bytes output) {
    assert(4 < bufferLength(source));
    if (readUnsigned(source, 0, 4) == 0) {
      return compileSourceRange(source, 4, bufferLength(source) - 4, output);
    }

    CompilerInputFrame frame = compilerInputFrame(source);
    region input = new region(/* bytes= */ COMPILER_INPUT_BYTES, /* allocations= */ 2);
    bytes archive = allocateBytes(input, frame.archiveLength);
    bytes manifest = allocateBytes(input, frame.manifestLength);
    copyCompilerInputs(source, archive, manifest);

    CoreCompilation compiled = compileArchive(archive, manifest, output);
    drop(manifest);
    drop(archive);
    drop(input);
    return compiled;
  }
}
