# WIP-0048: Canonical native product linker

| Field | Value |
| --- | --- |
| Status | Implementing |
| Owners | Wheeler compiler, bytecode, bootstrap, and conformance maintainers |
| Created | 2026-08-08 |
| Updated | 2026-09-09 |
| Area | Self-hosting, canonical linking, bytecode emission, bootstrap |
| Depends on | WIP-0038, WIP-0041, WIP-0044, WIP-0045, WIP-0046, WIP-0047 |
| Supersedes | Final artifact emission work in WIP-0047 |
| Superseded by | None |
| Follow-up | WIP-0505 |

## Summary

The native linker shall emit one canonical `.wbc` 1.0 artifact from completed semantic products. It shall not read dependency source, preserve a Java `Program`, patch a stage-0 artifact, or infer facts from allocation addresses.

WIP-0047 ends at validated callable products, stable relocations, counted closure windows, and immutable source-local artifacts. This WIP owns final ID assignment, section planning, byte emission, whole-container verification, and identity publication.

## Problem

A closure of valid module products is not yet a deployable artifact. Source-local string IDs, type IDs, function IDs, code offsets, and section offsets overlap. Concatenating sections preserves none of their meanings. Recompiling a flattened source closure would avoid the linker and restore the dependency-source path that WIP-0044 removed.

The output must remain byte-for-byte identical to stage 0. “Equivalent after decoding” is not bootstrap evidence.

## Inputs

The linker consumes only published products:

- canonical package and module order.
- immutable source-local artifact ranks and ranges.
- scalar, callable-signature, aggregate-layout, ownership, and body identities.
- counted aggregate, function, local-type, and instruction windows.
- local, imported-call, and aggregate-operand relocation rows.
- result-slot flags and exact forward and inverse extents.
- closed root-manifest name, entry, kind, history, and split step-limit words.

A missing product is an error. An empty table is valid only when its published count is zero.

## Canonical order

The output assigns IDs in this order:

1. closure modules in deterministic leaf-first order.
2. strings by canonical byte value, with duplicate bytes sharing one ID.
3. records, fixed arrays, slices, and variants by module order and source-local ID.
4. globals by module order and source-local ID.
5. functions by module order and source-local ID.
6. forward code followed immediately by inverse code for each function.
7. optional proof, quantum, workflow, and extension records in their format order.

Dependency rank chooses a product. It never chooses output order.

## Emission pipeline

The linker shall:

1. validate every count, range, rank, identity, and relocation without mutating output.
2. compute exact section counts, lengths, alignments, and output length with checked arithmetic.
3. assign final string, aggregate, global, and function IDs into owned columns.
4. emit local-type and descriptor rows with final type IDs.
5. emit instruction records in closure order and rewrite only typed operands named by relocation products.
6. emit function descriptors from the resulting type and code offsets.
7. emit all remaining canonical sections.
8. emit the header and sorted directory after section facts are final.
9. clear every alignment byte and unused output byte touched by a reused buffer.
10. decode and verify the complete output before setting its length or publishing its identity.

Validation and planning precede the first output mutation. Final verification precedes visibility.

`LinkedContainer.w::canonicalContainerLength` owns complete aligned extent
measurement. It validates section windows without allocation or mutation.
`CanonicalProductEmitter.w::publishCanonicalProductContainer` checks caller
capacity, allocates one private byte buffer at that measured length, assembles
and semantically verifies it, then copies only the artifact extent. The region
retains the existing 16 MiB ceiling. Unused caller bytes stay unchanged.

The raw container assembler checks framing, not executable semantics. Its output
is private input to the semantic publisher. Rejection by the final verifier must
not leave a header, directory, code byte, or padding byte in caller output.

## Bounds

The first implementation admits:

- 512 local modules and 64 direct dependencies per module.
- 16 MiB of immutable source-local artifacts.
- 4,096 closure functions.
- 131,072 closure instructions.
- 4 MiB of linked instruction code.
- 16 MiB for the final canonical artifact.
- the existing WIP-0045, WIP-0046, and WIP-0047 table bounds.

Exceeding a bound traps before output mutation. These are recovery bounds, not language limits.

## Relocation rules

A local call adds the owning module's final function base to a validated source-local target. An imported call uses the exact callable identity selected in dependency rank. Aggregate construction uses the exact aggregate product identity and source-local row. Type operands use final descriptor-kind IDs. Result-slot, owner, loan, direction, and extension facts are verified properties and are not reconstructed from opcode folklore.

