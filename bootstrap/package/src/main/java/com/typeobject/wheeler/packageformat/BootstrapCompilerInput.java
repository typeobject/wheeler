package com.typeobject.wheeler.packageformat;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.HexFormat;
import java.util.List;

/** Encodes the source and package frames read by the Wheeler compiler entry. */
public final class BootstrapCompilerInput {
  private static final int MAX_ARCHIVE = 16 * 1024 * 1024;
  private static final int MAX_GRAPH = 262_144;
  private static final int HEADER = 5 * Integer.BYTES + 3 * 32;

  private BootstrapCompilerInput() {}

  /** Keep source bytes separate. The compiler reads the headers and resolves every import. */
  public static byte[] sources(List<byte[]> files, int root) {
    return sourceFrame(-2, files, root);
  }

  /** Library roots must name a module and cannot declare an entry. */
  public static byte[] library(List<byte[]> files, int root) {
    return sourceFrame(-3, files, root);
  }

  /** Ask the seed for module and import ranges without a precomputed graph. */
  public static byte[] headers(List<byte[]> files) {
    if (files.isEmpty() || files.size() > 512) {
      throw new IllegalArgumentException("Invalid module count");
    }

    int size = Integer.BYTES + Short.BYTES;
    for (byte[] file : files) {
      checkSource(file.length);
      size += Short.BYTES + file.length;
    }

    var frame = ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN);
    frame.putInt(-4).putShort((short) files.size());
    files.forEach(file -> frame.putShort((short) file.length).put(file));
    return frame.array();
  }

  private static void checkSource(int length) {
    if (length < 1 || length > 32_768) {
      throw new IllegalArgumentException("Invalid source length");
    }
  }

  private static byte[] sourceFrame(int selector, List<byte[]> files, int root) {
    if (files.isEmpty() || files.size() > 8 || root < 0 || root >= files.size()) {
      throw new IllegalArgumentException("Invalid source count or root");
    }

    int size = Integer.BYTES + 2 + files.size() * Integer.BYTES;
    for (byte[] file : files) {
      checkSource(file.length);
      size += file.length;
    }

    var frame = ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN);
    frame.putInt(selector).put((byte) files.size()).put((byte) root);
    files.forEach(file -> frame.putInt(file.length));
    files.forEach(frame::put);
    return frame.array();
  }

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
