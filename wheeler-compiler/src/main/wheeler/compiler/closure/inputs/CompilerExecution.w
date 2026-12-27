//! Runs the compiler from one framed binary input and one caller-owned output.

module wheeler.compiler.closure.compiler_execution;

import wheeler.compiler.artifact_directory;
import wheeler.compiler.closure.compiler_inputs;
import wheeler.compiler.closure.executable_compiler;
import wheeler.compiler.closure.locked_packages;
import wheeler.compiler.closure.module_symbols;
import wheeler.compiler.closure.package_frames;
import wheeler.compiler.closure.plan;
import wheeler.compiler.compiler_core;
import wheeler.compiler.constant_product_schema;
import wheeler.core.encoding.binary;
import wheeler.crypto.sha256;

classical class CompilerExecution {
  private const long MAX_SOURCE_BYTES = 32768;
  private const long MAX_MODULES = 512;
  private const long MAX_IMPORTS = 3072;
  private const long PLAN_BYTES = (7 * MAX_MODULES + 2 * MAX_IMPORTS + 2 * INPUT_NAME_ROWS) * 8
    + 64;
  private const long SOURCE_WINDOWS = 8;
  private const long SOURCE_SET = 4294967294;
  private const long LIBRARY_SET = 4294967293;
  private const long RANGE_BYTES = 2 * SOURCE_WINDOWS * 8;
  private const long WINDOW_BYTES = PLAN_BYTES + 4 + SOURCE_WINDOWS * (MAX_SOURCE_BYTES + 64);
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
    boolean library,
    borrow byteview archive,
    borrow byteview packages,
    long localModules,
    CountedClosurePlan plan,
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

    // A library exports qualified names even when it has no imports.
    if (library) {
      assert(0 < moduleLengths[plan.rootModule]);
    }

    long length = compileExecutableArchive(
      library,
      archive,
      packages,
      localModules,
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

    Section code = sectionAt(output, 5);
    CoreCompilation result = new CoreCompilation(length, code.start);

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

  private long hex(long digit) {
    if (digit < 10) {
      return 48 + digit;
    }

    return 87 + digit;
  }

  // The declaration passes address names and digests in one loan. Keep
  // each source in its own window and put its identity beside the others.
  // The first four zero bytes select source order for this private frame.
  private void stageWindows(
    borrow byteview input,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut bytes archive,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words identities,
    borrow mut bytes digest
  ) {
    region hash = new region(/* bytes= */ 1088, /* allocations= */ 3);
    long cursor = 4 + bufferLength(offsets) * 64;
    long row = 0;
    while (row < bufferLength(offsets)) limit SOURCE_WINDOWS {
      long first = offsets[row];
      long size = sizes[row];
      assert(-1 < first);
      assert(first < bufferLength(input) - size + 1);
      set(starts, row, cursor);
      set(lengths, row, size);
      long index = 0;
      while (index < size) limit MAX_SOURCE_BYTES {
        setByte(archive, cursor + index, input[first + index]);
        index += 1;
      }

      hashSha256Range(input, first, size, digest, hash);
      long identity = 4 + row * 64;
      set(identities, row, identity);
      long byteIndex = 0;
      while (byteIndex < 32) limit 32 {
        long value = digest[byteIndex];
        setByte(archive, identity + 2 * byteIndex, hex(value / 16));
        setByte(archive, identity + 2 * byteIndex + 1, hex(value % 16));
        byteIndex += 1;
      }

      cursor += size;
      row += 1;
    }

    assert(cursor == bufferLength(archive));
    hashSha256(archive, digest, hash);
    drop(hash);
  }

  /// Compile a closed set of physical source windows. Derive the graph
  /// from the source headers before giving any body access to an import.
  public CoreCompilation compileSourceWindows(
    boolean library,
    borrow byteview input,
    long root,
    borrow mut words offsets,
    borrow mut words sizes,
    borrow mut bytes output
  ) {
    long count = bufferLength(offsets);
    assert(0 < count);
    assert(count < SOURCE_WINDOWS + 1);
    assert(count == bufferLength(sizes));
    long size = 4 + 64 * count;
    long row = 0;
    while (row < count) limit SOURCE_WINDOWS {
      assert(0 < sizes[row]);
      assert(sizes[row] < MAX_SOURCE_BYTES + 1);
      size += sizes[row];
      row += 1;
    }

    region arena = new region(/* bytes= */ WINDOW_BYTES, /* allocations= */ 10);
    bytes archive = allocateBytes(arena, size);
    bytes digest = allocateBytes(arena, /* length= */ 32);
    words identities = allocate(arena, MAX_MODULES);
    words starts = allocate(arena, MAX_MODULES);
    words lengths = allocate(arena, MAX_MODULES);
    words targets = allocate(arena, MAX_IMPORTS);
    words first = allocate(arena, MAX_MODULES);
    words counts = allocate(arena, MAX_MODULES);
    words ranks = allocate(arena, MAX_IMPORTS);
    words order = allocate(arena, MAX_MODULES);
    stageWindows(input, offsets, sizes, archive, starts, lengths, identities, digest);

    CountedClosurePlan plan = planSourceWindows(
      archive,
      count,
      root,
      starts,
      lengths,
      targets,
      first,
      counts,
      ranks,
      order
    );
    CoreCompilation compiled = compileModules(
      library,
      archive,
      digest,
      count,
      plan,
      identities,
      targets,
      first,
      counts,
      ranks,
      order,
      starts,
      lengths,
      output
    );
    drop(order);
    drop(ranks);
    drop(counts);
    drop(first);
    drop(targets);
    drop(lengths);
    drop(starts);
    drop(identities);
    drop(digest);
    drop(archive);
    drop(arena);
    return compiled;
  }

  private CoreCompilation compileArchive(borrow byteview input, borrow mut bytes output) {
    CompilerPackages frame = compilerPackages(input);
    region arena = new region(/* bytes= */ PLAN_BYTES, /* allocations= */ 12);
    words names = allocate(arena, INPUT_NAME_ROWS);
    words sizes = allocate(arena, INPUT_NAME_ROWS);
    words identities = allocate(arena, MAX_MODULES);
    words targets = allocate(arena, MAX_IMPORTS);
    words starts = allocate(arena, MAX_MODULES);
    words lengths = allocate(arena, MAX_MODULES);
    words firstImports = allocate(arena, MAX_MODULES);
    words directCounts = allocate(arena, MAX_MODULES);
    words ranks = allocate(arena, MAX_IMPORTS);
    words order = allocate(arena, MAX_MODULES);
    words executable = allocate(arena, MAX_MODULES);
    CompilerInputPlan tool = openFramedPackage(
      input,
      frame.tool,
      names,
      sizes,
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

    assert(executable[tool.closure.rootModule] == 1);
    drop(executable);

    // Freeze the two package identities before resolving external edges.
    // Source ranges still address separate WPK windows in the same loan.
    long bytesUsed = 32;
    if (0 < frame.library.length) {
      bytesUsed = 64;
    }

    bytes packages = allocateBytes(arena, bytesUsed);
    packageIdentities(input, frame, packages);
    CountedClosurePlan plan = bindLockedPackage(
      input,
      frame.library,
      tool,
      names,
      sizes,
      identities,
      targets,
      starts,
      lengths,
      firstImports,
      directCounts,
      ranks,
      order
    );
    drop(sizes);
    drop(names);

    CoreCompilation compiled = compileModules(
      /* library= */ false,
      input,
      packages,
      tool.closure.moduleCount,
      plan,
      identities,
      targets,
      firstImports,
      directCounts,
      ranks,
      order,
      starts,
      lengths,
      output
    );

    drop(packages);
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

  // A source set carries only a root ordinal, lengths and original bytes.
  // Derive names, imports and dependency order from those bytes in Wheeler.
  private CoreCompilation compileSourceFrame(
    boolean library,
    borrow byteview source,
    borrow mut bytes output
  ) {
    long extent = bufferLength(source);
    long count = source[4];
    assert(0 < count);
    assert(count < SOURCE_WINDOWS + 1);
    long cursor = 6 + 4 * count;
    assert(cursor < extent);
    long root = source[5];
    assert(root < count);

    region arena = new region(/* bytes= */ RANGE_BYTES, /* allocations= */ 2);
    words offsets = allocate(arena, count);
    words sizes = allocate(arena, count);
    long row = 0;
    while (row < count) limit SOURCE_WINDOWS {
      long size = readUnsigned(source, 6 + 4 * row, 4);
      assert(size < extent - cursor + 1);
      set(offsets, row, cursor);
      set(sizes, row, size);
      cursor += size;
      row += 1;
    }

    assert(cursor == extent);
    CoreCompilation result = compileSourceWindows(
      library,
      source,
      root,
      offsets,
      sizes,
      output
    );
    drop(sizes);
    drop(offsets);
    drop(arena);
    return result;
  }

  /// A zero length selects the scalar profile. The two typed selectors
  /// choose the root contract before the compiler reads any declarations.
  public CoreCompilation compileCompilerInput(borrow byteview source, borrow mut bytes output) {
    assert(4 < bufferLength(source));
    long selector = readUnsigned(source, 0, 4);
    if (selector == 0) {
      return compileSourceRange(source, 4, bufferLength(source) - 4, output);
    }

    if (selector == SOURCE_SET) {
      return compileSourceFrame(/* library= */ false, source, output);
    }

    if (selector == LIBRARY_SET) {
      return compileSourceFrame(/* library= */ true, source, output);
    }

    return compileArchive(source, output);
  }
}
