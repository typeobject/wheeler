package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.assertRejected;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.compile;
import static com.typeobject.wheeler.examples.NativeCompilerBinaryInputExampleTest.serializedCompiler;
import static java.nio.charset.StandardCharsets.UTF_8;
import static org.junit.jupiter.api.Assertions.assertEquals;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.packageformat.BootstrapCompilerInput;
import com.typeobject.wheeler.packageformat.BootstrapModuleManifest;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageLock;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** A locked dependency can contribute functions between two local owners. */
final class NativeCompilerLockedPackagesExampleTest {
  private static final String ROOT = "tool.root";
  private static final String FACADE = "lib.all";
  private static final Map<String, String> LIBRARY = Map.of(
      "src/All.w", """
          module lib.all;
          import lib.math;
          import lib.unused;
          classical class All {}
          """,
      "src/Math.w", """
          module lib.math;
          import lib.value;
          classical class Math {
            public long read() { return lib.value::base(); }
          }
          """,
      "src/Value.w", """
          module lib.value;
          classical class Value { public long base() { return 37; } }
          """,
      "src/Unused.w", """
          module lib.unused;
          classical class Unused { public long other() { return 91; } }
          """);

  private static Map<String, String> tool(String dependency) {
    return Map.of(
        "src/First.w", "module a.first; classical class First { public long one() { return 1; } }",
        "src/Last.w", "module z.last; classical class Last { public long four() { return 4; } }",
        "src/Root.w", """
            module tool.root;
            import a.first;
            import %s;
            import z.last;
            classical class Root {
              state long outcome = 0;
              entry void main() {
                long a = one();
                long b = lib.math::read();
                long c = four();
                outcome += a;
                outcome += b;
                outcome += c;
              }
            }
            """.formatted(dependency));
  }

  private static Map<String, byte[]> bytes(Map<String, String> files) {
    var entries = new LinkedHashMap<String, byte[]>();
    files.forEach((path, text) -> entries.put(path, text.getBytes(UTF_8)));
    return entries;
  }

  private static PackageManifest manifest(boolean library, String version, String selector) {
    String dependencies = library ? "dependencies: []\n" : """
        dependencies:
          - kind: "normal"
            name: "fixture.library"
            version: "=1.0.0"
        """;
    return new PackageManifestParser().parse("""
        schema: 1
        package:
          name: "%s"
          version: "%s"
          profile: "bootstrap-1"
        targets:
          - kind: "%s"
            name: "%s"
            root: "%s"
            module: "%s"
            sources:
              - "%s"
            test: false
        %scapabilities: []
        """.formatted(library ? "fixture.library" : "fixture.tool", version,
            library ? "library" : "tool", library ? "library" : "compiler",
            library ? "src/All.w" : "src/Root.w", library ? FACADE : ROOT, selector, dependencies));
  }

  private static byte[] input(String dependency, String release, String selector) throws Exception {
    return input(tool(dependency), manifest(true, release, selector));
  }

  private static byte[] input(Map<String, String> tool, PackageManifest provided) throws Exception {
    return input(tool, provided, bytes(LIBRARY), CompilerSources.moduleManifest(ROOT, bytes(tool)));
  }

  private static byte[] input(Map<String, String> tool, PackageManifest provided,
      Map<String, byte[]> archived, BootstrapModuleManifest graph) throws Exception {
    var codec = new PackageArchive();
    var root = manifest(false, "1.0.0", "src");
    var files = bytes(tool);
    var entries = bytes(LIBRARY);
    byte[] archive = codec.encode(provided, archived);
    var selected = new PackageLock.Entry(provided.name(), provided.version(), "11".repeat(32),
        "22".repeat(32), codec.identity(archive), provided.identity(), List.of());
    var lock = new PackageLock(PackageLock.SCHEMA_VERSION, root.identity(), List.of(selected));
    return BootstrapCompilerInput.locked(lock, codec.encode(root, files),
        graph.canonicalBytes(), archive,
        CompilerSources.moduleManifest(FACADE, entries).canonicalBytes(), /* packed= */ false);
  }

  @Test
  void linksOnlyTheLibraryClosureAtTheExternalImportRank() throws Exception {
    // Stage 0 receives the original files reachable from the tool. The two
    // package manifests still cover the complete library and its facade.
    var files = new LinkedHashMap<>(tool("lib.math"));
    files.put("lib/Math.w", LIBRARY.get("src/Math.w"));
    files.put("lib/Value.w", LIBRARY.get("src/Value.w"));
    var reference = new WheelerCompiler().compileModuleFiles(files, ROOT);
    var actual = compile(new BytecodeWriter().write(reference), input("lib.math", "1.0.0", "src"), ROOT);
    assertEquals(List.of("a.first::one", "lib.value::base", "lib.math::read", "z.last::four",
        "tool.root::main"), actual.functions().stream().map(f -> f.name()).toList());

    var machine = new VirtualMachine(actual);
    var before = machine.snapshot();
    machine.run();
    assertEquals(42, machine.global("outcome"));
    while (machine.historySize() > 0) {
      machine.rewindOne();
    }

    assertEquals(before, machine.snapshot());
    machine.run();
    assertEquals(42, machine.global("outcome"));
  }

