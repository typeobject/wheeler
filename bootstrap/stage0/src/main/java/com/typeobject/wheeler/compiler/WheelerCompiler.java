package com.typeobject.wheeler.compiler;

import com.typeobject.wheeler.compiler.ClassicalLowerer.ClassicalContent;
import com.typeobject.wheeler.compiler.SourceModel.SourceProgram;
import com.typeobject.wheeler.core.bytecode.BytecodeException;
import com.typeobject.wheeler.core.bytecode.BytecodeVerifier;
import com.typeobject.wheeler.core.bytecode.BytecodeWriter;
import com.typeobject.wheeler.core.bytecode.Program;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/** Compiler for Wheeler's executable source profile. */
public final class WheelerCompiler {
  /** Physical register assignment for classical programs. */
  public enum FrameLayout { SOURCE_ORDER, PACKED }

  private final FrameLayout frameLayout;

  public WheelerCompiler() {
    this(FrameLayout.SOURCE_ORDER);
  }

  public WheelerCompiler(FrameLayout frameLayout) {
    this.frameLayout = java.util.Objects.requireNonNull(frameLayout);
  }

  /** One source-declared test and the verified artifact that enters only that test. */
  public record TestCase(
      String name,
      List<String> tags,
      long maxSteps,
      int maxHistory,
      FixtureFunctions fixtures,
      Program program) {
    public TestCase {
      tags = List.copyOf(tags);
      if (name == null || name.isBlank() || fixtures == null || program == null) {
        throw new IllegalArgumentException("Test case requires a name and program");
      }
    }
  }

  /** Resolved lifecycle fixture functions in the selected test artifact. */
  public record FixtureFunctions(
      int suiteAcquire, int caseAcquire, int caseRelease, int suiteRelease) {
    public static final FixtureFunctions NONE = new FixtureFunctions(-1, -1, -1, -1);

    public boolean present() {
      return suiteAcquire >= 0;
    }
  }

  public Program compile(String source) {
    SourceProgram parsed = new SourceParser().parse(source);
    if (parsed.moduleName() != null || !parsed.imports().isEmpty()) {
      throw new CompilerException(1, "module source requires compileModules");
    }
    return compileParsed(parsed);
  }

  /** Discovers and independently compiles bounded classical test cases. */
  public List<TestCase> compileTests(String source) {
    SourceProgram parsed = new SourceParser().parse(source, false);
    if (parsed.moduleName() != null || !parsed.imports().isEmpty()) {
      throw new CompilerException(1, "module tests require compilePackageTests");
    }
    return parsed.functions().stream()
        .filter(SourceModel.Function::test)
        .sorted(java.util.Comparator.comparing(SourceModel.Function::name))
        .flatMap(function -> java.util.stream.IntStream.range(0, testRows(function).size())
            .mapToObj(index -> {
              Program program = compileParsed(withTestEntry(
                  parsed, function, testRows(function).get(index)));
              return new TestCase(
                  testCaseName(function, index),
                  function.testTags(),
                  function.testLimits().maxSteps(),
                  function.testLimits().maxHistory(),
                  fixtureFunctions(program, function.testFixtures(), ""),
                  program);
            }))
        .toList();
  }

  public Program compileModules(Map<String, String> sources, String rootModule) {
    requireModuleInputs(sources, rootModule);
    Map<String, String> ordered = new TreeMap<>();
    long totalBytes = 0;
    for (Map.Entry<String, String> entry : sources.entrySet()) {
      String name = entry.getKey();
      String source = entry.getValue();
      if (name == null || source == null
          || !name.matches("[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)*")) {
        throw new CompilerException(1, "invalid module name or source");
      }
      totalBytes = checkedModuleBytes(totalBytes, source);
      ordered.put(name, source);
    }
    return compileLinkedModules(SourceModuleSetParser.parse(ordered), rootModule);
  }

  public Program compileModuleFiles(Map<String, String> sources, String rootModule) {
    return compileLinkedModules(parseModuleFiles(sources, rootModule), rootModule);
  }

