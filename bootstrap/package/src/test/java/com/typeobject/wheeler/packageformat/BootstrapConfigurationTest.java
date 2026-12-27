package com.typeobject.wheeler.packageformat;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.nio.charset.StandardCharsets;
import org.junit.jupiter.api.Test;

/** Executable bootstrap option and limit schema tests. */
final class BootstrapConfigurationTest {
  @Test
  void compilerOptionsRoundTripCanonically() {
    BootstrapCompilerOptions options = new BootstrapCompilerOptions("bootstrap-1", false);

    assertEquals(options, new BootstrapCompilerOptionsParser().parse(options.canonicalBytes()));
    assertEquals(64, options.identity().length());
  }

  @Test
  void allCompilerLimitsRoundTripCanonically() {
    BootstrapCompilerLimits limits = limits();

    assertEquals(limits, new BootstrapCompilerLimitsParser().parse(limits.canonicalBytes()));
    assertEquals(64, limits.identity().length());
  }

  @Test
  void distinguishesTheHostBudgetFromTheProgramStepClaim() {
    var host = new BootstrapCompilerLimits.HostExecution(4_194_304, 4_000_000_000L);
    var limits = new BootstrapCompilerLimits(32_768, 4_096, 256, 4_096, 16_384,
        131_072, 1, 33_554_432, 1_024, 4_000_000, host);
    var parser = new BootstrapCompilerLimitsParser();
    assertEquals(limits, parser.parse(limits.canonicalBytes()));

    String text = limits.canonicalText();
    for (String invalid : new String[] {
        text.replace("schema: 2", "schema: 1"), text.replace("4194304", "4194305"),
        text.replace("4000000000", "4000000001"), text.replace("4000000000", "04000000000"),
        text.replace("steps: 4000000", "steps: 4000000000"), text.replace("4000000000", "0"),
        text.replace("  output-bytes: 4194304\n", "")}) {
      assertThrows(PackageFormatException.class,
          () -> parser.parse(invalid.getBytes(StandardCharsets.UTF_8)));
    }
  }

  @Test
  void keepsSourceOrderOptionsDistinctFromPackedFrames() {
    var packed = new BootstrapCompilerOptions("bootstrap-1", false, true);
    var parser = new BootstrapCompilerOptionsParser();
    assertEquals(packed, parser.parse(packed.canonicalBytes()));

    String text = packed.canonicalText();
    for (String invalid : new String[] {text.replace("schema: 2", "schema: 1"),
        text.replace("true", "false"), text.replace("  packed-frames: true\n", "")}) {
      assertThrows(PackageFormatException.class,
          () -> parser.parse(invalid.getBytes(StandardCharsets.UTF_8)));
    }
  }

  @Test
  void toolchainProvenanceRoundTripsCanonically() {
    BootstrapToolchain toolchain = new BootstrapToolchain(
        BootstrapToolchain.Kind.RECOVERY_SEED,
        "00".repeat(32),
        "11".repeat(32),
        "22".repeat(32),
        "33".repeat(32));

    assertEquals(toolchain, new BootstrapToolchainParser().parse(toolchain.canonicalBytes()));
    assertEquals(64, toolchain.identity().length());
    String reordered = toolchain.canonicalText().replace(
        "  source: \"" + "00".repeat(32) + "\"\n"
            + "  builder: \"" + "11".repeat(32) + "\"\n",
        "  builder: \"" + "11".repeat(32) + "\"\n"
            + "  source: \"" + "00".repeat(32) + "\"\n");
    assertThrows(PackageFormatException.class, () ->
        new BootstrapToolchainParser().parse(reordered.getBytes(StandardCharsets.UTF_8)));
  }

  @Test
  void unknownOrUnsafeConfigurationFailsClosed() {
    String unknown = new BootstrapCompilerOptions("bootstrap-1", false).canonicalText()
        .replace("  source-maps: false\n", "  source-maps: false\n  surprise: true\n");
    assertThrows(PackageFormatException.class, () ->
        new BootstrapCompilerOptionsParser().parse(unknown.getBytes(StandardCharsets.UTF_8)));
    assertThrows(PackageFormatException.class, () ->
        new BootstrapCompilerLimits(
            0, 1, 1, 1, 1, 1, 1, 1, 1, 1));
    assertThrows(PackageFormatException.class, () ->
        new BootstrapCompilerLimitsParser().parse(
            limits().canonicalText().replace("steps: 10000000", "steps: 01")
                .getBytes(StandardCharsets.UTF_8)));
  }

  private static BootstrapCompilerLimits limits() {
    return new BootstrapCompilerLimits(
        16_777_216,
        100_000,
        256,
        10_000,
        10_000,
        1_000_000,
        1_000,
        268_435_456,
        1_024,
        10_000_000);
  }
}