Unknown executable opcodes fail. `InstructionForms.w` remains the sole Wheeler-native operand-count owner.

## Evidence

Acceptance requires:

- local-call code bytes matching stage 0 after nonzero function-base rebasing.
- imported, qualified, ambiguous, and private-call fixtures.
- reversible forward/inverse and WIP-0041 result-slot fixtures.
- recursive nominal, aggregate-construction, ownership, and loan fixtures.
- two independently emitted artifacts comparing byte for byte.
- the complete physical compiler closure emitted from products alone.
- stage 1 compiling byte-identical stage 2.

The focused fixtures establish linker behavior. Complete physical compiler emission and stage equality close the self-hosting integration gate. Recovery promotion still requires the independent derivation described below.

## Recovery consequences

A linked native artifact does not set the bootstrap bit. Promotion still requires fixed-point and diverse-compilation evidence with provenance. No `wheeler.bootstrap.yaml` may be checked in before those facts exist.

## Implementation status

- [x] `CompiledBodyArchive.w` retains validated source-local artifacts under stable ranks.
- [x] `CountedFunctionProducts.w` publishes closure-wide function and instruction windows.
- [x] `LinkedInstructionCode.w` emits closure-ordered code and rebases validated local call targets by module function base.
- [x] Validated imported-target rows rewrite final function IDs atomically after local emission.
- [x] `CallableFunctionRows.w` maps callable and imported signature identities to unique final function rows with bounded open addressing. Duplicate or missing identities publish nothing.
- [x] `AggregateDescriptorRows.w` assigns per-kind final IDs in closure order and resolves stable module identity, kind, and source-type triples. Duplicate or missing products publish nothing.
- [x] `LinkedLocalTypes.w` checks source windows and carrier coordinates before packing each final type into two bytes. All 1,048,576 rows fit in 2 MiB. Tests cover the last row, all four aggregate tags, descriptor 4,095, malformed suffixes and untouched output. With 10 MiB of host storage, the serialized compiler links a two-module call byte for byte against stage 0.
- [x] `LinkedFunctionSection.w` emits exact function descriptors and final local-type rows after code and type extent validation.
- [x] [WIP-0505](WIP-0505-nominal-carrier-frame-coordinates.md) separates nominal carrier frame locals from serialized result-type prefixes. Complete type windows and reconstructed artifacts match independent oracles. Typed callees execute and rewind. This repairs local-type linking, not the missing source-to-artifact composition.
- [x] `LinkedStringSection.w` sorts and deduplicates counted ASCII bootstrap names. The final emitter selects names from the root manifest, functions, globals, nominal declarations, fields, cases, and proofs. Unreferenced rows map to -1. The physical link drops dependency class names and compares the whole file with the independent writer's encoding of the decoded program.
- [x] `CompiledStringProducts.w` validates source-local string directories, sorted ASCII names, exact extents, removes exact verifier-stub suffixes, and appends counted artifact ranges for linked emission.
- [x] `CompiledGlobalProducts.w` appends source-local global rows with split 64-bit initial values. `LinkedAggregateSections.w` emits final globals, records, arrays, slices, variants, cases, and fields. Descriptor-compatible source products and copied source-string products feed the same emitter without a temporary aggregate artifact.
- [x] `CompiledFunctionNames.w` retains closure string references and resolves final function-name IDs.
- [x] `LinkedManifestSection.w` binds an immutable `ModuleManifestProduct` through complete string and function windows. Source-local and linked emission share one manifest encoder. Final section emission no longer takes a root-artifact view.
- [x] `LinkedContainer.w` emits format 1.0 headers, sorted directories, eight-byte alignment, zero padding, and bounded optional section types.
- [x] The assembled container verifies its header, directory, extents, and padding before the caller publishes output length or identity.
- [x] `ArtifactDirectory.w` shares header encoding, directory checks and descriptor reads. Function and aggregate decoders stage every column before copying the active rows. The source proof writer merges names in order and shares certificate encoding with the linker.
- [x] `CanonicalProductEmitter.w` emits final semantic sections, returns an immutable section plan, and publishes a verified container in a separate lifetime after callers may drop large source and product windows. Artifact storage uses the measured extent and remains private until semantic verification passes.
- [x] The complete product-linked fixture passes `verifyLinkedArtifact` before output-length publication and then passes the independent stage-0 reader.
- [x] Both publishers stage the same verified artifact. The verifier checks descriptor extents before following calls, counts forward and inverse instructions, and checks each branch against its own body. Tests cover a 25th function, recursive references across 33 records, host output length, and unchanged artifact and identity buffers on rejection. The interpreter still admits at most 24 functions.
- [x] A local-call, global, and aggregate fixture flows through counted strings, globals, layouts, functions, types, code, manifest, and container emission and matches stage 0 byte for byte.
- [x] `CompiledProofProducts.w` rebases counted certificate names and subjects. `LinkedProofSection.w` emits canonical split arguments.
- [x] The complete reversible result-slot and optional proof product fixture matches stage 0 byte for byte.
- [x] The linked verifier accepts all 17 quantum and hybrid example artifacts from stage 0. It checks register widths, gate operands, coherent lifts, measurement order, workflow edges and circuit claims. The interpreter rejects each artifact before execution.
- [x] `NativeCircuitCompilationExampleTest` compares all 17 quantum and hybrid
  artifacts with stage 0. The linker ranks register and circuit names with
  the other names and emits the workflow and circuits before the claims.
  It binds circuit claims after function claims. Each subject keeps the ID
  from its own table. A short output buffer or false claim publishes no bytes.
