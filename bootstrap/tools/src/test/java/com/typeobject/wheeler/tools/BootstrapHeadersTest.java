package com.typeobject.wheeler.tools;

import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageFormatException;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifest.Target;
import com.typeobject.wheeler.packageformat.PackageManifest.TargetKind;
import com.typeobject.wheeler.tools.BootstrapModuleSources.Header;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.junit.jupiter.api.Test;

/** Check the host's decoding separately from the compiler that emits the ranges. */
final class BootstrapHeadersTest {
  private static final Target TOOL = new Target(TargetKind.TOOL, "compiler", "A.w", "p.z",
      List.of("Z.w", "A.w"));
  private static final String ROOT = "//! π\nmodule p.z; import p.a; import q.b; classical class Z {}";
  private static final String LEAF = "module p.a; classical class A {}";
  private static final byte[] ROWS = {2, 14, 0, 3, 0, 26, 0, 3, 0, 38, 0, 3, 0, 0, 7, 0, 3, 0};

  private static PackageArchive.DecodedPackage archive(String root, String leaf) {
    var manifest = new PackageManifest("wheeler.compiler", "1.0.0", "bootstrap-1", List.of(TOOL),
        List.of(), List.of());
    var codec = new PackageArchive();
    return codec.decode(codec.encode(manifest,
        Map.of("Z.w", leaf.getBytes(UTF_8), "A.w", root.getBytes(UTF_8))));
  }

  @Test
  void joinsInPathOrderBeforeSortingByModuleName() throws Exception {
    var source = archive(ROOT, LEAF);
    var graph = BootstrapModuleSources.derive(source, TOOL, files -> BootstrapHeaders.decode(files, ROWS));
    assertArrayEquals(BootstrapStageZero.derive(source).canonicalBytes(), graph.canonicalBytes());
    assertEquals(List.of("q.b"), graph.externals());
    assertEquals("Z.w", graph.modules().getFirst().source());
    assertEquals(PhysicalEvidenceFile.sha256(ROOT.getBytes(UTF_8)), graph.modules().getLast().identity());
  }

  @Test
  void rejectsIncompleteOverlappingAndUnorderedRows() {
    var files = new TreeMap<>(archive(ROOT, LEAF).entries());
    for (int length = 0; length <= ROWS.length + 1; length++) {
      if (length != ROWS.length) {
        byte[] bad = Arrays.copyOf(ROWS, length);
        assertThrows(IOException.class, () -> BootstrapHeaders.decode(files, bad));
      }
    }

    for (int[] field : new int[][] {{0, 65}, {2, 1}, {3, 0}, {4, 1}, {5, 16}, {9, 26}, {16, 32}}) {
      byte[] bad = ROWS.clone();
      bad[field[0]] = (byte) field[1];
      assertThrows(IOException.class, () -> BootstrapHeaders.decode(files, bad));
    }

    for (String second : List.of("p.a", "a.a")) {
      files.put("A.w", ROOT.replace("q.b", second).getBytes(UTF_8));
      assertThrows(IOException.class, () -> BootstrapHeaders.decode(files, ROWS));
    }
  }

  @Test
  void checksTheCompleteGraphEvenForWellFormedRanges() {
    for (String bad : List.of("q..", "q.π")) {
      var invalid = archive(ROOT.replace("q.b", bad), LEAF);
      assertThrows(PackageFormatException.class, () -> BootstrapModuleSources.derive(
          invalid, TOOL, files -> BootstrapHeaders.decode(files, ROWS)));
    }

    var duplicate = archive(ROOT, LEAF.replace("p.a", "p.z"));
    assertThrows(IOException.class, () -> BootstrapModuleSources.derive(duplicate, TOOL,
        files -> BootstrapHeaders.decode(files, ROWS)));
    var unreachable = archive(ROOT, LEAF.replace("p.a", "p.b"));
    assertThrows(PackageFormatException.class, () -> BootstrapModuleSources.derive(unreachable, TOOL,
        files -> BootstrapHeaders.decode(files, ROWS)));
    assertThrows(IOException.class, () -> BootstrapModuleSources.derive(unreachable, TOOL,
        files -> List.of(new Header("p.z", List.of()))));
  }

  @Test
  void readsUnsignedOffsetsAndEnforcesBothEdgeLimits() throws Exception {
    String name = "x".repeat(256);
    var files = new TreeMap<>(Map.of("A.w", (" ".repeat(32_512) + name).getBytes(UTF_8)));
    assertEquals(name, BootstrapHeaders.decode(files, new byte[] {0, 0, 127, 0, 1}).getFirst().name());

    // Keep the overflowing report below the byte cap. Its edge count alone
    // must reject the final import, even with space for several more rows.
    files.clear();
    var report = ByteBuffer.allocate(BootstrapHeaders.REPORT_BYTES).order(ByteOrder.LITTLE_ENDIAN);
    for (int i = 0; i < 48; i++) {
      var source = new StringBuilder("m");
      report.put((byte) 64).putShort((short) 0).putShort((short) 1);
      for (int index = 100; index < 164; index++) {
        report.putShort((short) source.length()).putShort((short) 4);
        source.append('i').append(index);
      }
      files.put("m" + i, source.toString().getBytes(UTF_8));
    }
    assertEquals(48, BootstrapHeaders.decode(files, Arrays.copyOf(report.array(), report.position())).size());

    files.put("z", "za".getBytes(UTF_8));
    report.put(new byte[] {1, 0, 0, 1, 0, 1, 0, 1, 0});
    byte[] overflow = Arrays.copyOf(report.array(), report.position());
    assertThrows(IOException.class, () -> BootstrapHeaders.decode(files, overflow));
  }
}
