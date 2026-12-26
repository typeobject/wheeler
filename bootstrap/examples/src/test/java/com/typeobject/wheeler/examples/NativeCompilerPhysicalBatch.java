package com.typeobject.wheeler.examples;

import static com.typeobject.wheeler.examples.NativeCompilerArchiveClosureProgram.PHYSICAL_CALLABLE_MODULES;
import static com.typeobject.wheeler.examples.NativeCompilerArchiveClosureProgram.PHYSICAL_MODULES;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.core.vm.VirtualMachine;
import com.typeobject.wheeler.examples.NativeCompilerArchiveClosureProgram.PhysicalModule;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.FutureTask;
import java.util.stream.Stream;

/** Shares the cost of checking the physical graph across focused product selections. */
final class NativeCompilerPhysicalBatch {
  record Selection(List<PhysicalModule> comparable, List<PhysicalModule> callable) {
    int size() {
      return comparable.size() + callable.size();
    }

    Product compile() throws Exception {
      // Share failures too. Repeating a failed archive pass for each consumer
      // would hide the first trap behind the task deadline.
      var batch = size() == 1 && callable.isEmpty() ? LIBRARIES : CALLS_AND_GROUPS;
      batch.run();
      return Objects.requireNonNull(batch.get().get(this), this::toString);
    }
  }

  record Product(
      long moduleCount,
      long moduleLength,
      long callableCount,
      long relocations,
      long resolved,
      long functions,
      long instructions,
      byte[] transport) {
    @Override
    public byte[] transport() {
      return transport.clone();
    }
  }

  // Multi-module tests need the same product ranks and the same final library
  // entry as a separate invocation. Preserve the order within each selection.
  static final Selection ASSERTIONS = new Selection(comparable(
      "resolved_boolean_literal_assertions", "resolved_boolean_literal_comparisons",
      "signed_ordering_kinds"), List.of());
  static final Selection ASSIGNMENT = new Selection(List.of(), callable(
      "assignment_call_code_widths", "assignment_call_instruction_widths",
      "assignment_call_local_widths"));
  static final Selection VOID_CALLS = new Selection(List.of(), callable(
      "void_call_source_forms", "void_call_source_widths", "void_call_widths"));
  static final Selection WORDS = new Selection(comparable("boolean_tokens", "source_long_words"),
      callable("source_short_words", "source_words"));
  static final Selection MANIFEST = new Selection(comparable("packages.manifest_words"), callable(
      "packages.canonical_indent", "packages.manifest_header_state", "packages.manifest_keys",
      "packages.manifest_kinds", "packages.manifest_tokens"));
  static final Selection ENTRIES = new Selection(comparable(
      "packages.manifest_rows", "packages.manifest_dependency_coordinates",
      "packages.manifest_capability_coordinates"), callable(
      "packages.manifest_dependency", "packages.manifest_capability"));
  static final Selection TARGET = new Selection(comparable("packages.manifest_target_coordinates"),
      callable("packages.manifest_target_admission", "packages.manifest_target_head",
          "packages.manifest_target_module_head", "packages.manifest_target_source_collection",
          "packages.manifest_target_tail"));

  // Dropping a region releases live bytes. Its buffer identities still count
  // toward the VM's lifetime limit. Start a fresh VM for calls and groups.
  private static final FutureTask<Map<Selection, Product>> LIBRARIES = new FutureTask<>(
      () -> compileBatch(PHYSICAL_MODULES.stream()
          .map(module -> new Selection(List.of(module), List.of())).toList()));
  private static final FutureTask<Map<Selection, Product>> CALLS_AND_GROUPS = new FutureTask<>(
      () -> compileBatch(callsAndGroups()));

  private NativeCompilerPhysicalBatch() {}

  private static List<PhysicalModule> comparable(String... names) {
    return Stream.of(names).map(name -> NativeCompilerPhysicalSelection.comparable(
        "wheeler.compiler." + name)).toList();
  }

  private static List<PhysicalModule> callable(String... names) {
    return Stream.of(names).map(name -> NativeCompilerPhysicalSelection.callable(
        "wheeler.compiler." + name)).toList();
  }

  static Product comparable(PhysicalModule module) throws Exception {
    return new Selection(List.of(module), List.of()).compile();
  }

  static Product callable(PhysicalModule module) throws Exception {
    return new Selection(List.of(), List.of(module)).compile();
  }

  private static List<Selection> callsAndGroups() {
    List<Selection> selections = new ArrayList<>();
    for (var module : PHYSICAL_CALLABLE_MODULES) {
      selections.add(new Selection(List.of(), List.of(module)));
    }

    selections.addAll(List.of(ASSERTIONS, ASSIGNMENT, VOID_CALLS, WORDS, MANIFEST, ENTRIES, TARGET));
    return selections;
  }

