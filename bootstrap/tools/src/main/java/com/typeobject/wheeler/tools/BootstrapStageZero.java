package com.typeobject.wheeler.tools;

import com.typeobject.wheeler.compiler.SourceModuleInspection;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.packageformat.BootstrapModuleManifest;
import com.typeobject.wheeler.packageformat.PackageArchive.DecodedPackage;
import com.typeobject.wheeler.tools.BootstrapModuleSources.Header;
import java.io.IOException;
import java.io.PrintStream;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.SortedMap;
import java.util.TreeMap;

/** Only the initial derivation needs the Java source compiler. */
final class BootstrapStageZero {
  private BootstrapStageZero() {}

  static int compile(Path workspace, Path output, PrintStream out) throws IOException {
    var inputs = BootstrapCompilerCommand.Inputs.load(workspace, output);
    byte[] frame = inputs.frame(BootstrapStageZero::headers);
    var sources = TargetSourceSet.strictText(inputs.target(), inputs.tool().entries());

    // The lock admits one direct library and no transitive providers.
    var libraries = new TreeMap<String, String>();
    var core = inputs.library();
    LockedPackageSet.addLibrarySources(core.manifest().name(), core, libraries);

    var compiler = new WheelerCompiler(WheelerCompiler.FrameLayout.PACKED);
    compiler.validateDirectPackageImports(sources, libraries);
    var program = compiler.compilePackageModuleFiles(sources, libraries, inputs.target().module());
    inputs.publish(output, frame, new BytecodeWriter().write(program), out);
    return 0;
  }

  static BootstrapModuleManifest derive(DecodedPackage archive) throws IOException {
    return BootstrapModuleSources.derive(archive, BootstrapModuleSources.compilerTarget(archive),
        BootstrapStageZero::headers);
  }

  static List<Header> headers(SortedMap<String, byte[]> files) throws IOException {
    List<Header> headers = new ArrayList<>();
    for (var file : files.entrySet()) {
      try {
        var header = SourceModuleInspection.inspect(file.getValue());
        headers.add(new Header(header.name(), header.imports()));
      } catch (RuntimeException exception) {
        throw new IOException("Cannot inspect bootstrap module " + file.getKey(), exception);
      }
    }
    return headers;
  }
}
