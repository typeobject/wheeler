//! Checks the seven-import fixture against a digest-checked module table.

module wheeler.conformance.compiler.counted_closure;

import wheeler.compiler.closure.compiler_inputs;
import wheeler.compiler.closure.plan;
import wheeler.compiler.closure.small_executor;
import wheeler.compiler.graphs.executor;

classical class NativeCountedClosure {
  private const long MAX_IMPORTS = 3072;
  private const long MAX_MODULES = 512;

  state long published = 0;
  state long order = 0;

  /// Compile the eight modules in dependency order.
  ///
  /// - Effects: Record the order and write the linked artifact to `output`.
  entry void main(borrow byteview source, borrow mut bytes output) {
    CompilerInputFrame frame = compilerInputFrame(source);
    region inputArena = new region(/* bytes= */ 17039360, /* allocations= */ 2);
    bytes archive = allocateBytes(inputArena, frame.archiveLength);
    bytes manifest = allocateBytes(inputArena, frame.manifestLength);
    copyCompilerInputs(source, archive, manifest);

    region columns = new region(/* bytes= */ 77824, /* allocations= */ 9);
    words identityStarts = allocate(columns, MAX_MODULES);
    words edgeTargets = allocate(columns, MAX_IMPORTS);
    words executable = allocate(columns, MAX_MODULES);
    words archiveSourceStarts = allocate(columns, MAX_MODULES);
    words archiveSourceLengths = allocate(columns, MAX_MODULES);
    words firstImports = allocate(columns, MAX_MODULES);
    words directImportCounts = allocate(columns, MAX_MODULES);
    words importRanks = allocate(columns, MAX_IMPORTS);
    words leafFirstOrder = allocate(columns, MAX_MODULES);

    CompilerInputResult indexed = openCompilerInputs(
      archive,
      manifest,
      identityStarts,
      edgeTargets,
      archiveSourceStarts,
      archiveSourceLengths,
      firstImports,
      directImportCounts,
      importRanks,
      leafFirstOrder,
      executable
    );
    match (indexed) {
      case CompilerInputResult.Value(CompilerInputPlan input) {
        // Eight decimal digits preserve the module order for comparison
        // with the host even when the first module has ordinal zero.
        CountedClosurePlan plan = input.closure;
        assert(plan.moduleCount == 8);
        long index = 0;
        while (index < plan.moduleCount) limit 8 {
          order = order * 10 + leafFirstOrder[index];
          index += 1;
        }

        GraphPlanExecution execution = executeSmallCountedClosure(
          archive,
          manifest,
          plan,
          firstImports,
          directImportCounts,
          edgeTargets,
          importRanks,
          archiveSourceStarts,
          archiveSourceLengths,
          output
        );
        assert(0 < execution.length);
        setOutputLength(output, execution.length);
        published = 1;
      }
      case CompilerInputResult.Error(long offset) {
        assert(offset < 0);
      }
    }

    drop(leafFirstOrder);
    drop(importRanks);
    drop(directImportCounts);
    drop(firstImports);
    drop(archiveSourceLengths);
    drop(archiveSourceStarts);
    drop(executable);
    drop(edgeTargets);
    drop(identityStarts);
    drop(columns);
    drop(manifest);
    drop(archive);
    drop(inputArena);
  }
}