  /** Compiles a source-only package library with one inert synthetic artifact entry. */
  public Program compileLibraryModuleFiles(Map<String, String> sources, String rootModule) {
    return compileLibraryModules(parseModuleFiles(sources, rootModule), rootModule);
  }

  /**
   * Rejects imports from packages outside the caller's direct dependency set.
   *
   * <p>The linker still receives a transitive source closure because a directly imported module
   * may itself need its own dependencies. Visibility is checked before that closure is traversed.
   */
  public void validateDirectPackageImports(
      Map<String, String> packageSources, Map<String, String> directDependencySources) {
    Map<String, String> ownModules = moduleFileSources(packageSources);
    Set<String> visible = new HashSet<>(ownModules.keySet());
    visible.addAll(moduleFileSources(directDependencySources).keySet());
    for (Map.Entry<String, String> entry : ownModules.entrySet()) {
      for (String imported : SourceModuleHeaderParser.parseSource(entry.getValue()).imports()) {
        if (!visible.contains(imported)) {
          throw new CompilerException(
              1,
              "module " + entry.getKey()
                  + " imports an undeclared package dependency module: " + imported);
        }
      }
    }
  }

  /** Links one exact package target against only its reachable locked library modules. */
  public Program compilePackageModuleFiles(
      Map<String, String> rootSources,
      Map<String, String> dependencySources,
      String rootModule) {
    return compileLinkedModules(
        parsePackageModuleFiles(rootSources, dependencySources, rootModule), rootModule);
  }

  /** Discovers root-module tests and compiles one exact linked artifact per declaration. */
  public List<TestCase> compilePackageTests(
      Map<String, String> rootSources,
      Map<String, String> dependencySources,
      String rootModule) {
    Map<String, SourceProgram> parsed =
        parsePackageModuleFiles(rootSources, dependencySources, rootModule);
    new SourceModuleLinker().validateTests(parsed, rootModule);
    SourceProgram root = parsed.get(rootModule);
    return root.functions().stream()
        .filter(SourceModel.Function::test)
        .sorted(java.util.Comparator.comparing(SourceModel.Function::name))
        .flatMap(function -> java.util.stream.IntStream.range(0, testRows(function).size())
            .mapToObj(index -> {
              Map<String, SourceProgram> selected = new TreeMap<>(parsed);
              selected.put(rootModule, withTestEntry(
                  root, function, testRows(function).get(index)));
              Program program = compileLinkedModules(selected, rootModule);
              return new TestCase(
                  rootModule + "::" + testCaseName(function, index),
                  function.testTags(),
                  function.testLimits().maxSteps(),
                  function.testLimits().maxHistory(),
                  fixtureFunctions(program, function.testFixtures(), rootModule + "::"),
                  program);
            }))
        .toList();
  }

  /** Links one exact package library against only its reachable locked library modules. */
  public Program compilePackageLibraryModuleFiles(
      Map<String, String> rootSources,
      Map<String, String> dependencySources,
      String rootModule) {
    return compileLibraryModules(
        parsePackageModuleFiles(rootSources, dependencySources, rootModule), rootModule);
  }

  private Program compileLibraryModules(
      Map<String, SourceProgram> parsed, String rootModule) {
    SourceProgram library = new SourceModuleLinker().linkLibrary(parsed, rootModule);
    List<SourceModel.Function> functions = new java.util.ArrayList<>(library.functions());
    functions.add(new SourceModel.Function(
        "$library",
        false,
        true,
        false,
        false,
        false,
        List.of(),
        List.of(),
        List.of(),
        SourceTestLimits.defaults(),
        SourceModel.TestFixtures.NONE,
        "void",
        List.of(new SourceModel.Statement("halt", List.of(), 1)),
        1));
    return compileParsed(new SourceProgram(
        library.moduleName(),
        library.imports(),
        library.name(),
        library.kind(),
        library.states(),
        library.constants(),
        library.records(),
        library.variants(),
        library.arrays(),
        library.slices(),
        library.proofs(),
        functions,
        library.quantumRegisters(),
        library.circuits()));
  }

