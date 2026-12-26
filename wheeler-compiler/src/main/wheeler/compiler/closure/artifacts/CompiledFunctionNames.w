//! Binds source-local function names to counted closure string references.

module wheeler.compiler.closure.compiled_function_names;

import wheeler.compiler.artifact_directory;
import wheeler.core.encoding.binary;

classical class CompiledFunctionNames {
  private const long MAX_FUNCTIONS = 4096;
  private const long MAX_STRINGS = 16384;

  private void appendFunctionNames(
    borrow byteview artifact,
    long artifactLength,
    long moduleStringBase,
    long moduleStringCount,
    long firstFunction,
    long count,
    boolean exact,
    borrow mut words names
  ) {
    assert(-1 < moduleStringBase);
    assert(-1 < moduleStringCount);
    assert(moduleStringCount < MAX_STRINGS - moduleStringBase + 1);
    assert(-1 < firstFunction);
    assert(0 < count);
    assert(count < MAX_FUNCTIONS - firstFunction + 1);
    assert(bufferLength(names) == MAX_FUNCTIONS);

    // All descriptors must fit the function section itself. A shorter
    // prefix omits verifier stubs whose names never enter the closure.
    Section table = artifactSection(artifact, artifactLength, /* minimumSections= */ 1, 5);
    assert(3 < table.length);
    long declared = readUnsigned(artifact, table.start, 4);
    assert(declared < MAX_FUNCTIONS + 1);
    assert(declared * DESCRIPTOR_BYTES < table.length - 4 + 1);
    assert(count < declared + 1);
    if (exact) {
      assert(count == declared);
    }

    long first = table.start + 4;
    long index = 0;
    while (index < count) limit MAX_FUNCTIONS {
      long descriptor = first + index * DESCRIPTOR_BYTES;
      assert(readUnsigned(artifact, descriptor, 4) == index);
      assert(readUnsigned(artifact, descriptor + 4, 4) < moduleStringCount);
      index += 1;
    }

    index = 0;
    while (index < count) limit MAX_FUNCTIONS {
      long name = readUnsigned(artifact, first + index * DESCRIPTOR_BYTES + 4, 4);
      set(names, firstFunction + index, moduleStringBase + name);
      index += 1;
    }
  }

  /// Appends exact descriptor names into an already assigned function window.
  public void appendCompiledFunctionNames(
    borrow byteview artifact,
    long artifactLength,
    long moduleStringBase,
    long moduleStringCount,
    long firstFunction,
    long expectedFunctionCount,
    borrow mut words closureFunctionNameRows
  ) {
    appendFunctionNames(
      artifact,
      artifactLength,
      moduleStringBase,
      moduleStringCount,
      firstFunction,
      expectedFunctionCount,
      /* exact= */ true,
      closureFunctionNameRows
    );
  }

  /// Appends the local prefix from an artifact with suffix stubs.
  public void appendRetainedCompiledFunctionNames(
    borrow byteview artifact,
    long artifactLength,
    long moduleStringBase,
    long moduleStringCount,
    long firstFunction,
    long retainedFunctionCount,
    borrow mut words closureFunctionNameRows
  ) {
    appendFunctionNames(
      artifact,
      artifactLength,
      moduleStringBase,
      moduleStringCount,
      firstFunction,
      retainedFunctionCount,
      /* exact= */ false,
      closureFunctionNameRows
    );
  }

  /// Resolves all string references before changing any final ID.
  public void resolveLinkedFunctionNameIds(
    long functionCount,
    long closureStringCount,
    borrow mut words closureFunctionNameRows,
    borrow mut words finalStringRows,
    borrow mut words finalFunctionNameIds
  ) {
    assert(0 < functionCount);
    assert(functionCount < MAX_FUNCTIONS + 1);
    assert(-1 < closureStringCount);
    assert(closureStringCount < MAX_STRINGS + 1);
    assert(bufferLength(closureFunctionNameRows) == MAX_FUNCTIONS);
    assert(bufferLength(finalStringRows) == MAX_STRINGS);
    assert(bufferLength(finalFunctionNameIds) == MAX_FUNCTIONS);

    long function = 0;
    while (function < functionCount) limit MAX_FUNCTIONS {
      long sourceName = closureFunctionNameRows[function];
      assert(-1 < sourceName);
      assert(sourceName < closureStringCount);
      long finalName = finalStringRows[sourceName];
      assert(-1 < finalName);
      assert(finalName < closureStringCount);
      function += 1;
    }

    function = 0;
    while (function < functionCount) limit MAX_FUNCTIONS {
      set(finalFunctionNameIds, function, finalStringRows[closureFunctionNameRows[function]]);
      function += 1;
    }
  }
}