  @Test
  void selectsPackedFramesOnlyFromTheToolLength() throws Exception {
    var files = new LinkedHashMap<>(tool("lib.math"));
    files.put("lib/Math.w", LIBRARY.get("src/Math.w"));
    files.put("lib/Value.w", LIBRARY.get("src/Value.w"));
    var reference = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    byte[] expected = new BytecodeWriter().write(reference.compileModuleFiles(files, ROOT));

    byte[] frame = input("lib.math", "1.0.0", "src");
    frame[7] |= (byte) 0x80;
    var machine = new VirtualMachine(compile(expected, frame, ROOT));
    machine.run();
    assertEquals(42, machine.global("outcome"));

    for (int index : new int[] {11, 15, 19}) {
      byte[] changed = frame.clone();
      changed[index] |= (byte) 0x80;
      assertRejected(serializedCompiler(), changed, expected.length);
    }
  }

  @Test
  void sharesASecondExternalWithATransitiveImport() throws Exception {
    var local = new LinkedHashMap<>(tool("lib.math"));
    local.put("src/Last.w", """
        module z.last;
        import lib.value;
        classical class Last { public long four() { return base(); } }
        """);
    var files = new LinkedHashMap<>(local);
    files.put("lib/Math.w", LIBRARY.get("src/Math.w"));
    files.put("lib/Value.w", LIBRARY.get("src/Value.w"));
    var reference = new WheelerCompiler().compileModuleFiles(files, ROOT);
    var input = input(local, manifest(true, "1.0.0", "src"));
    var program = compile(new BytecodeWriter().write(reference), input, ROOT);
    assertEquals(5, program.functions().size());

    var run = new VirtualMachine(program);
    run.run();
    assertEquals(75, run.global("outcome"));
  }

  @Test
  void rejectsDuplicateOwnersAndExternalNamesWithoutALibraryFrame() throws Exception {
    var compiler = serializedCompiler();
    var local = new LinkedHashMap<>(tool("lib.math"));
    var files = bytes(local);
    var archive = new PackageArchive().encode(manifest(false, "1.0.0", "src"), files);
    var graph = CompilerSources.moduleManifest(ROOT, files);
    assertRejected(compiler, CompilerMachineRunner.frame(archive, graph.canonicalBytes()), 4096);

    // The tool owns a module also reached through the library's import.
    // Looking at only the tool's direct external names would miss the clash.
    local.put("src/Value.w", LIBRARY.get("src/Value.w"));
    local.put("src/Last.w", """
        module z.last;
        import lib.value;
        classical class Last { public long four() { return base(); } }
        """);
    assertRejected(compiler, input(local, manifest(true, "1.0.0", "src")), 4096);
  }

  @Test
  void rejectsASelectedLibraryFileMissingFromTheGraph() throws Exception {
    var archived = bytes(LIBRARY);
    archived.put("src/Omitted.w", "module lib.omitted; classical class Omitted {}".getBytes(UTF_8));
    var tool = tool("lib.math");
    var input = input(tool, manifest(true, "1.0.0", "src"), archived,
        CompilerSources.moduleManifest(ROOT, bytes(tool)));
    assertRejected(serializedCompiler(), input, 4096);
  }

  @Test
  void rejectsAnExternalNameAbsentFromTheSourceImports() throws Exception {
    var tool = tool("lib.math");
    var graph = CompilerSources.moduleManifest(ROOT, bytes(tool));
    var extra = new BootstrapModuleManifest(graph.profile(), ROOT,
        List.of("lib.math", "lib.unused"), graph.modules());
    var input = input(tool, manifest(true, "1.0.0", "src"), bytes(LIBRARY), extra);
    assertRejected(serializedCompiler(), input, 4096);
  }

  @Test
  void rejectsGraphsWithTheWrongPackageProfile() throws Exception {
    var compiler = serializedCompiler();
    byte[] valid = input("lib.math", "1.0.0", "src");
    var header = ByteBuffer.wrap(valid).order(ByteOrder.LITTLE_ENDIAN);
    int toolGraph = 116 + header.getInt(4);
    int libraryGraph = toolGraph + header.getInt(8) + header.getInt(12);
    for (int start : new int[] {toolGraph, libraryGraph}) {
      byte[] changed = valid.clone();
      changed[start + "schema: 1\nprofile: \"bootstrap-".length()] = '2';
      assertRejected(compiler, changed, 4096);
    }
  }

  @Test
  void rejectsWrongLockFieldsTruncatedWindowsAndTrailingBytes() throws Exception {
    var compiler = serializedCompiler();
    byte[] valid = input("lib.math", "1.0.0", "src");
    for (int offset : new int[] {20, 51, 52, 83, 84, 115}) {
      byte[] changed = valid.clone();
      changed[offset] ^= 1;
      assertRejected(compiler, changed, 4096);
    }

    for (int offset : new int[] {4, 8, 12, 16}) {
      byte[] changed = valid.clone();
      ByteBuffer.wrap(changed).order(ByteOrder.LITTLE_ENDIAN).putInt(offset, -1);
      assertRejected(compiler, changed, 4096);
    }

    assertRejected(compiler, Arrays.copyOf(valid, valid.length - 1), 4096);
    assertRejected(compiler, Arrays.copyOf(valid, valid.length + 1), 4096);
  }

  @Test
  void rejectsMissingNamesWrongVersionsAndUnselectedLibrarySources() throws Exception {
    var compiler = serializedCompiler();
    assertRejected(compiler, input("lib.missing", "1.0.0", "src"), 4096);
    assertRejected(compiler, input("lib.math", "1.0.1", "src"), 4096);
    assertRejected(compiler, input("lib.math", "1.0.0", "src/All.w"), 4096);
  }
}
