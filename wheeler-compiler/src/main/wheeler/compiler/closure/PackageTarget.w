//! Binds one canonical package target to the root of its module graph.

module wheeler.compiler.closure.package_target;

import wheeler.compiler.closure.archive_sources;
import wheeler.compiler.closure.module_manifest;
import wheeler.compiler.packages.canonical;
import wheeler.compiler.packages.manifest;
import wheeler.compiler.packages.manifest_kinds;
import wheeler.lexer.scanner;

classical class CompilerPackageTarget {
  private const long MAX_CAPABILITIES = 512;
  private const long MAX_DEPENDENCIES = 512;
  private const long MAX_PACKAGE_MANIFEST_BYTES = 262144;
  private const long MAX_PACKAGE_SOURCES = 8192;
  private const long MAX_PACKAGE_TARGETS = 512;
  private const long MAX_PACKAGE_TOKENS = 131072;
  private const long PACKAGE_PARSE_ARENA_BYTES = 4000000;

  /// The tool names the required release. The library names its own release.
  /// All four ranges address the original host loan after the parser exits.
  public record PackageRelease(long name, long nameLength, long version, long versionLength) {}

  /// A nonnegative target identifies a complete selection.
  public variant PackageSelection {
    case Value(long target, PackageRelease release);
    case Error(long offset);
  }

  private boolean compilerName(borrow utf8 source, long start, long length) {
    if (length != 8) {
      return false;
    }

    if (utf8Scalar(source, start) != 99) {
      return false;
    }

    if (utf8Scalar(source, start + 1) != 111) {
      return false;
    }

    if (utf8Scalar(source, start + 2) != 109) {
      return false;
    }

    if (utf8Scalar(source, start + 3) != 112) {
      return false;
    }

    if (utf8Scalar(source, start + 4) != 105) {
      return false;
    }

    if (utf8Scalar(source, start + 5) != 108) {
      return false;
    }

    if (utf8Scalar(source, start + 6) != 101) {
      return false;
    }

    return utf8Scalar(source, start + 7) == 114;
  }

  private boolean sameRange(
    borrow utf8 manifest,
    long start,
    long length,
    borrow byteview graph,
    long other,
    long size
  ) {
    if (length != size) {
      return false;
    }

    long cursor = 0;
    while (cursor < length) limit 4096 {
      if (utf8Scalar(manifest, start + cursor) != graph[other + cursor]) {
        return false;
      }

      cursor += 1;
    }

    return true;
  }

  private long selectTarget(
    boolean library,
    borrow utf8 manifest,
    long count,
    borrow mut words rows,
    borrow byteview graph,
    long root,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths
  ) {
    long selected = -1;
    long target = 0;
    while (target < count) limit MAX_PACKAGE_TARGETS {
      long base = target * TARGET_ROW_WIDTH;
      target += 1;
      if (rows[base + TARGET_TEST] != 0) {
        continue;
      }

      if (library) {
        if (rows[base + TARGET_KIND] != PACKAGE_TARGET_LIBRARY) {
          continue;
        }
      } else {
        if (rows[base + TARGET_KIND] != PACKAGE_TARGET_TOOL) {
          continue;
        }

        if (
          compilerName(
            manifest,
            rows[base + TARGET_NAME_START],
            rows[base + TARGET_NAME_LENGTH]
          ) == false
        ) {
          continue;
        }
      }

      // Choose the unique target before comparing its root. A mismatched
      // module or path cannot turn a second library into an unused peer.
      if (-1 < selected) {
        return -1;
      }

      selected = target - 1;
      if (
        sameRange(
          manifest,
          rows[base + TARGET_MODULE_START],
          rows[base + TARGET_MODULE_LENGTH],
          graph,
          moduleStarts[root],
          moduleLengths[root]
        ) == false
      ) {
        return -1;
      }

      if (
        sameRange(
          manifest,
          rows[base + TARGET_ROOT_START],
          rows[base + TARGET_ROOT_LENGTH],
          graph,
          sourceStarts[root],
          sourceLengths[root]
        ) == false
      ) {
        return -1;
      }
    }

    return selected;
  }

  // A module manifest can name other entries of the same WPK. Check the
  // selector boundary so a test or a similarly named directory cannot
  // contribute a dependency under the library's package identity.
  private boolean covers(
    borrow utf8 manifest,
    borrow mut words selectors,
    long first,
    long count,
    borrow byteview graph,
    long path,
    long length
  ) {
    long row = first;
    while (row < first + count) limit 1024 {
      long start = selectors[row * SOURCE_ROW_WIDTH];
      long size = selectors[row * SOURCE_ROW_WIDTH + 1];
      row += 1;
      if (length < size) {
        continue;
      }

      if (length != size) {
        if (graph[path + size] != 47) {
          continue;
        }
      }

      if (sameRange(manifest, start, size, graph, path, size)) {
        return true;
      }
    }

    return false;
  }

  // The graph has unique paths. Once every graph path matches a selected
  // WPK entry, equal counts rule out an omitted source in that directory.
  private long selectedSources(
    borrow utf8 manifest,
    borrow mut words selectors,
    long first,
    long count,
    borrow byteview archive,
    long entryCount,
    borrow mut words paths,
    borrow mut words sizes
  ) {
    long selected = 0;
    long entry = 0;
    while (entry < entryCount) limit 1024 {
      long start = paths[entry];
      long length = sizes[entry];
      entry += 1;
      if (length < 3) {
        continue;
      }

      if (archive[start + length - 2] != 46) {
        continue;
      }

      if (archive[start + length - 1] != 119) {
        continue;
      }

      if (covers(manifest, selectors, first, count, archive, start, length)) {
        selected += 1;
      }
    }

    return selected;
  }

  private PackageSelection bindRelease(
    boolean library,
    borrow utf8 manifest,
    long base,
    ManifestModel model,
    borrow mut words dependencies,
    long target
  ) {
    if (library) {
      if (model.dependencyCount != 0) {
        return new PackageSelection.Error(base);
      }

      PackageRelease provided = new PackageRelease(
        base + model.name.start,
        model.name.length,
        base + model.version.start,
        model.version.length
      );
      return new PackageSelection.Value(target, provided);
    }

    // An empty coordinate leaves local graphs and metadata inspection
    // available. The external join requires one exact normal dependency.
    PackageRelease required = new PackageRelease(0, 0, 0, 0);
    if (model.dependencyCount == 1) {
      if (dependencies[0] == 1) {
        long version = dependencies[3];
        if (utf8Scalar(manifest, version) == 61) {
          required = new PackageRelease(
            base + dependencies[1],
            dependencies[2],
            base + version + 1,
            dependencies[4] - 1
          );
        }
      }
    }

    return new PackageSelection.Value(target, required);
  }

  private PackageSelection select(
    boolean library,
    borrow utf8 manifest,
    long base,
    ManifestModel model,
    borrow mut words targets,
    borrow mut words selectors,
    borrow mut words dependencies,
    borrow byteview archive,
    long entryCount,
    borrow mut words paths,
    borrow mut words sizes,
    borrow byteview graph,
    BootstrapModuleManifestPlan plan,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths
  ) {
    QuotedRange profile = model.profile;
    if (bufferLength(graph) - MODULE_PROFILE_START < profile.length + 1) {
      return new PackageSelection.Error(base);
    }

    if (graph[MODULE_PROFILE_START + profile.length] != 34) {
      return new PackageSelection.Error(base);
    }

    if (
      sameRange(
        manifest,
        profile.start,
        profile.length,
        graph,
        MODULE_PROFILE_START,
        profile.length
      ) == false
    ) {
      return new PackageSelection.Error(base);
    }

    long target = selectTarget(
      library,
      manifest,
      model.targetCount,
      targets,
      graph,
      plan.rootModule,
      moduleStarts,
      moduleLengths,
      sourceStarts,
      sourceLengths
    );
    if (target < 0) {
      return new PackageSelection.Error(base);
    }

    long first = targets[target * TARGET_ROW_WIDTH + TARGET_SOURCE_OFFSET];
    long count = targets[target * TARGET_ROW_WIDTH + TARGET_SOURCE_COUNT];
    long module = 0;
    while (module < plan.moduleCount) limit 512 {
      if (
        covers(
          manifest,
          selectors,
          first,
          count,
          graph,
          sourceStarts[module],
          sourceLengths[module]
        ) == false
      ) {
        return new PackageSelection.Error(base);
      }

      module += 1;

    }

    long selected = selectedSources(
      manifest,
      selectors,
      first,
      count,
      archive,
      entryCount,
      paths,
      sizes
    );
    if (selected != plan.moduleCount) {
      return new PackageSelection.Error(base);
    }

    return bindRelease(library, manifest, base, model, dependencies, target);
  }

  /// Parse the complete WPK manifest before selecting a compiler or library.
  public PackageSelection validatePackageTarget(
    boolean library,
    borrow byteview archive,
    ArchiveSourceIndex index,
    borrow mut words paths,
    borrow mut words sizes,
    borrow byteview graph,
    BootstrapModuleManifestPlan plan,
    borrow mut words moduleStarts,
    borrow mut words moduleLengths,
    borrow mut words sourceStarts,
    borrow mut words sourceLengths
  ) {
    long base = index.manifestStart;
    long length = index.manifestLength;
    if (base < 0) {
      return new PackageSelection.Error(0);
    }

    if (length < 1) {
      return new PackageSelection.Error(base);
    }

    if (MAX_PACKAGE_MANIFEST_BYTES < length) {
      return new PackageSelection.Error(base);
    }

    if (bufferLength(archive) - length < base) {
      return new PackageSelection.Error(base);
    }

    region arena = new region(/* bytes= */ PACKAGE_PARSE_ARENA_BYTES, /* allocations= */ 8);
    bytes copy = allocateBytes(arena, length);
    long cursor = 0;
    while (cursor < length) limit MAX_PACKAGE_MANIFEST_BYTES {
      setByte(copy, cursor, archive[base + cursor]);
      cursor += 1;
    }

    utf8 manifest = freezeUtf8(copy);
    words kinds = allocate(arena, MAX_PACKAGE_TOKENS);
    words starts = allocate(arena, MAX_PACKAGE_TOKENS);
    words lengths = allocate(arena, MAX_PACKAGE_TOKENS);
    words targets = allocate(arena, MAX_PACKAGE_TARGETS * TARGET_ROW_WIDTH);
    words selectors = allocate(arena, MAX_PACKAGE_SOURCES * SOURCE_ROW_WIDTH);
    words dependencies = allocate(arena, MAX_DEPENDENCIES * DEPENDENCY_ROW_WIDTH);
    words capabilities = allocate(arena, MAX_CAPABILITIES * CAPABILITY_ROW_WIDTH);

    PackageSelection result = new PackageSelection.Error(base);
    ScanResult scanned = scan(manifest, kinds, starts, lengths);
    match (scanned) {
      case ScanResult.Value(long count) {
        ManifestResult parsed = parseManifest(
          manifest,
          kinds,
          starts,
          lengths,
          count,
          targets,
          selectors,
          dependencies,
          capabilities
        );
        match (parsed) {
          case ManifestResult.Value(ManifestModel model) {
            if (canonicalPackageManifest(manifest, kinds, starts, lengths, count)) {
              result = select(
                library,
                manifest,
                base,
                model,
                targets,
                selectors,
                dependencies,
                archive,
                index.entryCount,
                paths,
                sizes,
                graph,
                plan,
                moduleStarts,
                moduleLengths,
                sourceStarts,
                sourceLengths
              );
            }
          }
          case ManifestResult.Error(long offset) {
            result = new PackageSelection.Error(base + offset);
          }
        }
      }
      case ScanResult.Error(ScanDiagnostic diagnostic) {
        result = new PackageSelection.Error(base + diagnostic.offset);
      }
    }

    drop(capabilities);
    drop(dependencies);
    drop(selectors);
    drop(targets);
    drop(lengths);
    drop(starts);
    drop(kinds);
    drop(manifest);
    drop(arena);
    return result;
  }
}
