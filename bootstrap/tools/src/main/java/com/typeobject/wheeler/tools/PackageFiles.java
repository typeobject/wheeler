package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.packageformat.BuildPlan;
import com.typeobject.wheeler.packageformat.PackageArchive;
import com.typeobject.wheeler.packageformat.PackageFormatException;
import com.typeobject.wheeler.packageformat.PackageLock;
import com.typeobject.wheeler.packageformat.PackageManifest;
import com.typeobject.wheeler.packageformat.PackageManifestParser;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.PosixFilePermission;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.stream.Stream;

/** Package inputs and publication without a source compiler or an execution target. */
record PackageFiles(Path root, PackageManifest manifest) {
  static final String MANIFEST_NAME = "wheeler.package.yaml";
  private static final int MAX_EXPANDED_SOURCES = 1_024;

  static PackageFiles load(Path requestedRoot) throws IOException {
    Path root = requestedRoot.toRealPath(LinkOption.NOFOLLOW_LINKS);
    if (!Files.isDirectory(root, LinkOption.NOFOLLOW_LINKS) || Files.isSymbolicLink(root)) {
      throw new IOException("Package root is not a physical directory: " + requestedRoot);
    }

    Path manifestPath = root.resolve(MANIFEST_NAME);
    if (!Files.isRegularFile(manifestPath, LinkOption.NOFOLLOW_LINKS)
        || Files.isSymbolicLink(manifestPath)) {
      throw new IOException("Missing physical " + MANIFEST_NAME + " in " + root);
    }

    byte[] bytes = PhysicalEvidenceFile.readBytes(manifestPath, true, 1024 * 1024, "Manifest");
    PackageManifest manifest = new PackageManifestParser().parse(bytes);
    return new PackageFiles(root, manifest);
  }

  static void requireLockedPackage(
      PackageManifest root, PackageLock.Entry entry, PackageArchive.DecodedPackage decoded) {
    if (!decoded.identity().equals(entry.archiveIdentity())
        || !decoded.manifest().identity().equals(entry.manifestIdentity())
        || !decoded.manifest().name().equals(entry.name())
        || !decoded.manifest().version().equals(entry.version())) {
      throw new PackageFormatException("Locked package identity mismatch for " + entry.name());
    }

    if (!decoded.manifest().profile().equals(root.profile())) {
      throw new PackageFormatException("Dependency profile mismatch for " + entry.name());
    }
  }

  byte[] archive() throws IOException {
    // Targets can share a directory. Read each physical input once so that
    // the tool graph and the WPK always refer to the same copy of a source.
    Map<String, Path> paths = new TreeMap<>();
    for (PackageManifest.Target target : manifest.targets()) {
      paths.putAll(targetPaths(target));
    }

    Map<String, byte[]> entries = new TreeMap<>();
    int remaining = PackageArchive.MAX_ARCHIVE_BYTES;
    for (var file : paths.entrySet()) {
      byte[] bytes = PhysicalEvidenceFile.readBytes(file.getValue(), true, remaining, "Package source");
      entries.put(file.getKey(), bytes);
      remaining -= bytes.length;
    }

    return new PackageArchive().encode(manifest, entries);
  }

  Map<String, byte[]> targetEntries(
      PackageManifest.Target target, boolean enforcePlanLimit) throws IOException {
    Map<String, byte[]> entries = new TreeMap<>();
    for (var file : targetPaths(target).entrySet()) {
      byte[] source = Files.readAllBytes(file.getValue());
      if (enforcePlanLimit && source.length > BuildPlan.ExecutionLimits.DEFAULT.maxInputBytes()) {
        throw new PackageFormatException(
            "Target source exceeds the build input limit: " + file.getKey());
      }
      entries.put(file.getKey(), source);
    }
    return Map.copyOf(entries);
  }

  private Map<String, Path> targetPaths(PackageManifest.Target target) throws IOException {
    Map<String, Path> entries = new TreeMap<>();
    for (String selector : target.sources()) {
      Path selected = sourceSelection(selector);
      if (Files.isRegularFile(selected, LinkOption.NOFOLLOW_LINKS)) {
        addSource(entries, selector, selected);
      } else {
        int before = entries.size();
        try (Stream<Path> paths = Files.walk(selected)) {
          var iterator = paths.iterator();
          while (iterator.hasNext()) {
            Path path = iterator.next();
            if (Files.isSymbolicLink(path)) {
              throw new IOException("Source directory contains a symbolic link: " + selector);
            }
            if (Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)) {
              continue;
            }
            if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS)) {
              throw new IOException("Source directory contains a special file: " + selector);
            }
            if (!path.getFileName().toString().endsWith(".w")) {
              continue;
            }

            String separator = path.getFileSystem().getSeparator();
            String logicalPath = root.relativize(path).toString().replace(separator, "/");
            addSource(entries, logicalPath, path);
          }
        }