- [x] The compiler appends claims in module and declaration order. It rebases subjects and copies qualified dependency names without changing any shared string. Three modules can each name a claim `Limit`. The executable matches stage 0 byte for byte. An invalid dependency or root claim leaves the caller output and publication metadata untouched.
- [x] A complete mixed-owner fixture applies validated imported relocation rows and matches stage 0 byte for byte.
- [x] `IdentityRelocationEmitter.w` resolves all relocation identities to final rows before changing one code operand.
- [x] The complete mixed-owner fixture uses that production boundary. numeric source targets select fixture identities but never final rows.
- [x] Physical callable signature identities feed the same complete pipeline.
- [x] `ExecutableProducts.w` links one primitive module at a time through the compiler entry. Each source-local instruction map distinguishes an absent import from a call to final function zero. Local calls add the module base. The final manifest binds the qualified root entry. Tests compare the whole executable and reject a short output without changing any byte.
- [x] `ExecutableLayouts.w` links original record, variant and enum declarations alongside primitive callables, globals and claims. The package entry matches stage 0 for recursive fields, equal names in separate modules, a type-only dependency and shared fixed scalar arrays. Both aggregate section writers check the complete byte window before writing and fit the 256-local frame.
- [ ] WIP-0049 publishes one source-local artifact for every physical compiler module.
  The retained subset already passes source-local comparison, counted framing,
  identity-based relocation, string/type/function emission, independent verification,
  and execution of its synthetic library entry. See the
  [status map](self-hosting-status.md) for the current evidence inventory. A valid
  subset container does not prove complete compiler emission.
- [ ] The complete physical compiler closure emits without dependency source.

## Classical proof products

`ClassicalProofProducts.w` owns the six counted columns and the admissible
argument domain. The classical intake and emitter accept generated inverse
(rule 1) and static step bound (rule 4), not a numeric interval of rule codes.
Rules 2 and 3 name quantum circuits. Rebasing those subjects by a function base
would change their meaning. They require circuit products before admission.

Inverse arguments are the two unsigned words encoding -1. Step arguments encode
a positive signed 64-bit value. Intake retains both words without narrowing and
checks the complete source string and function windows before rebasing either
coordinate. Emission checks every name, subject, rule, argument word, and output
extent before writing the count or the first descriptor. A malformed later row
cannot publish an earlier one. The counted limit remains 4,096 certificates.

These checks admit a claim. They do not prove it. The final artifact verifier
checks the actual composed function against the straight-line instruction rule,
its declared bound, and the final manifest limit. A valid source-local count does
not excuse a changed final body. Canonical publication still verifies private
bytes before touching caller output.

On `505312113`, adding `steps(local, 8)` to the complete product-linked fixture
traps in `appendCompiledProofProducts`. The repaired fixture retains both that
claim and its generated-inverse certificate, emits complete stage-0-identical
bytes, and executes and rewinds. Its native input is an immutable artifact, not
dependency source or a host `Program`.