  public byte[] compileModulesToBytecode(Map<String, String> sources, String rootModule) {
    return new BytecodeWriter().write(compileModules(sources, rootModule));
  }

  private static Map<String, SourceProgram> parseModuleFiles(
      Map<String, String> sources, String rootModule) {
    requireModuleInputs(sources, rootModule);
    return SourceModuleSetParser.parse(moduleFileSources(sources));
  }

  private static Map<String, SourceProgram> parsePackageModuleFiles(
      Map<String, String> rootSources,
      Map<String, String> dependencySources,
      String rootModule) {
    return SourceModuleSetParser.parse(selectPackageModules(rootSources, dependencySources, rootModule));
  }

  /** Selects the original text of each reachable module for linking and bootstrap comparison. */
  public static Map<String, String> selectPackageModules(
      Map<String, String> rootSources,
      Map<String, String> dependencySources,
      String rootModule) {
    requireModuleInputs(rootSources, rootModule);
    Map<String, String> roots = moduleFileSources(rootSources);
    Map<String, String> candidates = new TreeMap<>(moduleFileSources(dependencySources));
    roots.forEach((name, source) -> {
      if (candidates.putIfAbsent(name, source) != null) {
        throw new CompilerException(1, "root module shadows locked dependency module: " + name);
      }
    });
    if (candidates.size() > 65_535) {
      throw new CompilerException(1, "package module candidate set exceeds 65,535 sources");
    }
    long totalBytes = 0;
    for (String source : candidates.values()) {
      totalBytes = checkedModuleBytes(totalBytes, source);
    }
    Map<String, String> selected = new TreeMap<>();
    collectReachableModule(rootModule, candidates, selected, new HashSet<>());
    if (!selected.keySet().containsAll(roots.keySet())) {
      Set<String> unused = new java.util.TreeSet<>(roots.keySet());
      unused.removeAll(selected.keySet());
      throw new CompilerException(
          1, "package target contains unreachable source modules: " + String.join(", ", unused));
    }
    if (selected.size() > SourceModuleLinker.MAX_MODULES) {
      throw new CompilerException(1, "reachable module set exceeds the 1,024-module limit");
    }

    return java.util.Collections.unmodifiableMap(selected);
  }

  private static Map<String, String> moduleFileSources(Map<String, String> sources) {
    if (sources == null || sources.size() > 65_535) {
      throw new CompilerException(1, "invalid package module candidate set");
    }
    Map<String, String> ordered = new TreeMap<>();
    for (Map.Entry<String, String> entry : sources.entrySet()) {
      if (entry.getKey() == null || entry.getKey().isBlank()
          || entry.getKey().length() > 4_096 || entry.getKey().indexOf('\0') >= 0
          || entry.getValue() == null) {
        throw new CompilerException(1, "invalid module path or source");
      }
      ordered.put(entry.getKey(), entry.getValue());
    }
    Map<String, String> moduleSources = new TreeMap<>();
    long totalBytes = 0;
    for (Map.Entry<String, String> entry : ordered.entrySet()) {
      totalBytes = checkedModuleBytes(totalBytes, entry.getValue());
      String moduleName = SourceModuleHeaderParser.parseSource(entry.getValue()).moduleName();
      if (moduleName == null || moduleSources.putIfAbsent(moduleName, entry.getValue()) != null) {
        throw new CompilerException(
            1, "module files require unique module declarations: " + entry.getKey());
      }
    }
    return Map.copyOf(moduleSources);
  }

  private static void collectReachableModule(
      String name,
      Map<String, String> candidates,
      Map<String, String> selected,
      Set<String> active) {
    if (selected.containsKey(name)) {
      return;
    }
    String source = candidates.get(name);
    if (source == null) {
      throw new CompilerException(1, "imported package module is missing: " + name);
    }
    if (!active.add(name)) {
      throw new CompilerException(1, "package module import cycle includes " + name);
    }
    for (String dependency : SourceModuleHeaderParser.parseSource(source).imports()) {
      collectReachableModule(dependency, candidates, selected, active);
    }
    active.remove(name);
    selected.put(name, source);
  }

