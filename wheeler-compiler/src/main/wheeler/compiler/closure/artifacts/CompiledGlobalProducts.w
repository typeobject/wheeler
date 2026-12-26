//! Decodes source-local globals into one counted closure product window.

module wheeler.compiler.closure.compiled_global_products;

import wheeler.compiler.artifact_directory;
import wheeler.core.encoding.binary;

classical class CompiledGlobalProducts {
  private const long GLOBAL_ROWS = 20480;
  private const long MAX_GLOBALS = 4096;
  private const long MAX_MODULES = 512;
  private const long MAX_STRINGS = 16384;

  /// Appends one exact globals prefix after validating every row.
  public long appendCompiledGlobalProducts(
    borrow byteview artifact,
    long artifactLength,
    long moduleOwner,
    long moduleStringBase,
    long moduleStringCount,
    long closureGlobalCount,
    borrow mut words closureGlobals
  ) {
    assert(-1 < moduleOwner);
    assert(moduleOwner < MAX_MODULES);
    assert(-1 < moduleStringBase);
    assert(-1 < moduleStringCount);
    assert(moduleStringCount < MAX_STRINGS - moduleStringBase + 1);
    assert(-1 < closureGlobalCount);
    assert(closureGlobalCount < MAX_GLOBALS + 1);
    assert(bufferLength(closureGlobals) == GLOBAL_ROWS);

    Section types = artifactSection(artifact, artifactLength, /* minimumSections= */ 1, 3);
    assert(3 < types.length);
    long count = readUnsigned(artifact, types.start, 4);
    assert(count < MAX_GLOBALS - closureGlobalCount + 1);
    assert(count * 16 < types.length - 4 + 1);

    // The source bytes stay immutable for both walks. Check all names and
    // type codes before copying the first row. Every pair of initial-value
    // words is representable, including the most negative signed value.
    long index = 0;
    while (index < count) limit MAX_GLOBALS {
      long cursor = types.start + 4 + index * 16;
      assert(readUnsigned(artifact, cursor, 4) < moduleStringCount);
      assert(0 < readUnsigned(artifact, cursor + 4, 4));
      index += 1;
    }

    index = 0;
    while (index < count) limit MAX_GLOBALS {
      long start = types.start + 4 + index * 16;
      long row = closureGlobalCount + index;
      set(closureGlobals, row, moduleStringBase + readUnsigned(artifact, start, 4));
      set(closureGlobals, 4096 + row, readUnsigned(artifact, start + 4, 4));
      set(closureGlobals, 8192 + row, readUnsigned(artifact, start + 8, 4));
      set(closureGlobals, 12288 + row, readUnsigned(artifact, start + 12, 4));
      set(closureGlobals, 16384 + row, moduleOwner);
      index += 1;
    }

    return closureGlobalCount + count;
  }
}