`NativeClassicalProofProductsExampleTest` compares all 24,576 product cells, all
16,384 string-map cells, complete output prefixes and tails, and immutable input.
It covers nonzero rebasing, the last append row, first-excess windows, both
argument words, circuit and unknown rules, malformed later rows, and complete
accepted/rejected rewind and replay. Bounds up to `Long.MAX_VALUE` establish
retention and encoding only. Separate publication tests reject claims smaller
than the final instruction count or larger than the manifest limit without
changing caller bytes.

The physical archive check binds 450 modules, 2,131 constants, and 1,825 callables.
The selected physical-container and malformed-transport checks pass. The selected
527-function container keeps its prior byte identity. Those checks do not compile
all 450 source modules natively. Independently derived compiler archives and module
graphs agree, and a separately resolved and vendored consumer executes the new
argument-domain helper.

This does not lower source `steps` theorems. The source-proof owner still handles
generated inverses. WIP-0498 must join source theorem, scalar, nominal, and body
products before its intact mixed-member runner can use this boundary.

## Counted string names

`emitLinkedStringSectionAt` validates every name byte before sorting or publishing.
It caches the first sixteen bytes as two exact, zero-padded big-endian words.
Nonzero ASCII keeps their sign bits clear and places a shorter prefix before its
extensions. Equal words still require complete suffix and length comparison.
These are spelling bytes, not hashes.

Duplicate rows retain their original representative's source row. Later sorted
insertions cannot change that identity. Once ordering is final, each representative
receives its canonical ID. Duplicates read that ID directly. The second name search
and the unused fixed-width wrapper are gone. Both former wrapper callers use the
counted, offset-taking emitter.

The private four-column arena uses 524,288 bytes. Public limits remain 16,384 name
rows, 4,096 bytes per name, and a 1 MiB string section. A larger output buffer does
not widen the section limit. Caller rows and bytes change only after complete
validation and extent measurement.

`NativeCompilerLinkedStringBoundaryExampleTest` compares complete sections, all
three caller columns, output prefixes and tails, and small-case rewind. Cases
cross bytes 7/8/9 and 15/16/17, retain differing long suffixes, and deduplicate
names whose sorted positions move. Later malformed bytes and ranges, short or
long columns, and first-excess extents reject without publication. Eight restored
mutants expose lost prefix bytes, skipped suffixes, unstable representatives,
missing ASCII or dimension checks, early publication, and a widened section cap.

Separate history-free fixtures admit row 16,383 and the exact 1 MiB section, then
reject its first excess byte with enough caller backing. Large outputs use sparse
canaries while every byte is compared. These fixtures do not establish simultaneous
maximum occupancy, retained-history capacity, or maximum-size executable artifacts.

On identical inputs and a 1 GiB heap, the complete 64-name qualified fixture falls
from 1,245,878 to 917,967 transitions and rewinds fully. The repeated-name 16,384-row
fixture falls from 6,318,577 to 5,384,699 transitions without history. These counts
include fixture preparation. They are not tested program steps or evidence of
source-to-nominal artifact compilation.

The focused gate passes 55 JUnit identities. Three physical identities compare
111 selected source-module artifacts, 57 retained callable owners, the resulting
linked closure, malformed transports, and all 451 archive bindings. The parent
and changed string emitters produce the same complete 600,096-byte container from
the current retained transport. The independent reader accepts it and its synthetic
entry runs and rewinds. This is selected-owner linking, not whole self-hosting.
Current pins remain in tests and locks. The workspace emits 497 artifacts, and the
locked minimum-state consumer retains its artifact, coverage, seven steps, and
final state 7.

## Manifest products

`ModuleManifestProduct` retains the source-local program name and entry, program
kind, history word, and both step-limit words. Entry `-1` means no classical entry.
Only byte emission converts it to the format's unsigned sentinel.
`readCompiledModuleManifest` extracts these facts while an indexed artifact is
live. `SourceModuleProductArtifact.w` constructs its own product from retained
source-module facts. Neither route needs a template artifact to emit the manifest.

`emitCanonicalProductSections` takes the product instead of a root-artifact view.
The old artifact-taking interface and the separate source-module manifest writer
are gone. Other products may still borrow string, type, or instruction ranges.
They must copy those ranges before releasing their artifact storage.