  private static void requireModuleInputs(Map<String, String> sources, String rootModule) {
    if (sources == null || rootModule == null || sources.isEmpty()
        || sources.size() > SourceModuleLinker.MAX_MODULES) {
      throw new CompilerException(1, "invalid source module set");
    }
  }

  private static long checkedModuleBytes(long total, String source) {
    long result = Math.addExact(total, source.getBytes(StandardCharsets.UTF_8).length);
    if (result > SourceLexer.MAX_SOURCE_BYTES) {
      throw new CompilerException(1, "module sources exceed the 64 MiB input limit");
    }
    return result;
  }

  private Program compileLinkedModules(
      Map<String, SourceProgram> parsed, String rootModule) {
    return compileParsed(new SourceModuleLinker().link(parsed, rootModule));
  }

  private static SourceProgram withTestEntry(
      SourceProgram source, SourceModel.Function selected, List<String> arguments) {
    List<SourceModel.Function> functions = new java.util.ArrayList<>();
    source.functions().stream()
        .map(function -> new SourceModel.Function(
            function.name(),
            function.exported(),
            false,
            function == selected ? false : function.test(),
            function.reversible(),
            function.coherent(),
            function.parameters(),
            function.testCases(),
            function.testTags(),
            function.testLimits(),
            function.testFixtures(),
            function.returnType(),
            withoutEntryHalt(function),
            function.line()))
        .forEach(functions::add);
    functions.add(testEntry(selected, arguments));
    return new SourceProgram(
        source.moduleName(), source.imports(), source.name(), source.kind(),
        source.states(), source.constants(), source.records(), source.variants(),
        source.arrays(), source.slices(), source.proofs(), functions,
        source.quantumRegisters(), source.circuits());
  }

  private static FixtureFunctions fixtureFunctions(
      Program program, SourceModel.TestFixtures fixtures, String prefix) {
    if (!fixtures.present()) {
      return FixtureFunctions.NONE;
    }
    return new FixtureFunctions(
        fixtureFunction(program, prefix + fixtures.suiteAcquire()),
        fixtureFunction(program, prefix + fixtures.caseAcquire()),
        fixtureFunction(program, prefix + fixtures.caseRelease()),
        fixtureFunction(program, prefix + fixtures.suiteRelease()));
  }

  private static int fixtureFunction(Program program, String name) {
    return program.functions().stream()
        .filter(function -> function.name().equals(name))
        .findFirst()
        .map(function -> {
          if (function.parameterCount() != 0 || function.returnsValue()) {
            throw new CompilerException(1,
                "fixture function must have no parameters and return void: " + name);
          }
          return function.id();
        })
        .orElseThrow(() -> new CompilerException(1, "fixture function is missing: " + name));
  }

  private static List<List<String>> testRows(SourceModel.Function function) {
    return function.testCases().isEmpty() ? List.of(List.of()) : function.testCases();
  }

  private static String testCaseName(SourceModel.Function function, int index) {
    return function.testCases().isEmpty()
        ? function.name() : function.name() + "[" + index + "]";
  }

  private static SourceModel.Function testEntry(
      SourceModel.Function selected, List<String> arguments) {
    List<SourceModel.Statement> statements = new java.util.ArrayList<>();
    List<String> call = new java.util.ArrayList<>();
    call.add(selected.name());
    for (int index = 0; index < arguments.size(); index++) {
      String local = "$case" + index;
      String type = selected.parameters().get(index).type();
      String value = arguments.get(index);
      statements.add(new SourceModel.Statement(
          type.equals("boolean") ? "local_boolean" : "local_const",
          List.of(local, type.equals("boolean") ? (value.equals("true") ? "1" : "0") : value),
          selected.line()));
      call.add(local);
    }
    statements.add(new SourceModel.Statement("call_void", call, selected.line()));
    statements.add(new SourceModel.Statement("halt", List.of(), selected.line()));
    return new SourceModel.Function(
        "$test", false, true, false, false, false, List.of(), List.of(), List.of(),
        selected.testLimits(), SourceModel.TestFixtures.NONE, "void",
        statements, selected.line());
  }

