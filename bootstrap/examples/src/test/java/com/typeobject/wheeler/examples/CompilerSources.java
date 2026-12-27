package com.typeobject.wheeler.examples;

import com.typeobject.wheeler.compiler.SourceModuleInspection;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.packageformat.BootstrapModuleManifest;
import com.typeobject.wheeler.packageformat.BootstrapModuleManifest.Module;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;

/** Resolves canonical Wheeler compiler sources without lending the examples a private copy. */
public final class CompilerSources {
  private static final Path PACKAGE = Path.of("../wheeler-compiler");
  private static final Path ROOT = PACKAGE.resolve("src/main/wheeler");
  private static final String SOURCE_PREFIX = "src/main/wheeler/";
  static final Path FIXTURES = Path.of("../wheeler-conformance/src/main/wheeler/compiler");

  private CompilerSources() {}

  private static List<String> minimalPaths() throws IOException {
    return targetPaths("compiler");
  }

  private static List<String> targetPaths(String targetName) throws IOException {
    PackageManifest manifest = new PackageManifestParser().parse(
        Files.readString(PACKAGE.resolve("wheeler.package.yaml")));
    PackageManifest.Target target = manifest.targets().stream()
        .filter(candidate -> candidate.name().equals(targetName))
        .findFirst()
        .orElseThrow(() -> new IOException(
            "Compiler package has no " + targetName + " target"));
    TreeSet<String> paths = new TreeSet<>();
    for (String selector : target.sources()) {
      if (!selector.startsWith(SOURCE_PREFIX)) {
        throw new IOException("Compiler source escapes its canonical root: " + selector);
      }
      String logicalPath = selector.substring(SOURCE_PREFIX.length());
      Path selected = ROOT.resolve(logicalPath);
      if (Files.isRegularFile(selected)) {
        paths.add(logicalPath);
      } else {
        try (var files = Files.walk(selected)) {
          files.filter(Files::isRegularFile)
              .filter(path -> path.getFileName().toString().endsWith(".w"))
              .map(ROOT::relativize)
              .map(Path::toString)
              .forEach(paths::add);
        }
      }
    }
    return List.copyOf(paths);
  }

  /** Returns one canonical compiler source path. */
  static Path path(String logicalPath) {
    return ROOT.resolve(logicalPath);
  }

  /** Reads one canonical compiler source as strict host text. */
  static String read(String logicalPath) throws IOException {
    return Files.readString(path(logicalPath));
  }

  private static List<String> packageTargetPaths(PackageManifest.Target target)
      throws IOException {
    TreeSet<String> paths = new TreeSet<>();
    for (String selector : target.sources()) {
      Path selected = PACKAGE.resolve(selector).normalize();
      if (!selected.startsWith(PACKAGE)) {
        throw new IOException("Compiler package source escapes its root: " + selector);
      }
      if (Files.isRegularFile(selected)) {
        paths.add(selector);
      } else {
        try (var files = Files.walk(selected)) {
          files.filter(Files::isRegularFile)
              .filter(path -> path.getFileName().toString().endsWith(".w"))
              .map(PACKAGE::relativize)
              .map(Path::toString)
              .forEach(paths::add);
        }
      }
    }
    return List.copyOf(paths);
  }

  /** Encodes the complete current compiler package without consulting build output. */
  static byte[] packageArchive() throws Exception {
    PackageManifest manifest = new PackageManifestParser().parse(
        Files.readString(PACKAGE.resolve("wheeler.package.yaml")));
    TreeSet<String> paths = new TreeSet<>();
    for (PackageManifest.Target target : manifest.targets()) {
      paths.addAll(packageTargetPaths(target));
    }

    Map<String, byte[]> sources = new LinkedHashMap<>();
    for (String path : paths) {
      sources.put(path, Files.readAllBytes(PACKAGE.resolve(path)));
    }
    return new PackageArchive().encode(manifest, sources);
  }

  /** Returns sorted module names for the physical compiler tool. */
  static List<String> sortedModuleNames() {
    return sortedModuleNames("compiler");
  }

  static List<String> sortedModuleNames(String target) {
    try {
      List<String> names = new ArrayList<>();
      for (String logicalPath : targetPaths(target)) {
        String source = read(logicalPath);
        names.add(SourceModuleInspection.inspect(
            source.getBytes(StandardCharsets.UTF_8)).name());
      }
      names.sort(String::compareTo);
      return List.copyOf(names);
    } catch (IOException exception) {
      throw new IllegalStateException("Cannot inspect compiler target", exception);
    }
  }

  /** Returns the complete bounded self-hosting compiler module set. */
  static Map<String, String> minimalCompilerModules() throws IOException {
    Map<String, String> modules = new LinkedHashMap<>();
    for (String logicalPath : minimalPaths()) {
      modules.put(logicalPath, read(logicalPath));
    }
    modules.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    return modules;
  }