On clean `13f7622f9`, the old emitter accepts a negative function base and emits
entry 0 instead of rejecting the alias. It also accepts a root string window
extending beyond the closure. Both probes publish a 24-byte manifest section.
These are section-binding counterexamples, not accepted executable artifacts.

`writeModuleManifestProduct` checks every field and the complete destination
window before writing. Binding checks the whole root string and function windows,
not merely the selected name and entry. It validates bounds before addition.
The existing 16,384 strings, 512 modules, and 4,096 closure functions remain fixed.

`NativeCompilerManifestProductBoundaryExampleTest` checks exact words, nonzero
rebasing, absent entry, last coordinates, first excess, malformed directories,
noncanonical columns, preserved output tails, and complete accepted/rejected
rewind. It releases the captured artifact before emitting retained facts. Complete
output buffers and every binding cell are compared. Six restored mutants expose
late word validation, an early interior write, negative function bases, incomplete
string windows, changed absent-entry coordinates, and lost upper step bits.
Unsigned word tests prove encoding only. The final verifier still owns executable
limits and entry semantics. No runtime bound is widened.

The restored patch passes 154 isolated JUnit identities and eleven integration-only
identities, 165 distinct tests. The physical run takes 12m04s. It checks the small
function-closure transport, callable-free source emission, 29 imported entry
targets, and all 451 archive bindings. It is not complete physical compiler
emission. The compiler archive is 3,384,034 bytes with SHA-256
`c41fca33302e49af63deba1f69d316aaa5ebaa7eb8f286829eff8c14643a4acc`.
Graph validation takes 88,852,766 transitions under the unchanged 89-million
ceiling. All 713 canonical package inputs match the measured files.

The fresh workspace emits 497 artifacts. Locks, source and formatter gates,
proposal and link checks, five main-root API checks, and site rendering pass.
The locked minimum-state consumer retains its 568-byte artifact, 772-byte coverage
report, seven tested steps, and final state 7. These checks close the manifest
handoff, not the nominal source composition or physical compiler emission required
by WIP-0054. The intact mixed-member runner still rejects in
`compiler_core::requireMinimalProgram`.

## Container publication regression

On `9094e2dae`, invalid instruction bytes trap after the semantic publisher has
already overwritten caller output. The complete-buffer regression finds `87`
(the first magic byte) where the caller left `23`. A zero publication flag does
not make those writes private.

`NativeCompilerCanonicalPublicationExampleTest` checks every output byte and all
192 directory cells. Invalid code, entry, local types, and proof subjects reject
without publication. Bad ranges, counts, and short capacity reject before artifact
allocation. Accepted scalar and nominal/reversible artifacts match independent
bytes, execute, and rewind. Reused output tails remain unchanged. Accepted and
rejected publisher executions also rewind completely.

`NativeCompilerContainerLengthExampleTest` measures the last aligned byte under
16 MiB and rejects the first excess byte without allocating or changing inputs.
It reuses section ranges to isolate extent arithmetic. It does not claim a
maximum-size semantic artifact. Five restored mutants expose omitted semantic
verification, an early interior write, late capacity checking, capacity-sized
allocation, and a widened container limit.

The restored patch passes 50 distinct isolated JUnit identities and nine
integration-only identities, 59 total. Physical linker and archive checks pass
in 8m11s, following 29 imported entry targets and binding all 451 archive modules.
The compiler archive is 3,381,221 bytes with SHA-256
`4bb57f10ef7680ed6746219eeccc87e1ebb2003dd1333230fbb24a6f1bd9fbc3`.
Graph validation takes 88,823,335 transitions under the unchanged 89-million
ceiling. All 713 canonical package input hashes match the restored files.

The fresh workspace emits 497 artifacts. Canonical locks, source and formatter
gates, proposal and link checks, the five published main-root API checks, and
site rendering pass. The locked minimum-state consumer retains its 568-byte
artifact, 772-byte coverage report, seven tested steps, and final state 7.
These are local checks. The unfinished member-front overlay's intact nominal
runner still fails in `compiler_core::requireMinimalProgram`.

## Rejected alternatives

**Concatenate canonical sections.** Source-local IDs and offsets overlap. Canonical fragments do not compose by byte concatenation.

**Patch stage-0 output.** That retains stage 0 as the linker and provides no native construction evidence.

**Decode into host objects.** Java objects are replaceable infrastructure and allocation order is not identity.

**Flatten source before emission.** That discards the product boundary and fails the purpose of WIP-0044.
