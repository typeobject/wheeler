package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.packageformat.BootstrapModuleManifest;
import com.typeobject.wheeler.packageformat.PackageArchive.DecodedPackage;
import com.typeobject.wheeler.packageformat.PackageManifest;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.SortedMap;

/** Binds the active compiler's headers to exact source paths and bytes. */
final class BootstrapModuleSources {
  private BootstrapModuleSources() {}

  record Header(String name, List<String> imports) {
    Header {
      imports = List.copyOf(imports);
    }
  }

  interface Inspector {
    List<Header> inspect(SortedMap<String, byte[]> files) throws IOException;
  }

  static BootstrapModuleManifest derive(
      DecodedPackage sourcePackage, PackageManifest.Target target, Inspector inspector)
      throws IOException {
    var files = TargetSourceSet.selectedEntries(target, sourcePackage.entries());
    var headers = inspector.inspect(files);
    if (headers.size() != files.size()) {
      throw new IOException("Expected one header per source");
    }

    // Archive order fixes which bytes each header describes. Only the
    // manifest codec sorts the finished rows by declared module name.
    Set<String> names = new HashSet<>();
    Set<String> imports = new HashSet<>();
    List<BootstrapModuleManifest.Module> modules = new ArrayList<>();
    for (var file : files.entrySet()) {
      Header header = headers.get(modules.size());
      if (!names.add(header.name())) {
        throw new IOException("Duplicate compiler module " + header.name());
      }
      if (file.getKey().equals(target.root()) && !header.name().equals(target.module())) {
        throw new IOException("Bootstrap module root differs from target path: " + target.root());
      }

      imports.addAll(header.imports());
      modules.add(new BootstrapModuleManifest.Module(header.name(), file.getKey(),
          PhysicalEvidenceFile.sha256(file.getValue()), header.imports()));
    }

    imports.removeAll(names);
    return new BootstrapModuleManifest(sourcePackage.manifest().profile(), target.module(),
        List.copyOf(imports), modules);
  }

  static void verify(BootstrapModuleManifest actual, BootstrapModuleManifest expected)
      throws IOException {
    if (!actual.root().equals(expected.root())) {
      throw new IOException("Bootstrap module root does not match the compiler target");
    }
    if (actual.modules().size() != expected.modules().size()) {
      throw new IOException("Compiler target module count differs from the manifest");
    }

    // Both graphs sort by name. Report the first differing path, source
    // identity or import list so the caller can replace stale evidence.
    for (int index = 0; index < actual.modules().size(); index++) {
      var source = actual.modules().get(index);
      var module = expected.modules().get(index);
      if (!source.name().equals(module.name()) || !source.source().equals(module.source())) {
        throw new IOException("Bootstrap module is absent or has a different source: " + module.name());
      }
      if (!source.identity().equals(module.identity())) {
        throw new IOException("Bootstrap module source is stale: " + module.source());
      }
      if (!source.imports().equals(module.imports())) {
        throw new IOException("Bootstrap module header differs from manifest: " + module.source());
      }
    }

    if (!actual.externals().equals(expected.externals())) {
      throw new IOException("Bootstrap external module set differs from source imports");
    }
  }

  static PackageManifest.Target compilerTarget(DecodedPackage sourcePackage) throws IOException {
    PackageManifest.Target target = sourcePackage.manifest().targets().stream()
        .filter(candidate -> candidate.kind() == PackageManifest.TargetKind.TOOL && !candidate.test())
        .filter(candidate -> candidate.name().equals("compiler"))
        .findFirst()
        .orElseThrow(() -> new IOException("Compiler package has no compiler tool target"));
    if (!target.modular()) {
      throw new IOException("Compiler tool target is not modular");
    }
    return target;
  }
}