        if (entries.size() == before) {
          throw new PackageFormatException(
              "Source directory contains no Wheeler files: " + selector);
        }
      }
    }

    if (!entries.containsKey(target.root())) {
      throw new PackageFormatException("Target source selectors omit root " + target.root());
    }
    return entries;
  }

  private static void addSource(Map<String, Path> entries, String logicalPath, Path path) {
    entries.put(logicalPath, path);
    if (entries.size() > MAX_EXPANDED_SOURCES) {
      throw new PackageFormatException(
          "Target source expansion exceeds " + MAX_EXPANDED_SOURCES + " files");
    }
  }

  Path source(String logicalPath) throws IOException {
    Path source = sourceSelection(logicalPath);
    if (!Files.isRegularFile(source, LinkOption.NOFOLLOW_LINKS)) {
      throw new IOException("Target root is not a physical package file: " + logicalPath);
    }
    return source;
  }

  private Path sourceSelection(String logicalPath) throws IOException {
    Path current = root;
    for (String component : logicalPath.split("/")) {
      current = current.resolve(component);
      if (Files.isSymbolicLink(current)) {
        throw new IOException("Target source crosses a symbolic link: " + logicalPath);
      }
    }

    Path source = current.toRealPath(LinkOption.NOFOLLOW_LINKS);
    if (!source.startsWith(root)
        || Files.isSymbolicLink(source)
        || (!Files.isRegularFile(source, LinkOption.NOFOLLOW_LINKS)
            && !Files.isDirectory(source, LinkOption.NOFOLLOW_LINKS))) {
      throw new IOException("Target source is not a physical package input: " + logicalPath);
    }
    return source;
  }

  static void writeAtomically(
      Path destination, byte[] bytes, boolean executable, boolean replace) throws IOException {
    Path absolute = destination.toAbsolutePath().normalize();
    Path parent = absolute.getParent();
    if (parent == null) {
      throw new IOException("Output has no parent: " + destination);
    }

    Files.createDirectories(parent);
    if (Files.exists(absolute, LinkOption.NOFOLLOW_LINKS)
        && (!Files.isRegularFile(absolute, LinkOption.NOFOLLOW_LINKS)
            || Files.isSymbolicLink(absolute))) {
      throw new IOException("Output must be a physical file or absent: " + destination);
    }

    Path temporary = Files.createTempFile(parent, ".wheeler-", ".tmp");
    try {
      Files.write(temporary, bytes);
      if (executable) {
        setExecutable(temporary);
      }

      // An atomic move may overwrite a destination created after preflight.
      // A new bootstrap artifact must never replace an input or prior stage.
      if (!replace) {
        Files.createLink(absolute, temporary);
        return;
      }

      try {
        Files.move(
            temporary,
            absolute,
            StandardCopyOption.ATOMIC_MOVE,
            StandardCopyOption.REPLACE_EXISTING);
      } catch (java.nio.file.AtomicMoveNotSupportedException exception) {
        Files.move(temporary, absolute, StandardCopyOption.REPLACE_EXISTING);
      }
    } finally {
      Files.deleteIfExists(temporary);
    }
  }

  private static void setExecutable(Path path) throws IOException {
    try {
      Files.setPosixFilePermissions(path, Set.of(
          PosixFilePermission.OWNER_READ,
          PosixFilePermission.OWNER_WRITE,
          PosixFilePermission.OWNER_EXECUTE,
          PosixFilePermission.GROUP_READ,
          PosixFilePermission.GROUP_EXECUTE,
          PosixFilePermission.OTHERS_READ,
          PosixFilePermission.OTHERS_EXECUTE));
    } catch (UnsupportedOperationException exception) {
      if (!path.toFile().setExecutable(true, false)) {
        throw new IOException("Cannot make native image executable: " + path, exception);
      }
    }
  }
}
