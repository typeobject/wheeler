# Wheeler compiler

This package owns the Wheeler-written scanner, compiler, verifier, codecs, and
package driver. The Java seed lives in [`../bootstrap/stage0`](../bootstrap/stage0).
Examples consume this package through exact locks. They do not carry compiler
copies.

The compiler rebuilds its complete locked package on the bootstrap VM.
The [cold build](../docs/public/reference/bootstrap.md#reproduce-the-compiler-from-source)
compares the original bytes of both stages, a separate ECJ derivation and a
third stage built with stage 2. Ordinary workspace builds still use stage 0.
The [status map](../docs/internal/proposals/self-hosting-status.md) owns current
coverage, identities, and open promotion requirements.

## Source ownership

All paths below are relative to `src/main/wheeler`.

| Path | Responsibility |
| --- | --- |
| `lexer` | Bounded scanning and UTF-8 coordinates |
| `compiler/frontend` | Token, structure, body, and statement products |
| `compiler/syntax` | Statement and call shapes |
| `compiler/resolution` | Typed locals, calls, operands, and scalar constants |
| `compiler/ir` | Types, statements, opcodes, instruction forms, and proof identities |
| `compiler/backend` | Local types, strings, control flow, returns, and encoding |
| `compiler/verification` | Check-before-publication artifact validation |
| `compiler/packages` | Package manifests, names, paths, semantic versions, and canonical layout |
| `compiler/closure` | Counted archive intake, module binding, scheduling, and publication |
| `compiler/closure/products` | Callable signatures, source ranges, and compiled products |
| `compiler/closure/layouts` | Aggregate, ownership, statement, loop, and local-type products |
| `compiler/closure/bodies` | Canonical function and instruction decoding |
| `compiler/closure/linking` | Counted relocation and canonical container emission |
| `compiler/graphs` | Executable owner classification for closure planning |

`compiler/Core.w` lowers and verifies a single source. `compiler/Driver.w`
provides the library API. `MinimalCompiler.w` takes one binary input and a
caller-owned output buffer. It publishes the verified artifact length.
A header query (`0xfffffffc`) returns module and import byte ranges for
up to 512 original files. It uses the same scanner and header checks as
source compilation. The query leaves the artifact verification flag clear.

The first four bytes give an unsigned little-endian selector. Zero selects
one strict UTF-8 source in the scalar profile. `0xfffffffe` selects one to
eight typed sources. A lone class can omit the module header and keep bare
names for its functions and nominal types. `0xfffffffd` links one to eight
named modules as a library. The linker rejects any declared entry and adds
one inert `$library` after all declared functions. Each source can occupy
up to 32,768 bytes. A length from 1 through 16,777,216 selects the package
archive followed by its rooted module manifest. `0xffffffff` selects a tool
and one locked leaf library. See the [binary input layout](../docs/public/reference/bootstrap.md).

Bit 31 of the tool archive length selects packed classical frames. Clear that
bit before measuring the archive. The selector occupies byte 3 in an ordinary
frame and byte 7 after the locked marker. Zero still selects a single source.

Package calls admit records, variants, arrays and slices alongside scalars and
storage loans. Fields can refer to local types, direct public imports and fixed
scalar arrays. The body compiler resolves each field in the declaring module.
Only the root can carry globals.
Dependencies can declare claims on their own functions. The linker qualifies
their names as `module::claim` and keeps root claim names bare.

`wheeler.package.yaml`, its lock, and workspace sources define the closed build.
Generated `vendor/` trees belong to exported offline bundles, not source control.

## Counted archive route

`PackageFrames.w` checks the lengths and lock digests. `CompilerInputs.w`
opens each archive and graph through `openPackageWindow`. The archive stays
in the original input loan. The graph parser uses a temporary copy and moves
name and digest coordinates back into the input before it releases that copy.
The compiler entry and physical tests share these checks:

1. `ArchiveSources.w` validates sorted paths, the outer identity, and every entry
   digest before publishing path and data ranges. It admits 1,024 archive entries.
2. `ModuleManifest.w` parses the canonical bootstrap graph, checks binding,
   rejects cycles, and proves rooted reachability. Graph storage admits 512 local
   modules and 3,072 imports, independently of archive capacity.
3. `ArchiveModuleSources.w` joins each module's source path and identity to an
   exact archive range. `PackageTarget.w` matches the profile, root and complete
   set of selected Wheeler files for the `compiler` tool or library target.
4. `ClosurePlan.w` checks each source header against the module name and every
   import in the manifest. It keeps the manifest walk's dependency order,
   records the import windows and classifies executable owners. `ActiveSourceSlots.w` provides
   eight generation-checked 32,768-byte leases and destroys bytes on release.
5. `ModuleSymbols.w` and the symbol owners publish scalar declarations and
   direct-import values. Callable products retain exact signatures, body ranges,
   effects, parameter types, and loan modes without keeping dependency source.
   `SourceCallableFrontProducts.w` stages those coordinates through shared member,
   modifier, parameter, and type fronts. Its scratch may change on rejection.
   `ModuleSymbols.w` and `ModuleCallables.w` share the lease and import checks
   in `DeclarationInputs.w`. Each pass reuses one set of scanner columns and
   publishes only after every source in the closure passes.
6. `ExecutableBodies.w` reads the original callable ranges and appends code,
   descriptors, local types, globals, names and proofs in declaration order.
   Imported constants and signatures come from the catalog. A body never
   includes a copy of a dependency or a generated signature stub.
7. The linker resolves stable callable and aggregate identities, rebases code
   and type windows, deduplicates strings, and emits a verified canonical
   container before publishing its identity.

`LockedPackages.w` resolves the tool's external names in the library graph.
A reverse pass over the library order marks transitive imports. The linker
assigns rows only to those modules and the direct imports, leaving unrelated
library members out of the executable. The combined graph still has room
for 512 modules and 3,072 imports. A fresh walk from the tool root places
library functions between local functions in header order. Each signature
uses the digest of its own package, even when the library function comes first.

Every package uses `ExecutableCompiler.w`, even a single module or a root
that imports only constants. `CallableInputs.w` assigns function IDs in import
order, visiting each dependency before its caller. `ExecutableCompiler.w`
compiles one module at a time. `BodyCatalog.w` indexes names by kind and
restricts lookup to the current module and its direct public imports. Both
local and imported calls use the final function table. The last module binds
the executable entry. `ExecutableProducts.w` sends the completed windows to
the canonical section writers.

`ModuleCallables.w` counts named types separately from functions. Before body
compilation, `ExecutableLayouts.w` reads each module that declares a type or
uses one in a signature. This includes dependencies with no functions and
callers that use only imported types. Fields and signatures search the same
local declarations and direct public imports. A qualified name selects its
module first. A public signature cannot expose a private type.

`ExecutableTypes.w` merges array and slice references with fields in source
order, including types first seen inside a body. `AggregateDescriptorRows.w`
gives equal structural types one final ID across modules. The linker qualifies
descriptor names after lookup. Fields and cases keep their local names. The
index publishes callable availability only after every result and parameter
has its final type.

`BodyFrame.w` binds original tokens to types and locals. `BodyExpressions.w`
evaluates operands in source order. `BodyCalls.w` then assigns contiguous
argument or constructor slots. `BodyStatements.w` places branches, loop exits
and match arms relative to the function. A reversible update uses an immediate
so its inverse can reconstruct the operation without reading a temporary.
A method name or an opening brace after `reverse` starts an inverse call.
A local named `reverse` still accepts assignments and updates.

The typed linker preserves `coherent rev` on argument-free void methods.
It emits the same inverse layout as `rev` and sets both descriptor bits.
The verifier checks both streams for constant updates, coherent calls and
returns. An ordinary caller can still call a coherent method.

A single `quantum` or `hybrid` class uses the typed executable frame.
`QuantumMembers.w` indexes registers, circuits and claims before call lookup.
`CircuitOperations.w` binds operands and `GateAngles.w` rounds phase literals
once to binary64. `QuantumProducts.w` expands same-register unitary calls
with a stack of return cursors. `SourceWorkflow.w` emits the entry effects.
The linker ranks names across all sections and keeps circuit IDs separate
from function IDs when it writes claims.

`QuantumVerifier.w` checks linked workflow and circuit sections after the
function pass. It tracks measured qubits and result slots per circuit.
`CircuitProofs.w` checks adjoints and cancels adjacent inverse pairs before
comparing two unitary bodies. Interpreter admission rejects these artifacts
because the classical entry skips the workflow.

`PackedFrame.w` shares typed literals and safe reads in ordinary functions.
It remaps branch targets and preserves loan transfers, argument windows and
result pairs. A step proof must hold before and after packing. Reversible
functions keep their source layout and adjacent inverse code. Both layouts
use the same artifact format and the same 256-local source frame.

`ArtifactDirectory.w` shares the format 1.0 header between the core and linked
writers. Product readers check all directory rows before using a section. A
bad final instruction or variant leaves earlier caller rows unchanged.

A proof can share its name with a field or global. `SourceProofStrings.w`
sorts proof indices and merges them with the forward string table. The merge
assigns one ID per name and keeps certificate subjects in declaration order.

The final string table includes only names that the linked program uses.
Source-local artifacts name their own classes and synthetic library entries.
Those names drop out when no final descriptor or manifest refers to them.
The physical link checks every byte against a fresh stage-0 encoding of the
decoded program. This checks serialization of the selected products.

`LinkedFunctionSection.w` packs each type into two bytes while the next
module compiles. Twelve bits hold the descriptor ID and four hold the kind.
A zero kind selects primitive codes 1 through 14. The full table takes 2 MiB
of the VM's 32 MiB store. The writer restores each four-byte type word when
it emits the function section.

`verifyArtifact` checks programs for the Wheeler interpreter. Its function
array holds 24 entries. `verifyLinkedArtifact` reads descriptors directly
from the final byte stream and checks the linker's counted windows. Both
paths check all descriptor extents before following calls and enforce the
same 256-local frame. The linked entry may set its host output length.
Both the plain and identity publishers verify private bytes before changing
any caller byte.

A source window remains bounded at 32,768 bytes and 4,096 scanner tokens.
`StructuredSourceTargets.w` owns imported-target buffer checks so the structured
orchestrator stays inside that token arena. Archive entry, graph, token, type,
frame, code, and artifact limits are separate contracts.

### Structured products

`StructuredSourceModuleCompiler.w` checks the caller's signature and output
columns before allocating scratch. `StructuredBindings.w` resolves calls and
frees the full name index. `StructuredFrames.w` maps source values to locals.
`StructuredEmission.w` measures calls before laying out loops, then places
relocations using the final loop widths. The compiler publishes relocations
only after checking the artifact and any inverse bodies.

`SourceStatementProducts.w` owns callable statement ranges and balanced block
trees. `Tokens.w` pairs delimiters once per scan so statement and aggregate
walks can skip complete child groups. `StructuredSourceCoordinates.w` orders
the block rows by callable and ordinal for both frame planning and code
placement. Both passes check that source offsets increase. `StatementFrames.w` measures each initializer before its destination
enters scope. These passes publish only after the last statement succeeds.

`DirectStatementProducts.w` visits root statements in source order. The
writer stages ten buffers in 725,504 bytes. It publishes code, types,
call destinations and frame widths only after the last root succeeds.
`RootInstructions.w` binds one scalar expression for a declaration, return
or assignment. A separate writer handles buffer operands.

`GuardedReturns.w` joins a one-arm `if` to its single `return`. A bare Boolean
takes one local and a comparison takes three. The child starts in the next
local. A call predicate must cover the whole condition and can guard a
literal or constant return.

The direct writer makes both scalar branches point just past the guard.
`CallableCode.w` adds the current function's instruction count as it copies
the guard. That count includes earlier calls and complete loops. Neither
branch depends on the order of the product tables.

`LoopScalarRelations.w` binds operands after the scalar parser checks the
complete declaration, assignment, assertion or nested predicate. The loop
writer accepts a single load for an update. It rejects trailing tokens
before the first operand can stand in for the whole expression.

`StructuredSourceCoordinates.w` maps named values after the compiler knows
the width of every statement. Calls, loop conditions and loop bodies read
the same slots. `PhysicalLoopBodyProducts.w` takes each nested guard's base
from the statement plan. It maps the local bytes in a buffer operation
without changing the borrow flags or literal index offset. A late failure
leaves the body and guard tables untouched.

`CallableSourceComposition.w` reuses the private statement index to place
frame types. It counts rows per callable and requires one type for each
local in that range before publishing any bytes.

Aggregate owners keep nominal identities,
resolve constructors and projections, and splice aggregate instructions into
primitive body products. Temporary scalar carriers are not final nominal types.
Their frame-local coordinates exclude the optional serialized result-type word.
The final type linker preserves that result prefix and rejects carriers outside
the actual frame. Type-linker artifact and execution checks do not assemble the
complete nominal source compiler. The aggregate adapter now obtains claim-free
primitive code through shared callable fronts and the counted archive compiler.
WIP-0516 still requires original claim and global binding, coordinate joins, and
native frame extraction. The outer runner handoff remains separate. Carrier
rewriting uses private rows until composition succeeds. Value binding and
operation resolution have separate bounded phases. The adapter validates every
output backing before owned staging allocation and constructs its report before copying
caller outputs, including carriers, artifacts, identities, and supplemental code.
Its calculated workspace reserves 2,268,704 bytes with 39 lifetime buffer IDs.
The counted compiler borrows the selected carrier window without an additional
exact-source allocation. The remaining adapter frame still exceeds 256 locals.

The counted archive compiler accepts an empty qualifier from the shared source
front. Class-only sources retain bare callable and claim names. Named modules
retain `module::callable`, and library intent still adds `$library`. Empty ranges
receive the same backing and endpoint checks as nonempty ranges. This removes
the naming prerequisite for the aggregate adapter's counted primitive call.
The compiler verifies up to 64 descriptors per module, including imported
stubs and the synthetic library entry. The interpreter can load 24 functions.
Block comments use the existing scanner input bound rather than
a separate 256-iteration cap. Local target binding walks the complete qualified
name using `256 + 2 + 256` bytes, not the bound for one component. Both the module
qualifier and callable identifier still have independent 256-byte limits.

`SourceAggregateProducts.w` walks class members and resolves field types after
all declarations have names. Enums use lexical tag order. Variants use declaration
order. Fixed arrays share a row by element type and length. A module can have 64
aggregates, 128 cases and 256 members. Each copied name fits in 256 bytes.
The counted layout pass validates every child window before appending any row.

`SourceAggregateOperations.w` pairs delimiters and visits expressions as they
close. In `new Box(slice(values, 0, 2)[1])` the slice comes first, then the
index, then the constructor. This gives every argument its final owner without
sorting or copying the operation tables. The frontend still needs to join
these products to the complete nominal executable.

Imported nominal source writers share checked generated names and declaration
fragments. A complete temporary type-ID window must fit below its kind tag.
Invalid selections, kinds, or extents change no caller byte or projection cell.
The standalone writer inserts before class close. Reference rewriting inserts
before first use. Their shared fragments remain temporary scaffolding.

Call matching preserves local shadowing and rejects ambiguous imports. Qualified
calls restrict matching to the written dependency. Parameter types, loan modes,
results, effects, and public visibility must agree. Imported relocations resolve
before code mutation. Verifier stubs stay outside retained callable products.

The compiler checks dependency indices before sorting the full 32-byte
identities. Equal identities fail even across import ranks. The compiler then
groups the sorted rows by header rank. After call resolution, a single map
keeps the local prefix and assigns each called import one descriptor in that
order. Repeated calls share the descriptor.

Product owners stage private work and publish measured rows and bytes, not entire
capacity-sized arenas. The final semantic publisher measures the complete aligned
container before allocating artifact storage. It verifies private bytes before
copying them to caller output. Invalid code, types, or proofs leave every caller
byte unchanged. Raw container framing alone is not semantic verification. These
checks do not establish native lowering for every compiler body.

Counted classical proof products retain generated-inverse and static-step claims,
including both argument words. Circuit rules do not belong in a function-subject
table. Intake validates complete rebasing windows. Emission validates every row
before writing. Final verification checks the actual body and manifest limit.

Constant declarations and exact expression ranges share one precedence parser in
`ConstantExpressions.w`. Range callers can use counted scalar products without
dependency source. A valid result consumes its entire token window. Split `=`
bytes do not become equality, and malformed windows reject before allocation.
`SourceClassicalProofs.w` uses that evaluator to bind source `inverse` and `steps`
claims against scoped constants and local callable products. Member fronts locate
actual declarations, including when unrelated bindings are named `theorem`.
Five source columns retain copied name ranges, rule codes, local subjects, and
full signed arguments. Two separate origin columns retain modifier-inclusive
source byte starts and lengths through each terminating semicolon. Invalid
batches leave all caller names, semantic rows, and origin rows alone.
The compiler generates an inverse for each reversible declaration. An ordinary
helper or entry in the same module keeps its forward body and function ID.
Several named claims can describe one inverse. The declaration also works
without a claim.
`ClassicalSourceProductArtifact.w` consumes the same table, emits either classical
rule, preserves both argument words, and deduplicates proof names against existing
canonical strings. Final private-container verification precedes publication.
`SourceClassicalCoverage.w` binds both rules against the same local effects.
The archive boundary validates every detached scalar row before reducing body
columns. `ConstantProductSchema.w` defines the seven-column packet, and
`ScopedConstantProducts.w` detaches both names and module qualifiers without
changing scalar facts. The complete packet remains available to proof binding.
Claim-free ordinary modules reuse private scratch without new owned buffers.
The native test runner sends the selected entry and up to seven imports to
`compileSourceSet`. Each source keeps its own byte range. Module headers
bind the graph before the typed compiler emits bodies in dependency order.
The mixed-member test checks the original step claim against those bodies.

The same source-claim owner erases only validated claim origins from a private
same-length source copy. Whole-batch range and UTF-8 boundary checks precede every
write. The caller keeps the original claims for final nominal verification. A
primitive placeholder can pass a bound that actual nominal code fails. Neither
binding nor origin projection decides that bound.

`SourceGlobalProducts.w` binds up to eight declared signed states from that
complete scalar packet. `SourceGlobalSchema.w` separates declaration coordinates
and values from canonical name IDs. Callable and callable-free archive paths
share name ordering and emit every global before final-container verification.
Class, callable, and global names receive their actual canonical IDs, including
shared class/global/proof spellings. Invalid later states preserve publication.
[WIP-0506](../docs/internal/proposals/source/WIP-0506-native-source-global-products.md)
records the declaration products, calculated workspace bounds, and focused evidence.

`DirectScalarRelations.w` binds declarations, assertions, returns and
assignments. A local constant hides an imported name only in the bare-name lookup.
Qualified uses search the full packet. A Boolean keeps its type even when its
bits equal a signed constant. Reversible returns fill the slot directly from
a constant or a preserved parameter.

`DirectBufferOperands.w` binds buffer names, signed locals and literals.
`DirectBufferProducts.w` uses the same layout as the frame planner for indexed
reads, `bufferLength`, `utf8Scalar`, `utf8Width`, `set`, `setByte` and
`setOutputLength`. The last operation takes a mutable bytes loan and a signed
length. A compiled entry can publish a prefix of the caller's output buffer.

`DirectScalarStores.w` resolves an assignment to a frame slot or a global
ordinal. It evaluates the right side before changing the target. A local
update reuses its slot. A global update loads the old value into the next
temporary and stores the result back. Signed values admit `+=`, `-=` and
`^=`. Boolean values admit `^=`. Both types admit `=`. The encoder checks
the entire byte and local range before writing the first operand.

[WIP-0509](../docs/internal/proposals/source/WIP-0509-root-scalar-global-locations.md)
records that root boundary. Access-time shadow rejection is not full scope
admission. Root assertions now use the same scalar locations and value emission.
Their fronts reserve one scalar local or two operands plus a comparison result
without early local-only binding. The instruction owner checks Boolean types
and complete byte/type windows before writing. Literal-left comparisons preserve
load order, and false predicates remain executable `EXPECT_TRUE` instructions.

[WIP-0510](../docs/internal/proposals/source/WIP-0510-root-scalar-assertion-products.md)
records this assertion join. It removes the root loop-opcode adapter and reduces
the direct arena by 163,840 bytes and one buffer. Root signed call results
now store through the same declaration ordinals. They reserve argument evaluation
and ABI transfer locals plus one result, without a synthetic destination local.
[WIP-0511](../docs/internal/proposals/source/WIP-0511-counted-call-global-destinations.md)
tracks that join. Counted imported targets carry signature stubs and identity
relocations without dependency source. Final native global-instruction linking
remains separate.

[WIP-0512](../docs/internal/proposals/source/WIP-0512-root-global-literal-assertions.md)
retains declaration-name source coordinates to select canonical global/literal
assertions. A preceding state declaration selects zero-local `EXPECT_EQ` for an
exact right-hand signed literal. Later states and nonliteral predicates retain
their generic scalar code. Both paths validate complete windows before publication.

[WIP-0513](../docs/internal/proposals/source/WIP-0513-immutable-source-lease-ranges.md)
removes temporary archive buffers from source-lease publication. The scheduler
uses seven buffers for two or 512 owners. Symbol and callable intake retain only
the active-source copy needed for scanning. This addresses lifetime-buffer
exhaustion in the selected physical check without increasing VM limits. The
original physical selection and all 52 hosted bootstrap jobs pass at `3b32e73f2`.
No checked source set or VM limit changed.

Counted archive compilation now takes an explicit package target kind.
[WIP-0514](../docs/internal/proposals/source/WIP-0514-counted-executable-entry-products.md)
binds one ordinary executable `main` from the complete callable/signature window.
The selected body emits `HALT`, and its manifest uses the actual callable ordinal.
Executables omit the synthetic library name and descriptor. Libraries retain both.
Entry and helper claims verify against composed code before artifact publication.
Imported targets still cross the boundary as signatures and identity relocations,
not dependency bodies. Native retained instruction linking remains separate.

[WIP-0515](../docs/internal/proposals/source/WIP-0515-manifest-selected-entry-verification.md)
removes last-function assumptions from native entry, call, and proof verification.
One IR owner defines the six canonical host-loan shapes used by source binding
and bytecode verification. Entry position does not weaken call or proof checks.

Global conditions, nested accesses, nominal/entry composition, and source-independent
instruction relocation remain open in
[WIP-0507](../docs/internal/proposals/source/WIP-0507-native-source-global-access-products.md).

The scanner owns source whitespace rather than requiring each frontend to filter
trivia. Tabs, carriage returns, and admitted Unicode separators split tokens.
Nonbreaking spaces do not. A carriage return terminates a line comment, so a
following source claim remains visible to binding and absence checks. ASCII
classification does not enter the Unicode whitespace helper. Native tests compare
the complete code-point domain with the host predicate and rewind the ASCII path.

`ModuleManifestProduct` carries root name, entry, kind, and limit words without a
borrowed artifact. Source-local emission and final linking share one checked
manifest encoder. Final section emission no longer rereads these facts from a
root artifact. Other retained byte ranges still need their owning storage until
copied. Complete nominal body composition remains open.

### Retained calls

Ordinary root and loop calls admit zero through 64 ordered arguments.
`SourceCallScalars.w` binds signed and Boolean literals, scoped constants and
state reads. The call writer evaluates each argument before copying the result
into the parameter window. Literal bits and global ordinals live in the operand
column. A separate tag keeps every signed value available, including `-1`.
Named frame values carry a defining row and offset. UTF-8 and byte-view loans
and mutable byte, word, region and map loans keep their types. Qualified imported initializer,
void, and forwarded-result calls pass. One complete statement window owns the
call width. Unsupported expression tails reject rather than disappear from the
artifact.
`compiler/closure/layouts/source/calls/SourceCallArgumentLayouts.w` owns 256 calls and two
32,768-word argument tables. Each column holds 16,384 arguments. Binding, final
returns, typed layout, code planning, loop emission, and imported stubs use the
same profile.

Argument 65 or a mismatched type rejects before publication. Filling the
argument tables does not prove simultaneous admission at every other capacity.
Generated inverses still reject argument-bearing calls. Their transfer and
cleanup inverses remain open work. This profile does not widen the separate
bounded helper compiler below.

### Package-manifest composition

`compiler/syntax/tokens/words/SourceWords.w` classifies 92 fixed source words by
exact, length-bearing ASCII lanes. `Tokens.w` checks token-column windows before
projecting those ranges. Keyword, Boolean, primitive-type, intrinsic, and native
test-metadata consumers no longer use token hashes. The 15-byte vocabulary
limit does not shorten identifiers or source leases. Constant-prefix admission
rejects unindexed fields before declaration-name publication and consumes every
leading state declaration.

The test runner uses `SourceMemberFronts.w` to find each declaration and skip
its body. `SourceNominalNames.w` resolves record and variant names for both the
runner and the compiler. Discovery checks types before filtering tests by tag.
[WIP-0498](../docs/internal/proposals/WIP-0498-native-test-member-front-admission.md)
tracks the remaining work to compile a selected test that constructs a variant.

`compiler/packages/manifest/words/PackageManifestWords.w` classifies fixed words by exact
length and two base-128 ASCII lanes. Token policy projects scanner ranges into
that owner. Keys, kinds, Booleans, schema version, and canonical layout share its
word codes. Polynomial hash aliases no longer impersonate canonical spellings.
Unknown words return zero. The twelve-byte vocabulary bound does not limit names,
paths, quoted values, or the language's identifiers. Lock, workspace, and snapshot
readers reuse these codes through `wheeler.packages.metadata_tokens`. Their
format-specific negative codes do not widen the compiler's fixed vocabulary.

Dependency and capability entry products own capacity checks, complete field
validation, adjacent ordering, and row publication. They return the next count
only after writing a complete accepted row. Malformed fields take precedence over
ordering. Exhausted capacity rejects before candidate work.

`compiler/packages/manifest/target/source/PackageManifestTargetSourceCollection.w` owns
source-list traversal, strict selector ordering, row publication, and existential
root coverage. Its eight-argument product admits a nonempty collection of at most
1,024 selectors. It returns the next absolute source-row index or `-1`. A rejected
collection may retain admitted row prefixes, but the parser commits no count.
The first excess selector is not published.

`PackageManifestTargetAdmission.w` joins the head, optional module, source list,
and test tail. It returns the validated test-key coordinate or `-1`. Explicitly
empty lists reject. Nonmodular targets may omit sources. The parser derives row
fields from admitted coordinates, without `TargetParse` or another result carrier.
It still owns target capacity, adjacent ordering, publication orchestration,
allocation, collection iteration, and complete manifest publication. Those
remaining composition tasks belong to
[WIP-0049](../docs/internal/proposals/WIP-0049-bounded-native-source-product-compilation.md).

## Bounded recovery compiler

The earlier bounded compiler remains a separate recovery and differential
profile. Its limits are not the retained source-product limits.

- One class may contain an entry or an entryless helper table. Libraries emit
  the canonical unqualified `$library` halt entry.
- A table admits at most twenty-three helpers and sixteen primitive parameters
  per signature. Entry and helper bodies admit at most sixty-four statements.
- Scalar value calls, void calls, and final forwarding calls admit their tested
  forms through seven arguments. Eight arguments reject on this route, even
  though signature storage has sixteen slots.
- Signed call assignments with zero through seven signed arguments may target
  an existing signed local or the single class-state slot. Wrong-type and
  duplicate local names prevent global fallback. Scalar helper tables retain
  that state, its initial value, and its canonical name through entry emission.
- Direct signed `<` assertions admit literal or folded constant values, prior
  signed locals or parameters, and the class-state slot on either side. Each
  operand keeps a full signed word and its own origin. Three temporaries and
  four instructions preserve left-to-right evaluation. False assertions compile
  and trap before later mutation. Other comparison expressions remain separate
  lowering work.
- Calls preserve exact primitive types and use canonical moves or reborrows.
  Narrow buffer, UTF-8, map, allocation, freeze, and destruction forms have
  dedicated typed resolvers. Unsupported forms publish no artifact.
- Signed fixed-array parameters admit lengths one through sixty-four, with at
  most sixteen distinct descriptor lengths.
- A contiguous block of at most 256 signed or Boolean constants may surround
  optional state but must precede helpers or the entry. Checked evaluation
  admits forward references. Cycles, unknown names, type errors, and arithmetic
  traps reject. Evaluation is bounded at 4,096 steps, sixty-four dependency
  levels, and thirty-two parenthesis levels.
- Narrow reversible signed helpers emit exact result-slot calls, forward and
  inverse bodies, and proofs. This does not provide general inverse lowering.

`Core.w` drops the token tables as soon as the parser has saved the source
ranges. It measures each helper before writing the section directory. The
same calculation drives the function descriptors. Code offsets count bytes
and type offsets count words. A helper with a result adds one type word before
its locals. Each function in `Core.w` fits the interpreter's 256-local frame.

`frontend/LocalOpcodes.w` measures the two argument windows for each scalar
call. The first holds evaluated arguments. The second holds the values or loans
that the callee receives. `backend` writes both windows in argument order and
places the result after them. The instruction writers check each complete
window against the opcode form and output length before writing its header.

`frontend/helpers` reads each parameter once. Name lookup sees the parameter
markers before the body statements. Calls and code generation use statement
indices starting at zero. The entry reuses the start table once the helper owns
its opcode and operand columns. `HelperBody.parameterCount` and the saved type
column drive the function descriptor.

The parser adds each helper to the head of an immutable list. Resolution reads
the complete list so a call can refer to a later helper. `declaredHelper` counts
back from the last declaration to recover the function ID. The string writer
compares each pair of names once and gives the larger name one more rank.
String order therefore leaves function IDs alone.

`wheeler-conformance` owns the old one through seven import frame and its
source linker. `NativeModuleCompiler.w` reads the frame. `NativeCountedClosure.w`
feeds the same executor from a package and its module manifest. The tests
compare both library and executable outputs with the compiler's typed source
windows and stage 0. Neither compiler target imports the fixture executor.

## Verification

Run commands from the repository root with the supported JDK on `PATH`.

```sh
./bootstrap/gradlew -p bootstrap :examples:test \
  --tests '*NativeCompilerPackageManifestSourceCollectionExampleTest' \
  --tests '*NativeCompilerArchiveNamesExampleTest' \
  --tests '*NativeCompilerDeclarationNamesExampleTest' \
  --tests '*NativeCompilerEmptyArchiveNamesExampleTest' \
  --tests '*NativeManifestExampleTest' --no-daemon
```

These focused tests exercise exact row cells, rejected publication, diagnostics,
capacity boundaries, rewind, and bound archive names. Name tests check complete
callable and callable-free artifacts, untouched declaration columns, and rejected
name ranges without an archive traversal. The combined physical test
also compares the complete coordinate artifact and relocated collection/tail
bodies against independent stage-0 compilation:

```sh
./bootstrap/gradlew -p bootstrap :examples:closureEvidenceTest \
  --tests '*NativeCompilerPackageManifestTargetAdmissionPhysicalProductExampleTest' \
  --tests '*NativeCompilerPackageManifestWordsPhysicalProductExampleTest' \
  --no-daemon
```

`wheeler test wheeler-compiler` runs the native package suite through the Wheeler
runtime. The package targets own its discovery and case identities. The separate
closure-evidence task compares selected physical artifacts and complete callable
bodies, links them, verifies the resulting executable, and checks execution and
identity. Run the full physical closure when compiler changes require that
integration evidence, not after every helper edit.

Changed source identities require graph/archive pin and dependent-lock updates.
Source length, header, layout, syntax, instruction-registry, documentation, and
package-portfolio gates remain required. Test fixtures and locks own exact pins.
This README is not a second evidence ledger.

## Promotion

The fixed-point check runs `wheeler.compiler.main::main` with the locked
package frame and compares the whole artifact. Promotion also requires
example and diagnostic parity, reviewed derivation and provenance
evidence, and the native recovery and Java-free requirements of
[WIP-0007](../docs/internal/proposals/WIP-0007-self-hosting-compiler-and-bootstrap.md)
and [WIP-0008](../docs/internal/proposals/WIP-0008-java-free-runtime-and-native-bootstrap.md).
Selected products and a linked subset do not discharge those contracts.

New compiler behavior belongs in Wheeler. Any Java addition needs a concrete
stage-crossing reason and a deletion condition. Remove superseded implementations
and fixtures rather than keeping a compatibility path without a contract.
