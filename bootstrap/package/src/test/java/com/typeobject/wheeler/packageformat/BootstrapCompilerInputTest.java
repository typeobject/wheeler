package com.typeobject.wheeler.packageformat;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.Test;

/** Checks the lock-owned digests, selector bit and both archive windows. */
final class BootstrapCompilerInputTest {
  private static final byte[] ONE = {1};
  private static final PackageLock LOCK = new PackageLock(PackageLock.SCHEMA_VERSION,
      "11".repeat(32), List.of(new PackageLock.Entry("wheeler.core", "1.0.0", "00".repeat(32),
          "00".repeat(32), "22".repeat(32), "33".repeat(32), List.of())));

  @Test
  void keepsTheRootOrdinalAndAllSourceLengthsAheadOfThePayloads() {
    assertArrayEquals(new byte[] {-2, -1, -1, -1, 2, 1, 1, 0, 0, 0, 2, 0, 0, 0, 1, 2, 3},
        BootstrapCompilerInput.sources(List.of(ONE, new byte[] {2, 3}), 1));
    assertArrayEquals(new byte[] {-3, -1, -1, -1, 2, 1, 1, 0, 0, 0, 2, 0, 0, 0, 1, 2, 3},
        BootstrapCompilerInput.library(List.of(ONE, new byte[] {2, 3}), 1));

    var files = java.util.Collections.nCopies(8, new byte[32_768]);
    assertEquals(6 + 8 * (4 + 32_768), BootstrapCompilerInput.sources(files, 7).length);

    for (int root : new int[] {-1, 8}) {
      assertThrows(IllegalArgumentException.class, () -> BootstrapCompilerInput.sources(files, root));
      assertThrows(IllegalArgumentException.class, () -> BootstrapCompilerInput.library(files, root));
    }
    for (var bad : List.of(List.<byte[]>of(), java.util.Collections.nCopies(9, ONE),
        List.of(new byte[0]), List.of(ONE, new byte[32_769]))) {
      assertThrows(IllegalArgumentException.class, () -> BootstrapCompilerInput.sources(bad, 0));
      assertThrows(IllegalArgumentException.class, () -> BootstrapCompilerInput.library(bad, 0));
    }
  }

  @Test
  void prefixesEachHeaderWindowWithAnUnsignedShort() {
    assertArrayEquals(new byte[] {-4, -1, -1, -1, 2, 0, 1, 0, 1, 2, 0, 2, 3},
        BootstrapCompilerInput.headers(List.of(ONE, new byte[] {2, 3})));
    var frame = BootstrapCompilerInput.headers(java.util.Collections.nCopies(512, new byte[32_768]));
    assertEquals(6 + 512 * 32_770, frame.length);
    assertEquals((byte) 128, frame[7]);

    for (var bad : List.of(List.<byte[]>of(), java.util.Collections.nCopies(513, ONE),
        List.of(new byte[0]), List.of(ONE, new byte[32_769]))) {
      assertThrows(IllegalArgumentException.class, () -> BootstrapCompilerInput.headers(bad));
    }
  }

  @Test
  void encodesBothPairsInOrderAndChangesOnlyTheToolSelector() {
    byte[] ordinary = BootstrapCompilerInput.locked(LOCK, ONE, new byte[] {2},
        new byte[] {3}, new byte[] {4}, false);
    var header = ByteBuffer.wrap(ordinary).order(ByteOrder.LITTLE_ENDIAN);
    assertEquals(-1, header.getInt());
    for (int index = 0; index < 4; index++) {
      assertEquals(1, header.getInt());
    }

    for (int digest = 1; digest <= 3; digest++) {
      for (int offset = 0; offset < 32; offset++) {
        assertEquals(digest * 17, header.get());
      }
    }
    assertArrayEquals(new byte[] {1, 2, 3, 4}, Arrays.copyOfRange(ordinary, 116, ordinary.length));

    ordinary[7] = (byte) 0x80;
    assertArrayEquals(ordinary, BootstrapCompilerInput.locked(LOCK, ONE, new byte[] {2},
        new byte[] {3}, new byte[] {4}, true));
  }

  @Test
  void checksEveryLengthBeforeAllocatingTheFrame() {
    int archive = 16 * 1024 * 1024;
    int graph = 262_144;
    assertEquals(116 + 2 * (archive + graph), BootstrapCompilerInput.locked(LOCK,
        new byte[archive], new byte[graph], new byte[archive], new byte[graph], true).length);

    for (byte[] invalid : List.of(new byte[0], new byte[archive + 1])) {
      assertThrows(IllegalArgumentException.class,
          () -> BootstrapCompilerInput.locked(LOCK, invalid, ONE, ONE, ONE, false));
      assertThrows(IllegalArgumentException.class,
          () -> BootstrapCompilerInput.locked(LOCK, ONE, ONE, invalid, ONE, true));
    }
    for (byte[] invalid : List.of(new byte[0], new byte[graph + 1])) {
      assertThrows(IllegalArgumentException.class,
          () -> BootstrapCompilerInput.locked(LOCK, ONE, invalid, ONE, ONE, false));
      assertThrows(IllegalArgumentException.class,
          () -> BootstrapCompilerInput.locked(LOCK, ONE, ONE, ONE, invalid, true));
    }

    var missing = new PackageLock(PackageLock.SCHEMA_VERSION, LOCK.rootManifestIdentity(), List.of());
    assertThrows(IllegalArgumentException.class,
        () -> BootstrapCompilerInput.locked(missing, ONE, ONE, ONE, ONE, true));
  }
}
