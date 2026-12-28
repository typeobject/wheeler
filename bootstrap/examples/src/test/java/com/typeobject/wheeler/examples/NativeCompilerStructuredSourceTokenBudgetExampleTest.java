package com.typeobject.wheeler.examples;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.typeobject.wheeler.compiler.SourceModuleInspection;
import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import com.typeobject.wheeler.core.vm.VirtualMachine;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import org.junit.jupiter.api.Test;

/** Checks physical source orchestrators before paying for a complete archive pass. */
final class NativeCompilerStructuredSourceTokenBudgetExampleTest {
  @Test
  void lowersAndPacksEveryExecutableBodyInNativeFrames() throws Exception {
    String source = "compiler/closure/linking/executable/";
    checkFrames(source + "BodyCalls.w",
        source + "BodyCatalog.w",
        source + "BodyExpressions.w",
        source + "BodyFrame.w",
        source + "BodyStatements.w",
        source + "ExecutableBodies.w",
        source + "PackedFrame.w",
        "compiler/ir/InstructionForms.w",
        "compiler/syntax/tokens/words/SourceLongWords.w",
        "compiler/syntax/tokens/words/SourceShortWords.w");
  }

  @Test
  void lowersWorkflowAndCircuitProductsWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/linking/quantum/";
    checkFrames(source + "QuantumMembers.w",
        source + "CircuitOperations.w",
        source + "GateAngles.w",
        source + "SourceWorkflow.w",
        source + "QuantumProducts.w");
  }

  @Test
  void keepsTheStructuredCompilerWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/products/source/";
    checkFrames(source + "StructuredSourceModuleCompiler.w",
        source + "coordinates/StructuredSourceTargets.w",
        source + "structured/StructuredBindings.w",
        source + "structured/StructuredFrames.w",
        source + "structured/StructuredEmission.w");
  }

  @Test
  void bindsSourceCallTargetsWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/products/source/";
    checkFrames("compiler/closure/bodies/SourceCallProducts.w",
        source + "ArchiveStructuredSourceModuleCompiler.w",
        source + "SourceModuleCallProducts.w",
        source + "imports/QualifiedSourceCallProducts.w",
        source + "entries/SourceEntryProducts.w",
        source + "imports/ImportedSourceCallTargets.w",
        source + "imports/SourceCallTargetTable.w",
        source + "imports/ReferencedSourceCallTargets.w");
  }

  @Test
  void keepsTheAggregateCompilerWithinTheNativeTokenAndFrameLimits() throws Exception {
    String source = "compiler/closure/products/source/";
    checkFrames(source + "AggregateCompiledCallableBodies.w",
        source + "aggregate/AggregateSourceBindings.w",
        source + "aggregate/AggregatePrimitiveCompiler.w");
  }

  @Test
  void keepsOwnershipProductsWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(closure + "layouts/source/carriers/SourceOwnershipProducts.w",
        closure + "bodies/InstructionOwnershipProducts.w");
  }

  @Test
  void keepsCallablePlannersWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(closure + "products/CallableDependencyProducts.w",
        closure + "layouts/source/carriers/CallableBlockPlans.w",
        closure + "layouts/source/instructions/CallableInstructionPlans.w",
        closure + "bodies/CallableProductIdentityPlans.w");
  }

  @Test
  void keepsProductIdentityWritersWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames("compiler/backend/Encoding.w",
        closure + "layouts/AggregateIdentities.w",
        closure + "bodies/FunctionProductIdentities.w",
        closure + "bodies/RelocationIdentities.w",
        closure + "bodies/OwnershipProductIdentities.w",
        closure + "products/ScalarModuleIdentities.w",
        closure + "symbols/SymbolIdentities.w");
  }

  @Test
  void keepsLinkedVerificationWithinTheScannerAndFrameLimits() throws Exception {
    String verifier = "compiler/verification/";
    checkFrames(verifier + "FunctionVerifier.w", verifier + "Verifier.w",
        verifier + "InstructionVerifier.w", verifier + "AggregateVerifier.w",
        verifier + "StorageVerifier.w", verifier + "StaticStepOpcodes.w",
        verifier + "ProofVerifier.w", verifier + "ResultSlotVerifier.w",
        verifier + "quantum/QuantumVerifier.w", verifier + "quantum/CircuitProofs.w",
        "compiler/ir/quantum/QuantumForms.w",
        "compiler/closure/emission/CanonicalProductEmitter.w",
        "compiler/closure/linking/LinkedStringSection.w",
        "compiler/closure/linking/publication/AtomicLinkedContainer.w");
  }

  @Test
  void keepsArtifactDecodingAndProofPublicationWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(
        "compiler/ir/encoding/ArtifactDirectory.w",
        closure + "artifacts/CompiledFunctionNames.w",
        closure + "artifacts/CompiledGlobalProducts.w",
        closure + "artifacts/CompiledProofProducts.w",
        closure + "artifacts/CompiledStringProducts.w",
        closure + "bodies/CompiledFunctionProducts.w",
        closure + "layouts/CompiledAggregateLayouts.w",
        closure + "linking/LinkedContainer.w",
        closure + "linking/LinkedManifestSection.w",
        closure + "linking/LinkedProofSection.w",
        closure + "products/source/proofs/ClassicalSourceProductArtifact.w",
        closure + "products/source/proofs/SourceProofStrings.w");
  }

  @Test
  void keepsSourceDirectionsAndDescriptorsWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/products/source/";
    checkFrames(
        "compiler/closure/emission/SourceModuleProductArtifact.w",
        "compiler/closure/emission/SourceProductArtifact.w",
        source + "globals/SourceGlobalProducts.w",
        source + "strings/SourceModuleNameProducts.w",
        source + "proofs/SourceClassicalCoverage.w",
        source + "proofs/SourceClassicalProofs.w",
        source + "coordinates/SourceGeneratedInverseProofs.w",
        source + "coordinates/ReversibleResultComposition.w",
        source + "coordinates/GeneratedInverseProducts.w",
        source + "coordinates/GeneratedInverseRelocations.w",
        source + "coordinates/StructuredArtifactDirections.w");
  }

  @Test
  void fitsCallableCoordinatesAndTypeWindowsInNativeFrames() throws Exception {
    checkFrames(
        "compiler/closure/layouts/source/carriers/CallableCoordinateProducts.w",
        "compiler/closure/products/CallableTypeProducts.w");
  }

  @Test
  void keepsTheBootstrapCoreWithinTheScannerAndFrameLimits() throws Exception {
    checkFrames("compiler/Core.w");
  }

  @Test
  void plansAndRunsSourceGraphsInNativeFrames() throws Exception {
    checkFrames("compiler/closure/ClosureSchedule.w");

    Path graphs = CompilerSources.FIXTURES.resolve("graphs");
    checkFrames(NativeModuleCompilerHarness.program(), graphs,
        "framed/SixPlans.w", "framed/seven/Plans.w", "shared/Matrix.w",
        "shared/GraphExecutionOrder.w", "shared/GraphExecutor.w");
    checkFrames(NativeCompilerCountedClosureExecutionExampleTest.program(), graphs,
        "counted/SmallClosureExecutor.w");
  }

  @Test
  void resolvesStatementKindsAndPrimaryOperandsInNativeFrames() throws Exception {
    checkFrames("compiler/frontend/LocalStatements.w", "compiler/resolution/Operands.w");
  }

  @Test
  void resolvesCallAndIntrinsicSlotsInNativeFrames() throws Exception {
    checkFrames(
        "compiler/frontend/intrinsics/BorrowedIntrinsicResolution.w",
        "compiler/frontend/intrinsics/BorrowedIntrinsicSyntax.w",
        "compiler/frontend/calls/ScalarReturnCallResolution.w",
        "compiler/frontend/Structure.w",
        "compiler/resolution/LocalResolution.w",
        "compiler/resolution/operands/SecondaryOperands.w");
  }

  @Test
  void checksStatementOperandsAndTerminatorsInNativeFrames() throws Exception {
    checkFrames(
        "compiler/frontend/Statements.w",
        "compiler/frontend/Structure.w",
        "compiler/frontend/Tokens.w",
        "compiler/frontend/statements/EarlyResolution.w",
        "compiler/syntax/BooleanDeclarationKinds.w",
        "compiler/syntax/BooleanDeclarationWidths.w",
        "compiler/syntax/EarlyReturnKinds.w",
        "compiler/syntax/EarlyReturns.w");
  }

  @Test
  void checksStatementHeadsAndGuardWidthsInNativeFrames() throws Exception {
    checkFrames(
        "compiler/frontend/Conditionals.w",
        "compiler/syntax/StatementOpcodes.w",
        "compiler/syntax/LoopForms.w",
        "compiler/syntax/loops/OwnedUtf8CopyLoops.w");
  }

  @Test
  void keepsScalarHelpersWithinTheScannerAndFrameLimits() throws Exception {
    String helpers = "compiler/frontend/helpers/";
    checkFrames(
        "compiler/frontend/Sequences.w",
        "compiler/frontend/Parser.w",
        "compiler/frontend/HelperParser.w",
        "compiler/ir/Ir.w",
        "compiler/backend/LibraryStrings.w",
        helpers + "Programs.w",
        helpers + "HelperCallSites.w",
        helpers + "HelperParameterTypes.w",
        helpers + "ScalarHelperLibraries.w",
        helpers + "ScalarHelperTables.w",
        helpers + "ScalarHelperParsing.w",
        helpers + "ScalarHelperResolution.w",
        helpers + "ScalarHelperCallResolution.w",
        helpers + "ScalarHelperPrograms.w");
  }

  @Test
  void keepsInstructionAndTypeWritersWithinTheScannerAndFrameLimits() throws Exception {
    String backend = "compiler/backend/";
    checkFrames(
        "compiler/frontend/LocalOpcodes.w",
        backend + "Codegen.w",
        backend + "LoopCodegen.w",
        backend + "ProgramCodegen.w",
        backend + "ReturnCodegen.w",
        backend + "calls/AssignmentCallCodegen.w",
        backend + "calls/EarlyUtf8CallCodegen.w",
        backend + "calls/ReturnCallCodegen.w",
        backend + "calls/ScalarValueCallCodegen.w",
        backend + "calls/VoidCallCodegen.w",
        backend + "intrinsics/BorrowedIntrinsicCodegen.w",
        backend + "intrinsics/OwnedStorageCodegen.w",
        backend + "intrinsics/OwnedUtf8CopyCodegen.w",
        backend + "mutations/MutationCodegen.w",
        backend + "primitives/InstructionEncoding.w",
        backend + "primitives/ScalarEncoding.w",
        backend + "results/ResultSlotCodegen.w",
        backend + "statements/LocalEncoding.w",
        backend + "statements/SignedOrderingEncoding.w",
        backend + "statements/StructuredEncoding.w",
        backend + "types/HelperCallLocalTypes.w",
        backend + "types/StatementLocalTypes.w");
  }

  @Test
  void plansCallAndReturnWindowsWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(closure + "emission/CallableReturnProducts.w",
        closure + "layouts/source/carriers/CallableInstructionPrefixes.w",
        closure + "products/source/SourceCallInstructionProducts.w",
        closure + "products/source/SourceCallLayoutProducts.w");
  }

  @Test
  void keepsCallableCompositionWithinTheScannerAndFrameLimits() throws Exception {
    String emission = "compiler/closure/emission/";
    checkFrames(emission + "CallableSourceComposition.w", emission + "CallableCode.w");
  }

  @Test
  void keepsRootDispatchAndPublicationWithinTheScannerAndFrameLimits() throws Exception {
    String statements = "compiler/closure/layouts/source/instructions/";
    checkFrames(statements + "DirectStatementProducts.w",
        statements + "calls/DirectCallDestinations.w",
        statements + "coordinates/DirectStatementPublication.w",
        statements + "roots/RootInstructions.w");
  }

  @Test
  void keepsScalarUpdatesWithinTheScannerAndFrameLimits() throws Exception {
    String statements = "compiler/closure/layouts/source/instructions/";
    checkFrames(
        "compiler/resolution/expressions/ProductConstantLookup.w",
        "compiler/closure/products/source/coordinates/SourceReversibleResultRelations.w",
        statements + "assertions/DirectAssertionProducts.w",
        statements + "assertions/DirectGlobalLiteralAssertions.w",
        statements + "buffers/DirectBufferOperands.w",
        statements + "buffers/DirectBufferProducts.w",
        statements + "conditionals/GuardedReturns.w",
        statements + "conditionals/DirectCallConditionalReturns.w",
        statements + "conditionals/DirectConditionalReturnProducts.w",
        statements + "declarations/DirectScalarDeclarations.w",
        statements + "scalars/DirectScalarStores.w",
        statements + "scalars/DirectReturnInstructions.w",
        statements + "scalars/DirectScalarEncoding.w",
        statements + "scalars/DirectScalarRelations.w");
  }

  @Test
  void keepsStatementAndValuePlanningWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/layouts/source/temporaries/";
    checkFrames(
        "compiler/frontend/Tokens.w",
        source + "SourceLoopProducts.w",
        source + "SourceStatementProducts.w",
        source + "SourceValueProducts.w",
        source + "frames/StatementFrames.w",
        "compiler/closure/layouts/source/calls/SourceCallScalars.w",
        "compiler/closure/products/source/coordinates/StructuredSourceCoordinates.w",
        "compiler/closure/products/source/SourceCallArgumentProducts.w");
  }

  @Test
  void bindsLoopStatementsWithinTheScannerAndFrameLimits() throws Exception {
    String source = "compiler/closure/layouts/source/";
    checkFrames(
        source + "temporaries/LoopBodyValues.w",
        source + "temporaries/ResolvedLoopBodyProducts.w",
        source + "temporaries/ResolvedLoopProducts.w",
        source + "loops/LoopNestedConditions.w",
        "compiler/closure/products/source/DirectLoopBodyProducts.w",
        "compiler/closure/products/source/loops/LoopScalarRelations.w");
  }

  @Test
  void keepsStructuredLoopWritersWithinTheScannerAndFrameLimits() throws Exception {
    String loops = "compiler/closure/layouts/source/loops/";
    checkFrames(
        "compiler/closure/layouts/source/projections/PhysicalLoopBodyProducts.w",
        "compiler/closure/layouts/source/temporaries/LoopBufferOperands.w",
        loops + "LoopInstructionProducts.w",
        loops + "LoopNestedLoopProducts.w",
        loops + "LoopNestedBlockProducts.w",
        loops + "LoopBodyInstructionEncoding.w",
        loops + "LoopOffsetInstructionEncoding.w",
        loops + "ResolvedLoopBufferProducts.w",
        loops + "encoding/LoopArithmeticInstructionEncoding.w",
        loops + "LoopCallProducts.w",
        loops + "LoopLocalTypeProducts.w");
  }

  @Test
  void keepsCompilerInputBindingWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(
        "compiler/Driver.w",
        "compiler/frontend/modules/Headers.w",
        "compiler/graphs/plans/ExecutableOwnerKinds.w",
        closure + "ArchiveSources.w",
        closure + "ClosurePlan.w",
        closure + "inputs/CompilerInputs.w",
        closure + "inputs/PackageFrames.w",
        closure + "inputs/LockedPackages.w",
        closure + "products/CallableIdentities.w",
        closure + "ModuleManifest.w",
        closure + "PackageTarget.w");
  }

  @Test
  void keepsBinaryCompilationWithinTheScannerAndFrameLimits() throws Exception {
    checkFrames(
        "MinimalCompiler.w",
        "compiler/closure/ClosurePlan.w",
        "compiler/closure/inputs/CompilerExecution.w",
        "compiler/closure/products/CountedConstantExecutor.w",
        "compiler/closure/products/ProductRootSource.w");
  }

  @Test
  void keepsExecutableLinkingWithinTheScannerAndFrameLimits() throws Exception {
    String closure = "compiler/closure/";
    checkFrames(
        closure + "inputs/CallableInputs.w",
        closure + "inputs/ExecutableCompiler.w",
        closure + "bodies/CountedFunctionProducts.w",
        closure + "linking/CallableFunctionRows.w",
        closure + "linking/LinkedFunctionSection.w",
        closure + "linking/LinkedLocalTypes.w",
        closure + "linking/LinkedInstructionCode.w",
        closure + "linking/executable/ExecutableProducts.w",
        closure + "linking/executable/ExecutableTypes.w",
        closure + "linking/source/SourceCallRelocationLinkProducts.w",
        closure + "products/source/fronts/SourceCallableFrontProducts.w",
        closure + "products/source/imports/ImportedStructuredArchiveModuleCompiler.w");
  }

  @Test
  void keepsAggregateDeclarationsAndOperationsInNativeFrames() throws Exception {
    String layouts = "compiler/closure/layouts/";
    String instructions = layouts + "source/instructions/";
    checkFrames(
        "compiler/backend/AggregateCodegen.w",
        "compiler/closure/products/CallableSignatureProducts.w",
        "compiler/closure/products/ImportedCallableStubs.w",
        "compiler/frontend/members/SourceMemberFronts.w",
        "compiler/frontend/members/SourceParameterModes.w",
        "compiler/frontend/members/SourceNominalFronts.w",
        "compiler/frontend/members/SourceTypeSyntax.w",
        "compiler/closure/linking/AggregateDescriptorRows.w",
        "compiler/closure/linking/LinkedAggregateSections.w",
        "compiler/closure/linking/executable/ExecutableLayouts.w",
        layouts + "CountedAggregateLayouts.w",
        layouts + "LocalNominalCarriers.w",
        layouts + "LocalNominalReferences.w",
        layouts + "source/binding/SourceNominalNames.w",
        layouts + "source/carriers/CountedLocalNominalCarriers.w",
        layouts + "source/carriers/LocalNominalCarrierProjections.w",
        layouts + "source/ImportedNominalProducts.w",
        layouts + "source/ImportedNominalReferences.w",
        layouts + "source/ImportedNominalStubs.w",
        layouts + "source/SourceAggregateLayouts.w",
        layouts + "source/SourceAggregateProducts.w",
        layouts + "source/SourceAggregateSyntax.w",
        layouts + "source/projections/AggregateExpressionProjection.w",
        layouts + "source/projections/AggregatePlaceholderPlacements.w",
        layouts + "source/projections/PrimitivePlaceholderProjection.w",
        layouts + "source/temporaries/AggregateExpressionTemporaries.w",
        layouts + "source/temporaries/AggregateIndexedOwners.w",
        instructions + "AggregateConstructorTargets.w",
        instructions + "AggregateFrontendBindings.w",
        instructions + "AggregateInstructionComposition.w",
        instructions + "AggregateInstructionProducts.w",
        instructions + "AggregateProjectionTargets.w",
        instructions + "AggregateResolvedOperands.w",
        instructions + "SourceAggregateOperations.w");
  }

  @Test
  void keepsImportScansAndCopiesWithinTheScannerAndFrameLimits() throws Exception {
    checkFrames("compiler/frontend/modules/Linker.w");
    checkFrames(NativeModuleCompilerHarness.program(), CompilerSources.FIXTURES.resolve("graphs/shared"),
        "ImportedHelpers.w", "CanonicalHelperLinking.w");
  }

  @Test
  void keepsDeclarationIntakeWithinTheScannerAndFrameLimits() throws Exception {
    checkFrames(
        "compiler/packages/PackageManifest.w",
        "compiler/resolution/ConstantExpressions.w",
        "compiler/closure/inputs/DeclarationInputs.w",
        "compiler/closure/ModuleSymbols.w",
        "compiler/closure/products/ModuleCallables.w");
  }

  private static void checkFrames(String... owners) throws Exception {
    checkFrames(CompilerSources.minimalCompilerProgram(), CompilerSources.path(""), owners);
  }

  private static void checkFrames(Program program, Path directory, String... owners) throws Exception {
    // The scanner sees the whole file. The interpreter needs room for the
    // largest function, including the temporaries the compiler adds to it.
    var functions = program.functions();
    var scanner = scanner();
    for (String owner : owners) {
      byte[] source = checkOwner(scanner, directory.resolve(owner));
      String prefix = SourceModuleInspection.inspect(source).name() + "::";
      var members = functions.stream().filter(f -> f.name().startsWith(prefix)).toList();
      assertFalse(members.isEmpty(), owner);

      for (var function : members) {
        assertTrue(function.localCount() <= 256,
            () -> function.name() + " needs " + function.localCount() + " locals");
      }
    }
  }

  private static Program scanner() throws Exception {
    var sources = new LinkedHashMap<>(CompilerSources.moduleClosure("wheeler.compiler.module_linker"));
    sources.put("StructuredSourceTokens.w", """
        module example.structured_source_tokens;

        import wheeler.compiler.compiler_token_limits;
        import wheeler.compiler.module_linker;

        classical class StructuredSourceTokens {
          const long TOKEN_COLUMNS = 3;
          const long WORD_BYTES = 8;
          const long TOKEN_BYTES = MAX_COMPILER_TOKENS * TOKEN_COLUMNS * WORD_BYTES;
          state long count = -1;

          entry void main(borrow utf8 source) {
            region tokens = new region(TOKEN_BYTES, TOKEN_COLUMNS);
            words kinds = allocate(tokens, MAX_COMPILER_TOKENS);
            words starts = allocate(tokens, MAX_COMPILER_TOKENS);
            words lengths = allocate(tokens, MAX_COMPILER_TOKENS);
            count = scanSemanticTokens(source, kinds, starts, lengths);
            drop(lengths);
            drop(starts);
            drop(kinds);
            drop(tokens);
          }
        }
        """);
    return new WheelerCompiler().compileModuleFiles(sources, "example.structured_source_tokens");
  }

  private static byte[] checkOwner(Program program, Path owner) throws Exception {
    byte[] input = Files.readAllBytes(owner);
    int sourceBytes = 32_768;
    assertTrue(input.length <= sourceBytes, owner + " exceeds its native source window");

    var machine = new VirtualMachine(program, input);
    CompilerMachineRunner.runWithoutRewindHistory(machine);

    // The native scanner enforces capacity before discarding comments.
    assertTrue(0 < machine.global("count"), owner + " exceeds its native token arena");
    return input;
  }
}