  // Capture the counters in the Wheeler program. Deriving them from the
  // expected artifacts here would hide errors in the product compiler.
  private static String transaction(List<Selection> selections) {
    int largest = selections.stream().mapToInt(Selection::size).max().orElseThrow();
    StringBuilder cases = new StringBuilder();
    for (int index = 0; index < selections.size(); index++) {
      Selection selection = selections.get(index);
      cases.append("if (selection == ").append(index).append(") {\n")
          .append("  productCount = ").append(selection.size()).append(";\n")
          .append("  comparableCount = ").append(selection.comparable().size()).append(";\n")
          .append(NativeCompilerPhysicalSelection.ownerRows(
              selection.comparable(), selection.callable()))
          .append("}\n");
    }

    StringBuilder reset = new StringBuilder();
    StringBuilder header = new StringBuilder();
    for (String counter : List.of(
        "physicalModuleProductCount", "physicalModuleProductLength", "physicalCallableProductCount",
        "physicalCallableRelocationCount", "physicalResolvedCallableTargetCount",
        "physicalRetainedFunctionCount", "physicalRetainedInstructionCount",
        "physicalRetainedProductLength")) {
      reset.append(counter).append(" = 0;\n");
      header.append("outputCursor = writeUnsignedLittleEndian(output, outputCursor, ")
          .append(counter).append(", 8);\n");
    }

    return """
        long outputCursor = 0;
        long selection = 0;
        while (selection < SELECTION_COUNT) limit 256 {
          long productCount = 0;
          long comparableCount = 0;
          SELECT_OWNERS
          assert(0 < productCount);

          RESET_COUNTERS
          physicalModuleProductFunctions = 0;
          physicalArchivedProductLength = 0;
          physicalArchivedProductCount = 0;
          physicalModuleOwner = -1;

          COMPILE_SELECTION
          selection += 1;
        }

        setOutputLength(output, outputCursor);
        """
        .replace("SELECTION_COUNT", Integer.toString(selections.size()))
        .replace("SELECT_OWNERS", cases)
        .replace("RESET_COUNTERS", reset)
        .replace("COMPILE_SELECTION", NativeCompilerPhysicalProductSource.selection(
            true, header.toString(), largest))
        .replace("PHYSICAL_COMPARABLE_COUNT", "comparableCount")
        .replace("PHYSICAL_MODULE_COUNT", "productCount");
  }

  private static Map<Selection, Product> compileBatch(List<Selection> selections) throws Exception {
    var program = NativeCompilerArchiveClosureProgram.program(transaction(selections));
    byte[] archive = CompilerSources.packageArchive();
    byte[] manifest = CompilerSources.bootstrapModuleManifest().canonicalBytes();
    byte[] input = ByteBuffer.allocate(Integer.BYTES + archive.length + manifest.length)
        .order(ByteOrder.LITTLE_ENDIAN).putInt(archive.length).put(archive).put(manifest).array();
    var machine = VirtualMachine.withBinaryInput(program, input, 4_194_304);
    NativeCompilerPhysicalPrograms.runClosure(machine, program);
    assertEquals(1, machine.global("published"));

    return readProducts(machine.hostOutput(), selections);
  }

  // Publish the batch only after reading every frame. A missing or repeated
  // selection must fail even when the current test asks for an earlier row.
  static Map<Selection, Product> readProducts(byte[] bytes, List<Selection> selections) {
    ByteBuffer output = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN);
    Map<Selection, Product> compiled = new HashMap<>();
    for (Selection selection : selections) {
      Product product = readProduct(output, selection);
      assertFalse(compiled.containsKey(selection), selection::toString);
      compiled.put(selection, product);
    }

    assertEquals(0, output.remaining(), "trailing product data");
    return Map.copyOf(compiled);
  }

  private static Product readProduct(ByteBuffer output, Selection selection) {
    long modules = output.getLong();
    long moduleLength = output.getLong();
    long callable = output.getLong();
    long relocations = output.getLong();
    long resolved = output.getLong();
    long functions = output.getLong();
    long instructions = output.getLong();
    long length = output.getLong();
    assertEquals(selection.comparable().size(), modules);
    assertEquals(selection.callable().size(), callable);
    assertEquals(relocations, resolved);

    // WPF stores one six-byte row per product and relocation before the footer.
    assertTrue(0 < length && length <= output.remaining(), "product extent");
    assertTrue(0 <= relocations && relocations <= 2048, "relocation count");
    int size = Math.toIntExact(length + 6 * (selection.size() + relocations) + 8);
    assertTrue(size <= output.remaining(), "truncated transport");
    byte[] transport = new byte[size];
    output.get(transport);
    ByteBuffer rows = ByteBuffer.wrap(transport);
    rows.position(Math.toIntExact(length));
    long extent = 0;
    long prefix = 0;
    int rank = 0;
    for (PhysicalModule module : Stream.concat(
        selection.comparable().stream(), selection.callable().stream()).toList()) {
      assertEquals(NativeCompilerPhysicalSelection.owner(module),
          Short.toUnsignedInt(rows.getShort()), module.name());
      int artifactBytes = rows.getInt() >>> 8;
      assertTrue(0 < artifactBytes && artifactBytes <= 32_768, module.name());
      extent += artifactBytes;
      rank++;
      if (rank == modules) {
        prefix = extent;
      }
    }

    assertEquals(length, extent, "complete artifact extent");
    assertEquals(moduleLength, prefix, "comparable prefix");
    rows.position(size - 8);
    assertEquals(0x57504601, rows.getInt());
    assertEquals(selection.size(), Short.toUnsignedInt(rows.getShort()));
    assertEquals(relocations, Short.toUnsignedInt(rows.getShort()));
    return new Product(modules, moduleLength, callable, relocations, resolved, functions,
        instructions, transport);
  }
}
