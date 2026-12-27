package com.typeobject.wheeler.packageformat;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.HexFormat;

/** Encodes the two archive and graph pairs read by the Wheeler compiler entry. */
public final class BootstrapCompilerInput {
  private static final int MAX_ARCHIVE = 16 * 1024 * 1024;
  private static final int MAX_GRAPH = 262_144;
  private static final int HEADER = 5 * Integer.BYTES + 3 * 32;

  private BootstrapCompilerInput() {}

  public static byte[] locked(PackageLock lock, byte[] tool, byte[] graph, byte[] library,
      byte[] imports, boolean packed) {
    if (lock.entries().size() != 1 || !lock.entries().getFirst().dependencies().isEmpty()) {
      throw new IllegalArgumentException("Expected one leaf package in the compiler lock");
    }

    // Check lengths before summing them. Bit 31 belongs to the tool layout.
    // The first word stays all ones for either layout of a locked package.
    checkLengths(tool.length, graph.length);
    checkLengths(library.length, imports.length);
    int length = packed ? tool.length | Integer.MIN_VALUE : tool.length;

    // Expected identities must come from the lock. Computing them from the
    // payload would let a changed library authorize its own replacement.
    var selected = lock.entries().getFirst();
    var hex = HexFormat.of();
    return ByteBuffer.allocate(HEADER + tool.length + graph.length + library.length + imports.length)
        .order(ByteOrder.LITTLE_ENDIAN)
        .putInt(-1).putInt(length).putInt(graph.length)
        .putInt(library.length).putInt(imports.length)
        .put(hex.parseHex(lock.rootManifestIdentity()))
        .put(hex.parseHex(selected.archiveIdentity()))
        .put(hex.parseHex(selected.manifestIdentity()))
        .put(tool).put(graph).put(library).put(imports).array();
  }

  private static void checkLengths(int archive, int graph) {
    if (archive < 1 || archive > MAX_ARCHIVE || graph < 1 || graph > MAX_GRAPH) {
      throw new IllegalArgumentException("Invalid compiler archive or module graph length");
    }
  }
}