  private static List<SourceModel.Statement> withoutEntryHalt(
      SourceModel.Function function) {
    if (!function.entry()) {
      return function.statements();
    }
    return function.statements().subList(0, function.statements().size() - 1);
  }

  private Program compileParsed(SourceProgram parsed) {
    parsed = withoutInactiveTests(parsed);
    boolean classical = parsed.kind().equals("classical");
    if (classical && (!parsed.quantumRegisters().isEmpty() || !parsed.circuits().isEmpty())) {
      throw new CompilerException(1, "classical programs cannot declare qregs or circuits");
    }
    ClassicalContent classicalContent = new ClassicalLowerer().lower(parsed, classical);
    Program program = classical
        ? Program.classical(
            parsed.name(),
            classicalContent.entryId(),
            classicalContent.globals(),
            classicalContent.recordTypes(),
            classicalContent.variantTypes(),
            classicalContent.arrayTypes(),
            classicalContent.sliceTypes(),
            classicalContent.functions(),
            classicalContent.proofs())
        : new QuantumLowerer().lower(parsed, classicalContent);
    try {
      // Invalid reads and ownership errors must fail before slot sharing
      // can remove an instruction. Check the final layout independently.
      BytecodeVerifier.verify(program);
      if (frameLayout == FrameLayout.PACKED) {
        if (!classical) {
          throw new CompilerException(1, "packed frames require a classical program");
        }

        program = Program.classical(
            program.name(), program.entryFunctionId(), program.globals(), program.recordTypes(),
            program.variantTypes(), program.arrayTypes(), program.sliceTypes(),
            program.functions().stream().map(PackedFrame::layout).toList(),
            program.proofCertificates());
        BytecodeVerifier.verify(program);
      }
    } catch (BytecodeException exception) {
      for (SourceModel.ProofDeclaration proof : parsed.proofs()) {
        if (exception.getMessage().startsWith("Proof " + proof.name() + " failed:")) {
          throw new CompilerException(proof.line(), exception.getMessage());
        }
      }
      for (SourceModel.Function function : parsed.functions()) {
        if (exception.getMessage().startsWith(function.name() + "[")) {
          throw new CompilerException(function.line(), exception.getMessage());
        }
      }
      throw exception;
    }
    return program;
  }

  private static SourceProgram withoutInactiveTests(SourceProgram source) {
    List<SourceModel.Function> functions = source.functions().stream()
        .filter(function -> !function.test() || function.entry())
        .toList();
    if (functions.size() == source.functions().size()) {
      return source;
    }
    return new SourceProgram(
        source.moduleName(), source.imports(), source.name(), source.kind(),
        source.states(), source.constants(), source.records(), source.variants(),
        source.arrays(), source.slices(), source.proofs(), functions,
        source.quantumRegisters(), source.circuits());
  }

  public Program compile(Path source) throws IOException {
    checkSourceSize(source);
    return compile(Files.readString(source));
  }

  public List<TestCase> compileTests(Path source) throws IOException {
    checkSourceSize(source);
    return compileTests(Files.readString(source));
  }

  private static void checkSourceSize(Path source) throws IOException {
    if (Files.size(source) > SourceLexer.MAX_SOURCE_BYTES) {
      throw new CompilerException(1, "source exceeds the 64 MiB input limit");
    }
  }

  public byte[] compileToBytecode(String source) {
    return new BytecodeWriter().write(compile(source));
  }

  public byte[] compileToBytecode(Path source) throws IOException {
    return new BytecodeWriter().write(compile(source));
  }
}
