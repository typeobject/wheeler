package com.typeobject.wheeler.examples;

import com.typeobject.wheeler.compiler.WheelerCompiler;
import com.typeobject.wheeler.core.bytecode.Program;
import java.io.IOException;
import java.util.LinkedHashMap;

/** Builds counted closure function windows from archived physical module products. */
final class NativeCompilerPhysicalFunctionClosureProgram {
  private NativeCompilerPhysicalFunctionClosureProgram() {}

  static Program program(int artifactCount, int rootProduct) throws IOException {
    LinkedHashMap<String, String> sources = new LinkedHashMap<>();
    CoreSources.addBinaryClosure(sources);
    sources.put("Sha256.w", CoreSources.read("crypto/Sha256.w"));
    sources.put("ContentIdentity.w", CoreSources.read("crypto/ContentIdentity.w"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.compiled_function_names"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.compiled_function_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.compiled_string_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.counted_function_products"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.atomic_linked_container"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.imported_callable_stubs"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.canonical_product_emitter"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.linked_instruction_code"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.linked_local_types"));
    sources.putAll(CompilerSources.moduleClosure(
        "wheeler.compiler.closure.linked_manifest_section"));
    sources.putAll(CompilerSources.moduleClosure("wheeler.compiler.opcodes"));
    sources.put("PhysicalFunctionClosure.w", """
        module example.physical_function_closure;

        import wheeler.compiler.closure.atomic_linked_container;
        import wheeler.compiler.closure.canonical_product_emitter;
        import wheeler.compiler.closure.compiled_function_names;
        import wheeler.compiler.closure.compiled_function_products;
        import wheeler.compiler.closure.compiled_string_products;
        import wheeler.compiler.closure.counted_function_products;
        import wheeler.compiler.closure.imported_callable_stubs;
        import wheeler.compiler.closure.linked_instruction_code;
        import wheeler.compiler.closure.linked_local_types;
        import wheeler.compiler.closure.linked_manifest_section;
        import wheeler.compiler.opcodes;
        import wheeler.core.encoding.binary;
        import wheeler.crypto.content_identity;

        classical class PhysicalFunctionClosure {
          state long published = 0;
          state long productCount = 0;
          state long functionCount = 0;
          state long instructionCount = 0;
          state long validatedRelocationCount = 0;
          state long unresolvedTargetCount = 0;
          state long relocatedTargetCount = 0;
          state long linkedCodeLength = 0;
          state long linkedSourceStringCount = 0;
          state long linkedUniqueStringCount = 0;
          state long linkedStringSectionLength = 0;
          state long linkedLocalTypeCount = 0;
          state long linkedFunctionSectionLength = 0;
          state long linkedManifestLength = 0;
          state long linkedContainerLength = 0;
          state long linkedIdentityPrefix = 0;

          private boolean callOpcode(long opcode) {
            boolean call = opcode == OPCODE_CALL;
            if (opcode == OPCODE_UNCALL) {
              call = true;
            }
            if (opcode == OPCODE_CALL_VALUE) {
              call = true;
            }
            if (opcode == OPCODE_CALL_VOID) {
              call = true;
            }
            if (opcode == OPCODE_CALL_RESULT_SLOT) {
              call = true;
            }
            if (opcode == OPCODE_UNCALL_RESULT_SLOT) {
              call = true;
            }
            return call;
          }

          entry void main(borrow byteview input, borrow mut bytes output) {
            assert(bufferLength(input) < 16777217);
            assert(ARTIFACT_COUNT * 6 + 8 < bufferLength(input) + 1);
            region products = new region(/* bytes= */ 19922944, /* allocations= */ 34);
            bytes linkedIdentity = allocateBytes(products, /* length= */ 32);
            bytes artifact = allocateBytes(products, /* length= */ 1048576);
            bytes code = allocateBytes(products, /* length= */ 4194304);
            words localFunctionRows = allocate(products, /* length= */ 640);
            words localInstructionRows = allocate(products, /* length= */ 24576);
            words moduleFirstFunctions = allocate(products, /* length= */ 512);
            words moduleFunctionCounts = allocate(products, /* length= */ 512);
            words moduleLocalFunctionCounts = allocate(products, /* length= */ 512);
            words closureFunctionRows = allocate(products, /* length= */ 49152);
            words closureInstructionRows = allocate(products, /* length= */ 917504);
            words productFirstInstructions = allocate(products, /* length= */ 512);
            words productInstructionCounts = allocate(products, /* length= */ 512);
            words artifactStarts = allocate(products, /* length= */ 512);
            words artifactLengths = allocate(products, /* length= */ 512);
            words resolvedCallTargets = allocate(products, /* length= */ 131072);
            words closureAggregateRows = allocate(products, /* length= */ 36864);
            words finalDescriptorRows = allocate(products, /* length= */ 4096);
            words projectionRows = allocate(products, /* length= */ 49152);
            words carrierProjectionRows = allocate(products, /* length= */ 65536);
            bytes linkedTypes = allocateBytes(products, /* length= */ 2097152);
            words stringArtifactRanks = allocate(products, /* length= */ 16384);
            words stringStarts = allocate(products, /* length= */ 16384);
            words stringLengths = allocate(products, /* length= */ 16384);
            words finalStringRows = allocate(products, /* length= */ 16384);
            words closureFunctionNameRows = allocate(products, /* length= */ 4096);
            words functionNameIds = allocate(products, /* length= */ 4096);
            words sectionTypes = allocate(products, /* length= */ 64);
            words sectionStarts = allocate(products, /* length= */ 64);
            words sectionLengths = allocate(products, /* length= */ 64);
            long footer = bufferLength(input) - 8;
            assert(input[footer] == 87);
            assert(input[footer + 1] == 80);
            assert(input[footer + 2] == 70);
            assert(input[footer + 3] == 1);
            long framedProductCount = input[footer + 4] * 256 + input[footer + 5];
            assert(framedProductCount == ARTIFACT_COUNT);
            long relocationCount = input[footer + 6] * 256 + input[footer + 7];
            assert(relocationCount < 2049);
            long metadata = footer
              - ARTIFACT_COUNT * 6
              - relocationCount * 6;
            long artifactStart = 0;
            ModuleManifestProduct rootManifest = new ModuleManifestProduct(0, -1, 0, 0, 0, 0);
            long rootOwner = 0;
            long rootStringBase = 0;
            long rootStringCount = 0;
            long product = 0;
            while (product < ARTIFACT_COUNT) limit 512 {
              long metadataStart = metadata + product * 6;
              long owner = input[metadataStart] * 256 + input[metadataStart + 1];
              long artifactLength = input[metadataStart + 2] * 65536
                + input[metadataStart + 3] * 256
                + input[metadataStart + 4];
              long localFunctionCount = input[metadataStart + 5];
              assert(-1 < owner);
              assert(owner < 512);
              assert(-1 < artifactLength);
              assert(artifactLength < bufferLength(artifact) + 1);
              assert(artifactStart + artifactLength < metadata + 1);
              set(artifactStarts, product, artifactStart);
              set(artifactLengths, product, artifactLength);
              set(moduleLocalFunctionCounts, owner, localFunctionCount);
              long artifactByte = 0;
              while (artifactByte < artifactLength) limit 1048576 {
                setByte(artifact, artifactByte, input[artifactStart + artifactByte]);
                artifactByte += 1;
              }
              CompiledFunctionPlan decoded = indexCompiledFunctionProducts(
                artifact,
                artifactLength,
                localFunctionRows,
                localInstructionRows
              );
              CompiledStringPlan artifactStrings = appendCompiledStringProducts(
                artifact,
                artifactLength,
                artifactStart,
                product,
                linkedSourceStringCount,
                stringArtifactRanks,
                stringStarts,
                stringLengths
              );
              linkedSourceStringCount = artifactStrings.closureStringCount;
              if (product == ROOT_PRODUCT) {
                rootManifest = readCompiledModuleManifest(artifact, artifactLength);
                rootOwner = owner;
                rootStringBase = artifactStrings.firstString;
                rootStringCount = artifactStrings.stringCount;
              }
              if (0 < localFunctionCount) {
                RetainedFunctionProduct retained = retainLocalFunctionProduct(
                  localFunctionCount,
                  decoded.functionCount,
                  decoded.instructionCount,
                  localInstructionRows
                );
                CountedFunctionWindow window = appendFunctionProduct(
                  owner,
                  product,
                  retained.functionCount,
                  retained.instructionCount,
                  localFunctionRows,
                  localInstructionRows,
                  functionCount,
                  instructionCount,
                  moduleFirstFunctions,
                  moduleFunctionCounts,
                  closureFunctionRows,
                  closureInstructionRows
                );
                assert(window.firstFunction == functionCount);
                assert(window.firstInstruction == instructionCount);
                appendRetainedCompiledFunctionNames(
                  artifact,
                  artifactLength,
                  artifactStrings.firstString,
                  artifactStrings.stringCount,
                  window.firstFunction,
                  window.functionCount,
                  closureFunctionNameRows
                );
                set(productFirstInstructions, product, window.firstInstruction);
                set(productInstructionCounts, product, window.instructionCount);
                functionCount += window.functionCount;
                instructionCount += window.instructionCount;
                productCount += 1;
              }
              artifactStart += artifactLength;
              product += 1;
            }
            assert(artifactStart == metadata);
            long relocationStart = metadata + ARTIFACT_COUNT * 6;
            long relocation = 0;
            long previousClosureInstruction = -1;
            while (relocation < relocationCount) limit 2048 {
              long frame = relocationStart + relocation * 6;
              long relocationProduct = input[frame];
              long localInstruction = input[frame + 1] * 256 + input[frame + 2];
              long targetOwner = input[frame + 3] * 256 + input[frame + 4];
              long targetLocal = input[frame + 5];
              assert(relocationProduct < ARTIFACT_COUNT);
              assert(localInstruction < productInstructionCounts[relocationProduct]);
              assert(targetOwner < 512);
              assert(targetLocal < moduleLocalFunctionCounts[targetOwner]);
              long closureInstruction = productFirstInstructions[relocationProduct]
                + localInstruction;
              assert(previousClosureInstruction < closureInstruction);
              previousClosureInstruction = closureInstruction;
              assert(callOpcode(closureInstructionRows[524288 + closureInstruction]));
              long caller = closureInstructionRows[closureInstruction];
              long callerOwner = closureFunctionRows[caller];
              long callerArtifact = closureInstructionRows[262144 + closureInstruction];
              long callerStart = artifactStarts[callerArtifact]
                + closureInstructionRows[393216 + closureInstruction];
              long unresolvedTarget = readUnsigned(input, callerStart + 8, 8);
              assert(moduleLocalFunctionCounts[callerOwner] < unresolvedTarget + 1);
              relocation += 1;
            }
            validatedRelocationCount = relocation;
            long unresolvedCallCount = 0;
            long instruction = 0;
            while (instruction < instructionCount) limit 131072 {
              if (callOpcode(closureInstructionRows[524288 + instruction])) {
                long localCaller = closureInstructionRows[instruction];
                long localOwner = closureFunctionRows[localCaller];
                long localArtifact = closureInstructionRows[262144 + instruction];
                long localStart = artifactStarts[localArtifact]
                  + closureInstructionRows[393216 + instruction];
                long localTarget = readUnsigned(input, localStart + 8, 8);
                if (moduleLocalFunctionCounts[localOwner] < localTarget + 1) {
                  unresolvedCallCount += 1;
                }
              }
              instruction += 1;
            }
            unresolvedTargetCount = unresolvedCallCount;
            assert(unresolvedCallCount == relocationCount);
            instruction = 0;
            while (instruction < instructionCount) limit 131072 {
              if (callOpcode(closureInstructionRows[524288 + instruction])) {
                long selectedCaller = closureInstructionRows[instruction];
                long selectedCallerOwner = closureFunctionRows[selectedCaller];
                long selectedArtifact = closureInstructionRows[262144 + instruction];
                long selectedStart = artifactStarts[selectedArtifact]
                  + closureInstructionRows[393216 + instruction];
                long selectedLocalTarget = readUnsigned(input, selectedStart + 8, 8);
                if (selectedLocalTarget < moduleLocalFunctionCounts[selectedCallerOwner]) {
                  set(
                    resolvedCallTargets,
                    instruction,
                    moduleFirstFunctions[selectedCallerOwner] + selectedLocalTarget
                  );
                }
              }
              instruction += 1;
            }
            relocation = 0;
            while (relocation < relocationCount) limit 2048 {
              long selectedFrame = relocationStart + relocation * 6;
              long selectedProduct = input[selectedFrame];
              long selectedInstruction = input[selectedFrame + 1] * 256
                + input[selectedFrame + 2];
              long selectedOwner = input[selectedFrame + 3] * 256
                + input[selectedFrame + 4];
              long selectedLocal = input[selectedFrame + 5];
              long selectedClosureInstruction = productFirstInstructions[selectedProduct]
                + selectedInstruction;
              long selectedTarget = moduleFirstFunctions[selectedOwner] + selectedLocal;
              set(resolvedCallTargets, selectedClosureInstruction, selectedTarget);
              relocation += 1;
            }
            relocatedTargetCount = relocation;
            linkedCodeLength = emitResolvedLinkedInstructionCodeAt(
              input,
              metadata,
              artifactStarts,
              artifactLengths,
              functionCount,
              instructionCount,
              closureInstructionRows,
              resolvedCallTargets,
              code,
              /* outputStart= */ 0
            );
            assert(relocatedTargetCount == relocationCount);
            linkedLocalTypeCount = emitLinkedLocalTypes(
              input,
              metadata,
              artifactStarts,
              artifactLengths,
              functionCount,
              closureFunctionRows,
              /* aggregateCount= */ 0,
              closureAggregateRows,
              finalDescriptorRows,
              /* projectionCount= */ 0,
              projectionRows,
              /* carrierProjectionCount= */ 0,
              carrierProjectionRows,
              linkedTypes
            );

            // Code and type rows now own the last references into the decoded
            // instruction windows. Release those windows before assembling sections.
            drop(closureInstructionRows);
            drop(resolvedCallTargets);
            drop(artifact);
            drop(localInstructionRows);
            drop(localFunctionRows);
            drop(projectionRows);
            drop(carrierProjectionRows);

            region emission = new region(/* bytes= */ 5345280, /* allocations= */ 6);
            bytes sections = allocateBytes(emission, /* length= */ 4194304);
            words moduleStringBases = allocate(emission, /* length= */ 512);
            words globals = allocate(emission, /* length= */ 20480);
            words cases = allocate(emission, /* length= */ 32768);
            words members = allocate(emission, /* length= */ 65536);
            words proofs = allocate(emission, /* length= */ 24576);
            CanonicalProductSections emitted = emitCanonicalProductSections(
              rootManifest,
              rootOwner,
              rootStringBase,
              rootStringCount,
              input,
              metadata,
              linkedSourceStringCount,
              stringStarts,
              stringLengths,
              finalStringRows,
              moduleFirstFunctions,
              moduleFunctionCounts,
              /* globalCount= */ 0,
              globals,
              /* aggregateCount= */ 0,
              /* caseCount= */ 0,
              moduleStringBases,
              closureAggregateRows,
              cases,
              members,
              finalDescriptorRows,
              functionCount,
              closureFunctionRows,
              closureFunctionNameRows,
              functionNameIds,
              linkedLocalTypeCount,
              linkedTypes,
              code,
              linkedCodeLength,
              noWorkflow(),
              /* proofCount= */ 0,
              proofs,
              sectionTypes,
              sectionStarts,
              sectionLengths,
              sections
            );
            linkedManifestLength = sectionLengths[0];
            linkedStringSectionLength = sectionLengths[1];
            linkedUniqueStringCount = readUnsigned(sections, sectionStarts[1], 4);
            linkedFunctionSectionLength = sectionLengths[4];
            assert(sectionLengths[5] == linkedCodeLength);

            drop(proofs);
            drop(members);
            drop(cases);
            drop(globals);
            drop(moduleStringBases);
            drop(code);
            drop(functionNameIds);
            drop(closureFunctionNameRows);
            drop(finalStringRows);
            drop(stringLengths);
            drop(stringStarts);
            drop(stringArtifactRanks);
            drop(linkedTypes);
            drop(finalDescriptorRows);
            drop(closureAggregateRows);
            drop(artifactLengths);
            drop(artifactStarts);
            drop(productInstructionCounts);
            drop(productFirstInstructions);
            drop(closureFunctionRows);
            drop(moduleLocalFunctionCounts);
            drop(moduleFunctionCounts);
            drop(moduleFirstFunctions);

            AtomicLinkedContainerPlan container = publishAtomicLinkedContainer(
              sections,
              emitted.length,
              emitted.sectionCount,
              sectionTypes,
              sectionStarts,
              sectionLengths,
              output,
              linkedIdentity
            );
            assert(container.sectionCount == 6);
            linkedContainerLength = container.length;
            linkedIdentityPrefix = linkedIdentity[0] * 16777216
              + linkedIdentity[1] * 65536
              + linkedIdentity[2] * 256
              + linkedIdentity[3];
            published = 1;
            setOutputLength(output, linkedContainerLength);
            drop(sectionLengths);
            drop(sectionStarts);
            drop(sectionTypes);
            drop(sections);
            drop(emission);
            drop(linkedIdentity);
            drop(products);
          }
        }
        """
            .replace("ARTIFACT_COUNT", Integer.toString(artifactCount))
            .replace("ROOT_PRODUCT", Integer.toString(rootProduct)));
    return new WheelerCompiler().compileModuleFiles(
        sources, "example.physical_function_closure");
  }
}