  /** Returns the compiler module and the compiler and core sources it imports. */
  public static Map<String, String> moduleClosure(String rootModule) throws IOException {
    return moduleClosure(rootModule, List.of());
  }

  // Only graph probes add the conformance sources. The physical compiler
  // and library checks must fail if either one depends on a fixture.
  static Map<String, String> graphClosure(String rootModule) throws IOException {
    return moduleClosure(rootModule, graphFiles());
  }

  static List<Path> graphFiles() throws IOException {
    try (var files = Files.walk(FIXTURES.resolve("graphs"))) {
      return files.filter(p -> p.toString().endsWith(".w")).sorted().toList();
    }
  }

  private static Map<String, String> moduleClosure(String rootModule, List<Path> fixtures)
      throws IOException {
    var paths = new ArrayList<>(fixtures);
    targetPaths("library").forEach(path -> paths.add(ROOT.resolve(path)));

    // A compiler module can reach core through a transitive import. Walk
    // those edges here so fixtures need not guess which readers to add.
    paths.add(CoreSources.path("encoding/Binary.w"));
    paths.add(CoreSources.path("encoding/FixedBinary.w"));
    paths.add(CoreSources.path("crypto/Sha256.w"));

    Map<String, ModuleSource> byName = new LinkedHashMap<>();
    for (Path path : paths) {
      String logicalPath = path.startsWith(ROOT) ? ROOT.relativize(path).toString()
          : path.startsWith(FIXTURES) ? FIXTURES.relativize(path).toString()
          : path.getFileName().toString();
      String source = Files.readString(path);
      SourceModuleInspection.Header header = SourceModuleInspection.inspect(
          source.getBytes(StandardCharsets.UTF_8));
      ModuleSource previous = byName.put(header.name(), new ModuleSource(
          logicalPath, source, header.imports()));
      if (previous != null) {
        throw new IOException("Duplicate compiler module " + header.name());
      }
    }
    if (!byName.containsKey(rootModule)) {
      throw new IOException("Missing compiler module " + rootModule);
    }

    Map<String, String> closure = new LinkedHashMap<>();
    collectModule(rootModule, byName, closure);
    return Map.copyOf(closure);
  }

  private static void collectModule(
      String name,
      Map<String, ModuleSource> byName,
      Map<String, String> closure) throws IOException {
    ModuleSource module = byName.get(name);
    if (module == null) {
      throw new IOException("Missing compiler dependency " + name);
    }
    if (closure.containsKey(module.logicalPath())) {
      return;
    }
    for (String imported : module.imports()) {
      collectModule(imported, byName, closure);
    }
    closure.put(module.logicalPath(), module.source());
  }

  /** Derives the rooted module evidence for the physical bounded compiler closure. */
  static BootstrapModuleManifest bootstrapModuleManifest() throws Exception {
    Map<String, byte[]> sources = new LinkedHashMap<>();
    for (String logicalPath : minimalPaths()) {
      sources.put(SOURCE_PREFIX + logicalPath, Files.readAllBytes(path(logicalPath)));
    }

    return moduleManifest("wheeler.compiler.main", sources);
  }

  /** Derives each package graph from its own physical sources and headers. */
  static BootstrapModuleManifest moduleManifest(String root, Map<String, byte[]> sources)
      throws Exception {
    MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
    Map<String, SourceModuleInspection.Header> headers = new LinkedHashMap<>();
    sources.forEach((path, source) -> headers.put(path, SourceModuleInspection.inspect(source)));

    TreeSet<String> localNames = new TreeSet<>();
    headers.values().forEach(header -> localNames.add(header.name()));
    TreeSet<String> externals = new TreeSet<>();
    List<Module> modules = new ArrayList<>();
    for (String logicalPath : headers.keySet()) {
      SourceModuleInspection.Header header = headers.get(logicalPath);
      header.imports().stream()
          .filter(imported -> !localNames.contains(imported))
          .forEach(externals::add);
      modules.add(new Module(
          header.name(),
          logicalPath,
          HexFormat.of().formatHex(sha256.digest(sources.get(logicalPath))),
          header.imports()));
    }
    modules.sort(Comparator.comparing(Module::name));
    return new BootstrapModuleManifest(
        "bootstrap-1",
        root,
        List.copyOf(externals),
        modules);
  }

  private record ModuleSource(String logicalPath, String source, List<String> imports) {}

  /** Compiles the complete bounded self-hosting compiler fixture. */
  static Program minimalCompilerProgram() throws IOException {
    Map<String, String> sources = minimalCompilerModules();
    CoreSources.addBinaryClosure(sources);
    return new WheelerCompiler().compileModuleFiles(sources, "wheeler.compiler.main");
  }

  /** Returns the importable compiler driver without its executable wrapper. */
  static Map<String, String> compilerDriverModules() throws IOException {
    Map<String, String> modules = minimalCompilerModules();
    modules.remove("MinimalCompiler.w");
    return modules;
  }
}
