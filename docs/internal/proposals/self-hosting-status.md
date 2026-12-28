# Self-hosting status and evidence

[Proposal guide](index.mdx) · [Open work](roadmap.md)

The complete Wheeler compiler reproduces itself byte for byte on the Java
bootstrap VM. The [cold build](../../../bootstrap/compiler/reproduce.py)
starts from two clean exports, compiles the locked compiler and core packages
and checks a separate ECJ derivation before running the candidate. Stage 1
builds stage 2 and stage 2 builds stage 3. All five artifacts must agree.

The cold build checks all 52 examples through the diverse compiler and
stages 1, 2 and 3. All artifacts must match stage 0 byte for byte. The VM
executes, rewinds and replays the 35 classical programs. The 17 quantum and
hybrid workflows recover each pending job and replay without a target.

[Offline recovery](../../public/reference/bootstrap.md#recover-the-compiler-offline)
rebuilds the same compiler from a pinned seed. The seed reads the headers
of both packages and compiles the locked sources on the standalone Java VM.
The recovery host excludes stage 0 and the runtime package. It can also
[compile local edits](../../public/reference/bootstrap.md#compile-working-tree-edits)
with the pinned compiler. This command never executes the new compiler.
[Successor recovery](../../public/reference/bootstrap.md#rebuild-a-changed-compiler)
starts with the previous compiler and the new sources. It checks the result
against the new cold build before running it to reproduce its own bytes.

Ordinary builds still use Java stage 0. Diagnostic parity, review of the
opaque host inputs and native recovery remain open.
See the [reproduction procedure](../../public/reference/bootstrap.md#reproduce-the-compiler-from-source).

This page owns the cross-proposal progress summary. Individual WIPs own contracts
and historical evidence. Tests and lockfiles own exact current pins. Do not copy
the closure history into each parent after every small adoption patch.

## Evidence paths

| Path | What it establishes | What it does not establish |
| --- | --- | --- |
| Locked compiler build | Stage 1 compiles every module in its own tool target and produces identical stage 2 bytes | Full language parity or trust in the host lineage |
| Native package tests | Wheeler discovers, compiles, executes, and reports admitted test targets from exact source plans | Compilation of every compiler module or the full language profile |
| Counted physical products | Wheeler reads physical archive ranges, emits source-local products, retains local prefixes, and resolves imported calls | A complete compiler until every physical module takes this path |
| Native images and scalar AOT | Verified WBC executes under the named machine-code profile with exact capsule binding | Wheeler-owned native lowering, full runtime parity, or Java-free recovery |

The bounded package compiler uses at most eight source modules in one plan.
The counted closure uses a separate graph profile. Its 512-module bound must not
be described as an eight-source limit, and archive intake has its own 1,024-entry
bound. A limit belongs to one boundary, not to Wheeler as a language.

The [mixed-member case](WIP-0498-native-test-member-front-admission.md)
now passes through discovery, typed compilation and execution. The complete
artifact, observed state and coverage report match stage 0. The test rewinds
and replays the native artifact. The runner checks each source limit before
it blanks any peer or inserts the selected parameter.

Native passing execution and report identities now bind actual classical
transition counts rather than zero. [WIP-0500](WIP-0500-native-classical-step-identities.md)
compares complete 255-case reports against independent stage-0 execution across
eight disjoint identity shards. This does not close the compiler or recovery gates.

## Pipeline ownership

| Boundary | Owning contract | Completion evidence |
| --- | --- | --- |
| Archive intake, module binding, source leases, and scheduling | [WIP-0044](WIP-0044-counted-native-compiler-closure-execution.md) | Every module binds to its digest-checked physical source range |
| Scalars and callable signatures | [WIP-0045](WIP-0045-counted-native-module-symbol-products.md) | Closed, visible, unambiguous dependency products with stable diagnostics |
| Aggregate layouts and ownership | [WIP-0046](WIP-0046-counted-native-aggregate-layout-products.md) | All nominal products cross source-release and dependency-packing boundaries |
| Callable bodies and relocations | [WIP-0047](WIP-0047-counted-native-callable-bytecode-products.md) | Exact local function/instruction windows and resolved identities |
| Local source lowering | [WIP-0049](WIP-0049-bounded-native-source-product-compilation.md) | Every physical module emits a canonical product without dependency source |
| Aggregate frontend and artifact integration | [WIP-0051](WIP-0051-native-aggregate-frontend-products.md), [WIP-0054](WIP-0054-native-source-product-artifact-integration.md) | Source-derived values reach the emitter without fixture projections |
| Final IDs, sections, verification, and publication | [WIP-0048](WIP-0048-canonical-native-product-linker.md) | Complete compiler artifact from semantic products alone |
| Fixed point and compiler promotion | [WIP-0007](WIP-0007-self-hosting-compiler-and-bootstrap.md) | Complete stage equality, diagnostic parity, and diverse derivation |
| Runtime and recovery cutover | [WIP-0008](WIP-0008-java-free-runtime-and-native-bootstrap.md), [WIP-0053](WIP-0053-auditable-bootstrap-seed-chain.md) | Reproducible cold native build followed by Java/Gradle deletion |

## Source-local product milestones

These records describe the standalone product interfaces at each milestone.
The complete package build uses typed body windows and the shared linked
emitter. It does not require a standalone artifact for each module.

The row-publication series ends at
[WIP-0495](WIP-0495-retained-package-manifest-target-row-publication.md).
Its identities describe that milestone. Current graph, archive, and executable
pins live in the evidence tests below. Subsequent private composition work stays
in [WIP-0049's checklist](WIP-0049-bounded-native-source-product-compilation.md#manifest-composition)
unless it needs a separate contract.

The retained package-manifest owners cover tokens, names, paths, semantic
versions, canonical framing, header fields, collection keys, row capacities,
ordering policy, dependency and capability validation, target field policy,
source-selector admission and coverage, and row publication. Dependency and
capability entry products own capacity, field validation, adjacent ordering, row
publication, and count commits. Dependencies require strictly increasing names.
Capabilities allow equal names only when paths increase strictly. Both preserve
distinct malformed-row and ordering diagnostics. Capacity checks reject negative
and overflowing row indexes. Entry tests compare every written and untouched cell.
The whole-closure test compares complete frames and relocated instructions with
stage 0 for every selected callable product. It also compares the complete
comparable artifact prefix byte for byte. Counts
remain capacity checks, not substitutes for body parity.

Ordinary retained calls now admit 64 ordered identifiers across root, loop,
and qualified imported calls. Signed and Boolean values and UTF-8, byte-view,
mutable-byte, mutable-word, mutable-region, and mutable-map loans retain exact
types and defining-value coordinates.
[WIP-0502](WIP-0502-sixty-four-argument-retained-source-calls.md) extends the shared
call layout beyond WIP-0496's eight-argument milestone. Nine-, 55-, and 64-argument
bodies match independent artifacts. Wide signed calls execute through an
independent wrapper and rewind. The entry-product regression follows 29 imported
targets, and the archive pass binds all 451 modules. This does not compile the
complete value-planning or frame-composition owners natively. Canonical locks and
the workspace build pass for `76b211806`. Hosted run 34159406697 passes all 52
jobs on that commit, including all sixteen native compiler-package rows. That
acceptance does not cover the later storage-loan changes.

[WIP-0503](WIP-0503-retained-region-and-map-call-loans.md) adds exact region and map
loan binding without widening buffer operations. Local and imported artifacts
match stage 0. A native-produced caller invokes an independent callee that
allocates through its region loan and mutates its map loan. The complete execution
rewinds. Owned storage arguments remain excluded. Local physical, archive, and
workspace checks pass. The formatting repair at `7e63b4721` passes 51 hosted jobs,
but native shard 15 exceeds the unchanged twelve-minute method deadline in run
34166510984. Those jobs do not establish package acceptance.

[WIP-0504](WIP-0504-complete-retained-call-statement-windows.md) validates complete
ordinary call windows and removes the second qualified-call width pass. Qualified
signed and Boolean forwarding now matches complete artifacts, including exact
mixed-loan arguments. A native-produced qualified caller executes allocation and
map mutation through an independent callee and rewinds. Unsupported call tails
reject without publication instead of silently losing their values. Complete
compiler composition and the intact nominal runner remain separate work.
Hosted run 34173276816 on `ae690860a` passes 51 jobs, but native shard 15 again
exceeds the unchanged twelve-minute deadline. It is not package acceptance.

[WIP-0505](WIP-0505-nominal-carrier-frame-coordinates.md) repairs nominal carrier
frame coordinates in final type linking. Value-returning functions have a
serialized result-type prefix, not an extra frame local. Complete type tables
and reconstructed artifacts preserve that distinction. Independent typed callers
execute the restored callees and rewind. This does not supply complete nominal
source artifacts or repair the intact mixed-member runner.

Hosted run [34180345032](https://github.com/typeobject/wheeler/actions/runs/34180345032)
on `f78ead83f` passes all 52 jobs, including all sixteen native compiler-package
rows. Each row executes the selected test method under the unchanged twelve-minute
deadline. This supplies same-commit package acceptance for the committed storage,
call-window, and carrier changes. It does not cover the unfinished member-front
overlay, complete compiler composition, or a fixed point. Shard 15 passes this
run, but that does not explain the two predecessor timeouts.

The final semantic container publisher now checks capacity before artifact
allocation, verifies private bytes, and copies only the measured artifact extent.
Complete-buffer failures cover invalid code, entry, types, and proofs. Accepted
artifacts preserve unused caller bytes, execute, and rewind. The 16 MiB extent
check remains separate from maximum-size semantic artifact acceptance.
[WIP-0048](WIP-0048-canonical-native-product-linker.md#container-publication-regression)
owns this repair. It does not close the source-to-nominal join in
[WIP-0054](WIP-0054-native-source-product-artifact-integration.md).
Hosted run [34186361333](https://github.com/typeobject/wheeler/actions/runs/34186361333)
on `13f7622f9` finishes 51 of 52 jobs successfully. Native shard 6 exceeds the
unchanged twelve-minute deadline. That commit has no full package acceptance.

Final manifest emission now consumes a closed product instead of rereading the
root artifact. Retained source-local emission uses the same word encoder. Complete
binding windows and output bytes are checked before publication. This removes
one artifact dependency. It does not supply the missing nominal bodies or their
complete source-to-final composition.

Hosted run [34191525605](https://github.com/typeobject/wheeler/actions/runs/34191525605)
on `7aae570bf` passes all 52 jobs, including all sixteen native compiler-package
rows. Every selected method executes under the unchanged twelve-minute deadline.
This supplies same-commit package acceptance for the committed manifest-product
and container-publication changes. It does not cover the member-front overlay,
complete physical source-to-artifact compilation, or stage equality. The later
passing shard 6 does not explain its predecessor's timeout.

[WIP-0508](WIP-0508-checked-imported-nominal-fragments.md) gives imported nominal
source writers one checked declaration encoder. The reference writer calls that
owner instead of duplicating its names, declarations, and temporary projections.
Complete type-ID windows cannot overwrite kind tags. Both insertion positions
retain their complete source and projection results. An independently compiled
rewritten record fixture executes and rewinds. This is scaffolding adoption, not
a complete nominal artifact pipeline or hosted acceptance of the member overlay.
At that fragment milestone, the unfinished member-front overlay had four
unreachable physical owners: aggregate operand projections, aggregate owner
projections, imported nominal product resolution, and source aggregate strings.
Its intact mixed-member runner rejected in `requireMinimalProgram`. The separate
primitive control did not replace either gate. Later uncommitted source-data work
called the aggregate string owner, leaving three module orphans in that
experiment. Callable-free data artifacts do not supply the missing nominal bodies.

Hosted run [34220715075](https://github.com/typeobject/wheeler/actions/runs/34220715075)
on `571c5166a` passes all 52 jobs and all sixteen native compiler-package rows.
Every selected method executes under the unchanged twelve-minute deadline. The
audited method-to-build-success upper bounds range from 277.499765 to 675.176708
seconds. This supplies same-commit package acceptance for the checked nominal
fragments. It does not cover later register-storage changes, the unfinished
source-data composition, the member overlay, or whole-compiler self-hosting.

Hosted run [34230344433](https://github.com/typeobject/wheeler/actions/runs/34230344433)
on `8f1b65f04` passes all 52 jobs and all sixteen native compiler-package rows.
Each selected method executes under the unchanged twelve-minute deadline. Audited
method-to-build-success upper bounds range from 286.499954 to 678.999894 seconds.
This accepts the unchanged-register storage patch on its own commit. It does not
cover later string-linking changes or the unfinished source-data and member work.

The [WIP-0048](WIP-0048-canonical-native-product-linker.md) string emitter now reuses
exact spelling prefixes and stable duplicate representatives. It drops the second
name search and the fixed-width wrapper. Full sections, counted ID maps, rejection
storage, and small-case rewind pass direct boundary checks. The independent row,
name-byte, section-byte, and executable limits remain unchanged.

Hosted run [34240882904](https://github.com/typeobject/wheeler/actions/runs/34240882904)
on `78d28ea97` passes all 52 jobs and all sixteen native compiler-package rows.
Every selected method executes under the unchanged twelve-minute deadline.
Audited method-to-build-success upper bounds range from 365.999613 to 670.502182
seconds. This supplies same-commit package acceptance for counted string linking.
It does not cover the uncommitted library-entry tests, source-data composition,
member fronts, complete physical compiler emission, or stage equality.

[WIP-0184](WIP-0184-sparse-aggregate-ownership-projection.md#shared-operand-owner)
consolidates aggregate operand projection and local resolution. Both APIs share
one lookup and atomic publisher, with parent/replacement boundary parity and no
separate projection module. Strict lookup still rejects missing descriptors.
Filtered lookup still leaves unmatched constructors outside its product.
`Driver.w` imports this owner but calls neither API. This is a proved code
replacement, not production adoption or the missing source-to-final nominal join.
Rooted module membership cannot establish that join. Local acceptance covers 98
distinct JUnit identities, 450 physical archive bindings, selected source-artifact
and complete retained-callable parity, four refreshed consumer locks, and a
497-artifact workspace. The locked minimum-state consumer retains its complete
artifact and coverage bytes. These are local checks, not same-commit hosted
package acceptance or compilation of every physical source owner.

[WIP-0184](WIP-0184-sparse-aggregate-ownership-projection.md#shared-frame-keys)
also replaces duplicate function/local searches with one frame projection owner.
Instruction-local aggregate/member coordinates and module-scoped final carriers
keep separate schemas. The local-type emitter consumes the shared locator, while
whole-table, last-row, rejection, rewind, and mutation checks cover both policies.
The old owner module and passive frontend import are gone. Neither the emitter
nor owner-event projection has a complete driver-owned nominal path. Generic
primitive ownership events still cannot be treated as aggregate member loans.
Local validation covers 83 executed JUnit identities, 450 archive bindings,
selected physical artifacts and complete retained callable bodies, four refreshed
consumer locks, and a 497-artifact workspace. All six root policy checks and five
main-root API checks pass. Conformance entry comments and Effects facets remain
open. These local checks do not themselves supply hosted package acceptance.

Hosted run [34326207343](https://github.com/typeobject/wheeler/actions/runs/34326207343)
on `198c8563c` passes all 52 jobs and all sixteen native compiler-package methods.
Each method executes under the unchanged twelve-minute deadline. Audited
method-to-build-success upper bounds range from 287.603330 to 652.487199 seconds.
This accepts the committed frame-key replacement, not the dirty nominal overlay
or the subsequent graph-window change.

[WIP-0044](WIP-0044-counted-native-compiler-closure-execution.md#counted-owner-windows)
replaces repeated full-edge scans with parser-owned numeric owner windows. The
same 216,281-byte nominal manifest now publishes its graph identity in 77,181,931
transitions instead of reaching the unchanged 89-million ceiling without output.
A combined 512-module/3,072-import control retains complete metadata identity.
Its graph work falls from 26.3 million to 2.9 million transitions with no additional
arena. These are bounded graph checks, not accepted overlay locks, native emission
of every compiler source, nominal execution, or stage equality.

Hosted run [34334217832](https://github.com/typeobject/wheeler/actions/runs/34334217832)
on `beb49cdbe` passes all 52 jobs and all sixteen native compiler-package methods.
Audited method-to-build-success upper bounds range from 367.498252 to 672.461070
seconds under the unchanged twelve-minute deadline. This accepts counted graph
traversal on that commit, not the dirty nominal overlay or the later physical
inventory test.

[WIP-0098](WIP-0098-early-callable-free-archive-publication.md#complete-current-callable-free-inventory)
now checks every current callable-free owner in the rooted `compiler` target in
one archive pass. All twenty-one are import-free constant authorities. Their complete
8,062-byte transport matches independent artifacts and metadata. Every synthetic
entry verifies, executes, and rewinds. The archive pass remains history-free.
This is complete coverage of that inventory, not physical nominal-descriptor or
nominal-body coverage. The first-authority-only test is deleted. The rooted target
excludes the package's `CompilerLibrary.w` and `compiler/verification/Codec.w`.
Every physical main source still requires product evidence. The codec and empty
facade now have separate source-local evidence below. Complete native library
compilation and retained publication remain open.

This does not widen the separate bounded helper
compiler's seven-argument profile. Generated inverses still reject calls with
arguments. That lowering boundary remains in WIP-0049.

[WIP-0497](WIP-0497-exact-source-word-admission.md) replaces source-keyword hashes
with exact codes. The 72 words include `enum`, Boolean literals, primitive types,
intrinsics, and test metadata. Two length-bearing ASCII lanes admit the fixed
vocabulary without limiting identifier length. Declaration tests reject all six
reproduced keyword aliases before publishing names. One physical pass compares
the Boolean and long-word artifacts and complete short-word and range-classifier
bodies after two imported calls resolve.

[WIP-0498](WIP-0498-native-test-member-front-admission.md) checks declarations
and type names before discovery can report an empty suite. The runner uses one
set of member ranges to measure and write each selected entry. The scalar case
runs through the native runner. The minimal parser still rejects the case that
constructs a variant.

`Core.w` used 274 locals to parse the source and 1,353 to plan and write the
artifact. The parser now returns its error directly. The writer measures each
helper with the same rules it uses to write the descriptors. All 16 functions
in this module now fit the 256-local frame. The largest uses 245 locals. This
measures stage-0 output. Compiling the physical module in Wheeler remains open.

[WIP-0499](WIP-0499-native-global-call-assignments.md) adds signed call assignments
into the bounded helper compiler's existing class-state slot. Exact local-name
precedence prevents wrong-type or duplicate locals from falling back to globals.
Helper selection, canonical strings, frame planning, and emission preserve the
same destination. Complete artifacts compare for zero through seven arguments
and a 23-helper entry. This does not supply WIP-0498's test projection or the
full mixed nominal compiler join.

[WIP-0501](WIP-0501-native-signed-ordering-assertions.md) gives direct signed `<`
assertions two full-width operand words with independent literal, local, or global
origins. The original minimum-state source now compiles with its assertion intact.
Complete artifacts and false-comparison traps match stage 0. Typed parameters,
lexical precedence, compiler publication, and rewind retain focused evidence.
General Boolean expressions and direct global literal-call arguments remain open.

Hosted run `34150655780` at `a6384a6f6` passes all 52 jobs, including all sixteen
native compiler-package shards. The twelve-minute method deadlines and case-identity
partition remain unchanged. This supplies same-commit package acceptance, not
complete physical compiler lowering or the WIP-0498 nominal-runner join.

Manifest token policy now uses exact word codes. The old hashes admitted malformed
spellings such as `trvF`, `topM`, and `tetU`. Tests reject those aliases, long
unknown words, and invalid extents without losing row diagnostics. The combined
pass compares the complete word artifact and every body from five consumer
modules after nine imported calls resolve. Refreshed archive and retained-closure checks pass.
Lock, workspace, and snapshot readers also use exact words. Their separate tests
reject field-key aliases before host publication and restore the initial state on
rewind. This does not place those readers in the retained compiler product set.

`PackageManifest.w` still coordinates complete parsing. Source-list traversal,
ordering, coverage, and row publication share one collection product. Complete
target admission now joins the head, optional module, collection, and test tail.
It returns the validated tail coordinate instead of an aggregate parser carrier.
The parser derives row fields from that coordinate and the token tables. Rejected
targets retain admitted selector prefixes but commit no count or target row.
Target capacity, adjacent ordering, publication orchestration, and the remaining
collection loops stay open. Tests preserve exact offsets and every row cell.

Archive emission uses lexical module and class names from declaration products.
The four name columns publish together after the complete pass. Callable and
callable-free emission validate name extents without raw-text rediscovery.
Constant lookup compares lexical uses with packed name bytes, not guessed local
source offsets. Direct statements and loop limits share the bounded comparison.
Unused constants cannot alias the module-header prefix. Duplicate, unresolved,
and nonsigned matching products reject before publication.

After manifest composition, the remaining physical compiler modules must enter
the same product route. Final linking and the fixed-point comparison remain
separate gates. Do not mark either complete from a subset count.

[WIP-0054](WIP-0054-native-source-product-artifact-integration.md#closed-result-types)
now carries closed signed, Boolean, and void results through structured calls,
direct statements, and artifact emission. The backward signature parser and its
scanner arena are deleted. Damaged result products reject before publication.
Complete caller-storage comparisons, direct preflight without scratch allocation,
and compilation rewind cover the join. Nominal result products remain outside
this scalar composition. Local validation executes 163 distinct JUnit identities,
binds all 449 compiler-target modules, and checks 711 canonical package inputs in
four owning test-task audits. Five main API roots, all six root policy gates, the
497-artifact workspace and site, a locked consumer, and the native ordering and
spine targets pass. The graph identity takes 73,374,451 transitions under the
unchanged 89-million ceiling. These are scoped gates, not compilation of every
physical main source or stage equality.

Hosted run [34375785935](https://github.com/typeobject/wheeler/actions/runs/34375785935)
on `df1a9e014` passes all 52 jobs and all sixteen executed native compiler-package
methods. Audited method-to-build-success upper bounds range from 258.799221 to
687.901583 seconds under the unchanged twelve-minute deadline. This accepts the
retained-result patch, not the dirty nominal overlay or subsequent codec work.

[WIP-0054](WIP-0054-native-source-product-artifact-integration.md#codec-source-product)
now also checks `Codec.w` outside the rooted compiler target. Its scalar output
bound admits the complete authored function through direct products. The full
source-local artifact, frame, instruction body, imported relocation, SHA-256, and
caller storage match independent expectations. The actual emitted body executes
and rewinds against an independently compiled verifier and wrapper. This is not
native compilation of that dependency closure or `CompilerLibrary.w`.

Scoped codec acceptance passes 58 distinct JUnit identities, the 449-module target
archive binding, six root policy gates, and four owning-task audits of all 711
canonical package inputs. Five main API roots, the 497-artifact workspace and site,
the locked minimum consumer, and native ordering 3/3 and spine 7/7 also pass. The
consumer retains 568 artifact bytes, 772 coverage bytes, seven steps, and state 7.
The compiler archive and four locks change. Rooted graph and executable identities
do not. A separate conformance API check reported fifteen missing comment or Effects
facets at that milestone. Commit `6c8ef9494` repairs those comments and extends
the source-quality gates to all six main roots. All conformance target and
dependency artifacts remain byte-identical.

[WIP-0054](WIP-0054-native-source-product-artifact-integration.md#library-facade-source-product)
now checks the unmodified `CompilerLibrary.w` through the callable-free archive
compiler. Its complete local artifact, SHA-256, metadata, publication tails,
rejections, and compilation rewind pass. Its single entry executes and rewinds.
The native input contains the facade's six imports but no dependency source.
That empty local artifact does not compile the imported library bodies or place
them in the retained physical container. This evidence changes no Wheeler source,
archive, graph, or lock identity.

[WIP-0050](WIP-0050-native-aggregate-source-lowering.md) now admits enum declarations
into source aggregate products rather than silently omitting them. Payload-free
cases follow stage 0's lexical enum order. Ordinary variants keep declaration
order. Complete row, capacity, malformed-input, rewind, and replay checks cover
this boundary. The runner uses the typed compiler to compose those declarations.

[WIP-0048](WIP-0048-canonical-native-product-linker.md#classical-proof-products)
retains generated-inverse and static-step certificates through counted intake and
final section emission. Circuit rules no longer enter the function-subject table.
Split arguments, complete rebasing windows, and later malformed rows are checked
before publication. A complete artifact with both classical rules matches stage
0. The final verifier still checks the claim against actual code and limits.
This closes a retained-proof gap, not source theorem lowering or the mixed-member
runner join.

[WIP-0017](WIP-0017-compile-time-constants-and-finite-enums.md#native-expression-ranges)
exposes exact scalar expression windows against counted constant products. One
precedence parser now serves declarations and range callers. Typed results,
lexical adjacency, complete consumption, immutable caller storage, and rewind and
replay are checked. This removes a reason to invent a proof-specific expression
parser. It does not itself bind source theorems.

[WIP-0049](WIP-0049-bounded-native-source-product-compilation.md#source-classical-claims)
now binds ordinary and reversible source claims from shared member fronts,
counted callable names and effects, and scoped scalar products. It preserves full
signed bounds, copied names, and caller tails. The inverse coverage owner shares
that binding rather than searching for theorem words inside unrelated members.
A nonempty ordinary module no longer silently loses an unretained claim.
`SourceClassicalCoverage.w` now connects ordinary source binding to publication.
Complete detached scalar packets retain both names and module qualifiers beside
the reduced body columns. The archive boundary rejects malformed unused rows too.
Literal, local-constant, and qualified imported step bounds produce complete
stage-0-identical artifacts. Full-width excessive bounds reject without publishing.
The mixed-member runner exercises the typed entry and its proof together.

The scoped-product join at `8931f2eb3` passed 274 focused examples, 25 source checks,
the archive, and both selected physical closure methods. That archive bound 464
modules, 2,256 constants, and 1,860 callables. Independent packages and its
2,210-import graph agreed. The selected 603,784-byte container keeps its independently
reconstructed identity. A locked external consumer compiles the qualified claim
and matches a complete 568-byte reference artifact. Claim-absence snapshots show
no additional owned buffer or region. These checks do not establish every
physical body or a compiler fixed point.

[WIP-0506](source/WIP-0506-native-source-global-products.md) closes a separate
state-retention gap. Both callable and callable-free archive paths now bind and
emit signed global initializers instead of discarding unused state. Shared name
ordering updates manifest, callable, and global name IDs. Focused checks cover
complete artifacts, shared proof/global spellings, signed words, publication
rejection, cleanup, native digest bytes, and representative phase replay. Native
intake retains all five global columns from those emitted artifacts and checks
caller prefixes and tails against independent names and values.

At `65648229e`, archive intake and both selected physical methods passed with 470 modules,
2,316 constants, and 1,868 callables. Independent packages, four dependent locks,
and the 2,235-import graph agree. The 603,784-byte selected linked reference stays
unchanged. A locked and vendored external consumer emits a complete 632-byte
artifact with three globals and a step claim. Its bytes and execution agree with
independent stage 0. The 181-target workspace check and build pass.
[WIP-0507](source/WIP-0507-native-source-global-access-products.md) retains the
wider global read/write contract. These declaration products do not complete
entry or nominal composition, the mixed-member runner, or every physical body.

[WIP-0509](source/WIP-0509-root-scalar-global-locations.md) adds root scalar
locations to the existing relation and instruction owners. Complete artifact,
identity, and callable execution checks cover actual loads and stores, changed
values, arithmetic, comparisons, and local declarations. Whole-window name
validation and private publication reject malformed later inputs without exposing
earlier stores. Raw terminal frame/code checks retain real emission replay.

The access profile rejects ambiguous global/local references and overlapping
scalar/global names. It does not implement complete scope admission. Nested
global accesses, conditions, complete helper-result-store integration,
and source-independent instruction linking remain open in that profile. Replacing
the synthetic library entry in an execution fixture is not native entry lowering.

The root-location archive and selected physical checks pass with 476 modules,
2,341 constants, and 1,880 callables. Independent repacking, four locks, and the
2,273-import graph agree. The selected linked reference remains 603,784 bytes.
A locked consumer stores an imported-constant expression into a global, loads the
changed value, and publishes a complete 752-byte stage-0-identical artifact.
The 181-target workspace and 138 stage-0 tests pass. None of these checks closes
the missing parent joins or establishes every physical compiler body. Commit
`c42ff6e36` also passed all 52 bootstrap jobs, including output comparison.

[WIP-0510](source/WIP-0510-root-scalar-assertion-products.md) joins root assertions
to the same scalar locations. Syntax-derived frame widths no longer reject globals
through local-only loop binding. The assertion owner checks Boolean semantics and
complete type/code windows, then shares value emission with returns and stores.
Fourteen accepted bodies, eight malformed or mistyped predicates, and four runtime
assertion failures retain complete artifact and execution checks. The 172-example
adapter run passes. Terminal windows and rejected publication also retain replay.
The removed root loop adapter saves one 163,840-byte scratch buffer.

Assertion archive intake and selected physical checks pass with 477 modules,
2,344 constants, and 1,885 callables. Independent packages, four locks, and the
2,279-import graph agree. A locked consumer emits a complete 904-byte artifact
with two executable predicates, three globals, one proof, nine locals, and twelve
instructions. Native retained-global intake and callable replay match the source
oracle. The 181-target workspace passes. These are source-product and selected-body
checks, not every physical compiler body, native entry lowering, or a fixed point.
Commit `13164625a` passes all 52 hosted bootstrap jobs, including output comparison.

[WIP-0511](source/WIP-0511-counted-call-global-destinations.md) joins signed root
call results to declaration ordinals without a synthetic destination local.
Complete artifacts and execution pass for zero and 64 arguments, repeated stores,
and a contextual `entry` helper with a step claim. The raw encoder reaches local
255, preserves inactive code/type/relocation cells, and replays publication.
Nested assignments reject before an unjoined path can mistake them for returns.
Imported target products now pass complete transient artifact and relocation
comparisons without dependency body source. Oracle-side body binding exercises
unchanged native callers with real nonzero results. Native retained linking is
still a separate requirement.

[WIP-0512](source/WIP-0512-root-global-literal-assertions.md) closes the observed
root global/literal assertion mismatch. A preceding state selects `EXPECT_EQ`
without frame locals. A later state retains scalar code. Counted declaration-name
coordinates preserve that distinction without changing stage 0 or reparsing state
fronts. Package, physical, and exact-commit checks pass at `3b32e73f2`.

The subsequent physical selection exhausts 65,535 lifetime-buffer identities in
source scheduling, after product compilation. Archive intake passes separately.
[WIP-0513](source/WIP-0513-immutable-source-lease-ranges.md) removes temporary
archive copies from the shared lease publisher and both declaration intake paths.
Direct range and schedule checks pass, including 512 owners with seven buffers.
The original three-method physical selection now passes in ten minutes and
31 seconds. Independent archive and graph measurements agree, and four refreshed
locks support a 952-byte locked call/store/assertion consumer. Commit `3b32e73f2`
passes all 52 hosted bootstrap jobs, including output comparison. A Java setup
connection reset required one job retry. No tests ran in that failed setup.
No VM limit or checked source set changed.

[WIP-0514](source/WIP-0514-counted-executable-entry-products.md) carries explicit
target intent through counted entry binding, names, code, claims, and publication.
Declared entries now emit `HALT` without a synthetic library descriptor or name.
Complete local artifacts and all host-loan signatures match independent stage 0.
Imported-entry artifacts retain detached signatures and relocations without
receiving dependency bodies. Oracle-side binding tests actual execution, not
native retained linking.

[WIP-0515](source/WIP-0515-manifest-selected-entry-verification.md) replaces final
function fences with manifest-selected entry verification. One IR owner defines
entry ABI shapes for source binding and bytecode verification. First, middle, and
last entry fixtures retain call and proof checks. The affected 182-example and
twelve-documentation selection passes. A later 56-example adapter and identity
selection, source gates, and Tree-sitter pass. Archive intake and the selected
physical checks pass with 482 modules, 2,386 constants, and 1,900 callables.
Independent archives, the 224,981-byte graph, four refreshed locks, and the
181-target workspace agree. The selected linked reference remains 603,784 bytes.

A locked public-API consumer emits an 872-byte executable with entry zero, a later
helper, three globals, and a checked step claim. Complete publication, retention,
unchanged entry execution, rewind, and replay agree below the command step bound.
Commit `fd496b110` passes all 52 hosted bootstrap jobs, including output
comparison. README, site, and CodeQL also pass. That follow-up preserves the
original final-entry call mutation as a Java-accepted verifier control and adds
an actual out-of-range target rejection. The mixed-member runner still used
the minimal dispatcher at that commit.

[WIP-0517](source/fronts/WIP-0517-counted-callable-front-staging.md) extracts
source-local callable staging from the counted closure index. Shared member,
modifier, parameter, and type fronts replace its private delimiter parser.
Direct fixtures check complete mixed-member coordinates, terminal windows,
private storage identities, and atomic two-module publication. The final
28-example and twelve-documentation selection passes, along with source and
Tree-sitter gates. The original physical selection passes in thirteen minutes
and 22 seconds. Archive intake now checks 483 modules, 2,405 constants, and 1,898
callables. Independent archives, graph identities, four locks, and the 181-target
workspace agree. A locked consumer stages the intact mixed-member source within
the unchanged command bound. Commit `d55adee5e` passes all 52 hosted bootstrap
jobs, including output comparison, plus README, site, and CodeQL.
[WIP-0516](source/aggregate/WIP-0516-counted-aggregate-primitive-compilation.md)
had not yet replaced the aggregate adapter's internal primitive compiler at
that commit. Replacing only the runner dispatcher would have left that path
underneath.

[WIP-0518](source/proofs/WIP-0518-detached-source-claim-origins.md) retains
modifier-inclusive byte origins beside the existing semantic claims. The binder
and ordinary and inverse adapters construct reports before publication. Private
projection checks every range before erasure and preserves line endings and
nonclaim bytes. Direct evidence retains a bound that passes placeholder code but
fails actual nominal code. The 81-case direct and 109-case adapter selections
pass. Original archive intake and selected physical comparison pass in eleven
minutes and fourteen seconds. Independent packages, four locks, and the 181-target
workspace agree. A locked consumer retains the original claims, checks complete
private projection, and halts after 681,286 transitions. Commit `ccd5dbc089`
passes all 52 hosted bootstrap jobs, including output comparison, plus README,
site, and CodeQL. Aggregate integration remains open.

[WIP-0519](source/aggregate/WIP-0519-atomic-aggregate-source-publication.md)
repairs the existing aggregate adapter's early carrier publication. Nested
rewriting now receives private carrier rows, and the adapter constructs its
report before copying any outputs. Complete-buffer rejection and publication
replay pass. The calculated arena needs 2,268,704 bytes and 40 lifetime buffer
identities. Its stage-0 frame still exceeds the native product's 256-local
bound and needs coherent phase extraction. This repair does not replace the
inner minimal compiler or close the nominal artifact and runner joins. Commit
`14c4ad3f949` passes all 52 hosted bootstrap jobs, including output comparison,
plus README, site, and CodeQL.

[WIP-0520](source/names/WIP-0520-counted-unqualified-source-names.md) carries
empty qualifiers through counted archive compilation. Class-only sources keep
bare callable and claim names without a synthetic module. Nine focused methods
check complete artifacts, state preservation, capacities, execution, and replay.
Coherent name-writing and ordering phases reduce the name orchestrator to 224
locals under the unchanged 256-local bound.
They also confirm the distinction between 64 callable staging rows and the
verifier's 24 final functions. Original physical intake, independent packages, four locks, and all 181 workspace
targets pass. A locked consumer independently matches its complete 4,089,176-byte
driver and 776-byte artifact, halting after 1,707,405 transitions without a minimal
compiler function. Aggregate integration and exact-tree acceptance remain open.

[WIP-0521](source/fronts/WIP-0521-source-bounded-block-comments.md) removes the
block-comment walk's unrelated 256-iteration limit. It derives progress from the
existing 262,144-byte scanner input bound. Three direct methods check full-window
success and diagnostics, UTF-8 byte coordinates, caller storage, and replay.
No scanner input or token limit increases. The changed physical intake and
package identities pass with WIP-0520. The selected linked reference remains
unchanged, so its long body comparison was not rerun.

Hosted `76249b327` exposed two stale negative fixtures, not a new size limit.
The follow-up retains empty physical-name windows and the former 33 KiB graph
as acceptance controls, then checks the actual 36 KiB linked-source boundary.
The source-product window remains 32 KiB. Exact-tree hosted acceptance remains
open until the repaired selection and output comparison finish.

[WIP-0522](source/aggregate/WIP-0522-counted-aggregate-primitive-boundary.md)
splits the counted primitive call and private phases from WIP-0516. The intact
nominal fixture reaches that call without a minimal compiler function. The
obsolete wrapper and redundant exact-source copy are gone. All twenty output
backings receive preallocation validation. The report still precedes every copy.
The original global, claim, coordinate, and final nominal joins remain open.

The seven new primitive, binding, preflight, and publication phases use 16 to
234 locals. Extraction reduces the aggregate orchestrator from 1,308 to 828
locals, still above 256. The arena keeps its 2,268,704-byte reservation and drops
from 40 lifetime buffer IDs to 39. Forty-two example invocations, 32 source
checks, and twelve docs pass. Physical intake covers 485 modules, 2,462 constants,
and 1,909 callables. Independent archives, graphs, four locks, and 181 workspace
targets agree. The selected linked reference remains byte-identical. A locked
consumer preserves the intact source and completes within 1,455,107 transitions.
Its inner-publication rewind/replay covers 104,456 transitions through composition
and cleanup. Exact-tree commit and hosted evidence remain outstanding. This is
not completed WIP or self-hosting acceptance.

A new capacity probe exposed a 256-iteration walk over complete qualified target
names. The target binder now derives its 514-byte bound from two 256-byte name
components and `::`. The full source, final-function, and qualified-name windows
compile without changing their limits. Full scalar-packet validation includes
unused rows. These API probes do not establish command timing or final nominal
compilation.

The artifact publisher now consumes those shared five-column claims for either
classical rule. It preserves complete arguments, merges names without duplicate
string IDs, and verifies private final code before publication. Thirty-three
cases compare complete artifacts, identities, and caller state. The largest
capacity cases run without rewind history. This replaces the inverse-only
publisher. The later coverage join removes the ordinary source-to-composition
gap without changing the generated-inverse policy.

The publication milestone at `7d5c4cf05` passed the archive and both selected
physical closure methods with 461 modules, 2,238 constants, and 1,857 callables.
Independent archives and graphs agreed. The independently reconstructed 603,784-byte, 527-function selected
container is unchanged. A locked consumer publishes a step certificate and
compares every artifact, identity, and unused output byte. These checks do not
establish native compilation of the new publisher's physical body or complete
source step-claim compilation.

The binding milestone at `0b3200203` checked 55 source-product cases, eleven reusable-workspace
cases, and three physical front-admission cases. The archive pass binds 460
modules, 2,199 constants, and 1,854 callables. Both selected physical closure
methods pass after repairing buffer-ID exhaustion and a scanner-window overflow,
without raising either bound. The selected 527-function container agrees with an
independently reconstructed reference. A locked package consumer binds a step
claim with value eight. None of this establishes compilation of every physical
body or a compiler fixed point.

Hosted run [34421714092](https://github.com/typeobject/wheeler/actions/runs/34421714092)
on `b80b50be3` failed: one terminal-case identity shard reached its two-minute
method deadline and another job could not resolve JUnit's BOM. The later bootstrap
run [34428229529](https://github.com/typeobject/wheeler/actions/runs/34428229529)
on `505312113` passes. README, site, and CodeQL workflows also pass for that commit.
The later pass does not explain or repair the earlier timing failure.

Run [34463263370](https://github.com/typeobject/wheeler/actions/runs/34463263370)
on `7d5c4cf05` hit the same terminal-case deadline. Profiling found repeated
vocabulary classification in duplicate-name discovery and ASCII traffic through
the Unicode whitespace helper. Discovery now indexes declaration names before
selection. The scanner keeps ASCII off the Unicode path. Eight identity shards
bound selected compilation work without changing the complete 255-case input.
[WIP-0500](WIP-0500-native-classical-step-identities.md#bounded-host-work)
records the work bounds and verification scope.

Run [34432235479](https://github.com/typeobject/wheeler/actions/runs/34432235479)
on `dc1c5ad57` exposed an unchanged SHA transition pin for the enlarged manifest.
Commit `ef1f69da5` corrects that test pin. Its bootstrap run
[34433826526](https://github.com/typeobject/wheeler/actions/runs/34433826526) and
README, site, and CodeQL workflows pass.

Run [34451894674](https://github.com/typeobject/wheeler/actions/runs/34451894674)
on `0b3200203` failed the physical CoreParsing archive-name case. New claim
absence checking exposed the scanner's treatment of a tab as punctuation.
The scanner now admits source whitespace and terminates line comments at carriage
return or line feed. Local checks cover the original archive failure, 47 scanner
cases, and claims following carriage-return-terminated comments. This is a
separate diagnosed failure, not an explanation for the older timeout.

## Evidence locations

Paths below are authoritative inventories and executable checks, not another
copy of their generated hashes.

| Evidence | Source |
| --- | --- |
| Selected physical module owners | [NativeCompilerPhysicalSelection.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeCompilerPhysicalSelection.java), [NativeCompilerPhysicalModules.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeCompilerPhysicalModules.java) |
| Every callable-free compiler-target owner | [NativeCompilerCallableFreePhysicalProductExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeCompilerCallableFreePhysicalProductExampleTest.java) |
| Canonical graph and archive derivation | [CompilerSources.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/CompilerSources.java) |
| Native graph validation and exact transition pin | [NativeBootstrapModulesIdentityExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeBootstrapModulesIdentityExampleTest.java) |
| Wheeler SHA-256 differential evidence | [NativeSha256ExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeSha256ExampleTest.java) |
| Physical archive/declaration binding | [NativeCompilerArchiveClosureExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeCompilerArchiveClosureExampleTest.java) |
| Retained products, relocation, and linked executable pins | [NativeCompilerPhysicalClosureExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeCompilerPhysicalClosureExampleTest.java) |
| Manifest behavior and round-trip evidence | [NativeManifestExampleTest.java](../../../bootstrap/examples/src/test/java/com/typeobject/wheeler/examples/NativeManifestExampleTest.java) |
| Compiler package test invocation | [NativeCompilerPackageTest.java](../../../bootstrap/tools/src/test/java/com/typeobject/wheeler/tools/NativeCompilerPackageTest.java) and the compiler package's test targets |

## Choose the verification scope

Run focused source-product and behavior tests while a change is still moving.
After changing physical sources, derive the graph and archive again, update exact
dependent locks, and verify an affected locked consumer. Run complete closure
evidence when the retained set, code products, relocation, or final linker
changes. Do not run it to check proposal navigation or prose.

The explicit closure task's deadlines live in
[bootstrap/examples/build.gradle](../../../bootstrap/examples/build.gradle).
The dedicated compiler package shard task lives in
[bootstrap/tools/build.gradle](../../../bootstrap/tools/build.gradle).
Keep timing policy there rather than republishing stale limits in every WIP.

Completed implementation records live in the
[compiler](catalog/compiler.md), [manifest](catalog/manifests.md),
[testing](catalog/testing.md), [package](catalog/packages.md), and
[platform](catalog/platform.md) catalogs. They explain how each boundary arrived,
not whether today's full compiler has passed it.
