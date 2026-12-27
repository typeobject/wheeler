//! Checks host framing and binds the lock-selected WPK to its package graph.

module wheeler.compiler.closure.package_frames;

import wheeler.compiler.closure.compiler_inputs;
import wheeler.compiler.closure.package_target;
import wheeler.compiler.closure.plan;
import wheeler.core.encoding.binary;
import wheeler.crypto.sha256;

classical class PackageFrames {
  private const long LOCKED = 4294967295;
  private const long HEADER = 116;
  private const long DIGEST = 32;

  /// An absent library has zero length. All offsets address the host loan.
  public record CompilerPackages(PackageWindow tool, PackageWindow library) {}

  /// The layout bit belongs to the tool length. The locked marker and
  /// the exact bytes covered by each package digest stay unchanged.
  public boolean packedCompilerInput(borrow byteview input) {
    long field = readUnsigned(input, 0, 4);
    if (field == LOCKED) {
      field = readUnsigned(input, 4, 4);
    }

    return 0 < field / PACKED_FRAMES;
  }

  private void checkLengths(long archive, long graph) {
    assert(0 < archive);
    assert(archive < MAX_ARCHIVE_BYTES + 1);
    assert(0 < graph);
    assert(graph < MAX_MANIFEST_BYTES + 1);
  }

  /// The reserved length introduces four unsigned lengths and the three
  /// digest fields from the selected lock. Each WPK precedes its graph.
  public CompilerPackages compilerPackages(borrow byteview input) {
    long length = bufferLength(input);
    assert(4 < length);
    if (readUnsigned(input, 0, 4) != LOCKED) {
      CompilerInputFrame frame = compilerInputFrame(input);
      PackageWindow single = new PackageWindow(
        4,
        frame.archiveLength,
        4 + frame.archiveLength,
        frame.manifestLength,
        false
      );
      PackageWindow absent = new PackageWindow(0, 0, 0, 0, true);
      return new CompilerPackages(single, absent);
    }

    assert(HEADER < length);
    long archive = readUnsigned(input, 4, 4) % PACKED_FRAMES;
    long graph = readUnsigned(input, 8, 4);
    long dependency = readUnsigned(input, 12, 4);
    long imports = readUnsigned(input, 16, 4);
    checkLengths(archive, graph);
    checkLengths(dependency, imports);

    long next = HEADER + archive + graph;
    assert(next + dependency + imports == length);
    PackageWindow tool = new PackageWindow(HEADER, archive, HEADER + archive, graph, false);
    PackageWindow library = new PackageWindow(
      next,
      dependency,
      next + dependency,
      imports,
      true
    );
    return new CompilerPackages(tool, library);
  }

  private void requireDigest(borrow byteview input, long start, borrow byteview digest) {
    long i = 0;
    while (i < DIGEST) limit DIGEST {
      assert(input[start + i] == digest[i]);
      i += 1;
    }
  }

  private void checkManifest(
    borrow byteview input,
    PackageWindow window,
    long expected,
    borrow mut bytes digest,
    borrow mut region scratch
  ) {
    // The WPK header gives the byte count. Check it against this archive
    // before the hash can follow a forged length into the next window.
    assert(48 < window.length);
    long size = readUnsigned(input, window.start + 8, 4);
    assert(size < window.length - 48);
    hashSha256Range(input, window.start + 16, size, digest, scratch);
    requireDigest(input, expected, digest);
  }

  /// Hash each WPK separately. Its outer checksum covers only its payload.
  /// Signature identities need the digest of the file including that checksum.
  public void packageIdentities(
    borrow byteview input,
    CompilerPackages packages,
    borrow mut bytes identities
  ) {
    region arena = new region(/* bytes= */ 1120, /* allocations= */ 4);
    bytes digest = allocateBytes(arena, DIGEST);
    PackageWindow tool = packages.tool;
    PackageWindow library = packages.library;
    hashSha256Range(input, tool.start, tool.length, digest, arena);
    long i = 0;
    while (i < DIGEST) limit DIGEST {
      setByte(identities, i, digest[i]);
      i += 1;
    }

    if (0 < library.length) {
      checkManifest(input, tool, /* expected= */ 20, digest, arena);
      checkManifest(input, library, /* expected= */ 84, digest, arena);
      hashSha256Range(input, library.start, library.length, digest, arena);
      requireDigest(input, /* start= */ 52, digest);

      i = 0;
      while (i < DIGEST) limit DIGEST {
        setByte(identities, DIGEST + i, digest[i]);
        i += 1;
      }
    }

    drop(digest);
    drop(arena);
  }

  /// Only the graph parser needs an exact-length owner. Its output stores
  /// host coordinates, so both package graphs may share this scratch budget.
  public CompilerInputPlan openFramedPackage(
    borrow byteview input,
    PackageWindow window,
    borrow mut words names,
    borrow mut words sizes,
    borrow mut words identities,
    borrow mut words targets,
    borrow mut words starts,
    borrow mut words lengths,
    borrow mut words first,
    borrow mut words counts,
    borrow mut words ranks,
    borrow mut words order,
    borrow mut words executable
  ) {
    region arena = new region(/* bytes= */ MAX_MANIFEST_BYTES, /* allocations= */ 1);
    bytes graph = allocateBytes(arena, window.graphLength);
    long i = 0;
    while (i < window.graphLength) limit MAX_MANIFEST_BYTES {
      setByte(graph, i, input[window.graphStart + i]);
      i += 1;
    }

    CompilerInputResult result = openPackageWindow(
      window,
      names,
      sizes,
      input,
      graph,
      identities,
      targets,
      starts,
      lengths,
      first,
      counts,
      ranks,
      order,
      executable
    );
    drop(graph);
    drop(arena);

    CountedClosurePlan empty = new CountedClosurePlan(0, 0, 0, -1);
    PackageRelease absent = new PackageRelease(0, 0, 0, 0);
    CompilerInputPlan plan = new CompilerInputPlan(empty, 0, -1, -1, absent);
    match (result) {
      case CompilerInputResult.Value(CompilerInputPlan checked) {
        plan = checked;
      }
      case CompilerInputResult.Error(long offset) {
        assert(offset < 0);
      }
    }

    assert(-1 < plan.compilerTarget);
    return plan;
  }
}
