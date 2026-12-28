---
title: Bootstrap and Trust
description: Fixed-point compilation, independent derivation, seed ancestry, and the evidence required for compiler promotion.
---

# Bootstrap and Trust

A compiler can reproduce its own mistake. Byte equality establishes a fixed point.
It does not establish a trustworthy ancestry.

Wheeler's promotion gate therefore requires two independent forms of evidence:

1. stage 0 builds stage 1, and stage 1 builds a byte-identical stage 2.
2. an independently derived trusted compiler produces the same bytes without first
   running candidate-produced code.

The Wheeler compiler rebuilds its complete locked package on the bootstrap VM.
The cold build compares five compiler artifacts. Recovery promotion still
requires conformance across the accepted corpus and review of the seed chain.
The repository has no promoted `wheeler.bootstrap.yaml`.

## Build one compiler stage

Run these commands from the workspace root. Use a new output path for each
stage. The first command builds the compiler with stage 0. The second runs
that compiler on the same locked packages. Use a seed you already trust.
The single-stage command does not establish the seed's ancestry.

```bash
./bootstrap/gradlew -p bootstrap :tools:wheeler \
  --args='bootstrap-compiler . --output build/stage1.wbc'
./bootstrap/gradlew -p bootstrap :tools:wheeler \
  --args='bootstrap-compiler . --output build/stage2.wbc --seed build/stage1.wbc --compare build/stage1.wbc'
cmp build/stage1.wbc build/stage2.wbc
```

`bootstrap-compiler` snapshots `wheeler-compiler` and `wheeler-core` once per
invocation. The compiler must name one exact normal dependency on the core
release. The host checks the lock and derives each module graph from the
snapshot. Both roots must match their target paths. The compiler tool cannot
be a test target. The core package must have exactly one modular library
and no dependencies.

The host checks the binary entry, its three zeroed publication globals and
the original container. It requires a byte-identical round trip. With `--seed`,
the Wheeler compiler reads the tool and core headers in separate VM runs.
The host binds the reported byte ranges to the original archive entries and
checks both module graphs. A third VM reads the locked frame and writes into
a fixed buffer. Each run has a limit of 4,000,000,000 committed transitions.
Each header buffer holds 14,848 bytes. Compilation gets 4,194,304 bytes.
The host compares the complete output against `--compare` and reports the
first differing byte. It uses
the reference directory to locate the section. Publication links a complete
temporary file to a new path in the same directory. The command fails if
the path already exists or the filesystem cannot create hard links.

## Reproduce the compiler from source

Start at the root of a Git checkout. Use Python 3.11 or later, Git, `tar`,
and two separately sourced JDKs that support Java 26. Set `JAVA_HOME` to the
ordinary JDK and `ALTERNATE_JDK` to the other one. Set `ECJ` to a local copy
of `org.eclipse.jdt:ecj:3.47.0`. The script checks its SHA-256 identity
`3f3b20eb897228435ed74d7f15de7a2ca637af3156a46e1000a61230bde70562`
before it starts. Choose a new directory under an existing parent.

```bash
python3 -B -m unittest discover -s bootstrap/compiler
python3 bootstrap/compiler/reproduce.py --ecj "$ECJ" \
  --alternate-jdk "$ALTERNATE_JDK" --output fixed-point
cmp fixed-point/stage1.wbc fixed-point/stage2.wbc
```

The script exports `HEAD` twice. It ignores working tree edits and rejects
a running script that differs from the export. Each build starts without a
prior Wheeler compiler, Gradle or a dependency download. The subprocesses
run with `LC_ALL=C` and `TZ=UTC`. Each JDK runs its own verifier and VM.

| Artifact | Host | Compiler that reads the locked sources |
| --- | --- | --- |
| `trusted.wbc` | Alternate JDK | Stage 0 built with ECJ |
| `stage1.wbc` | Ordinary JDK | Stage 0 built with `javac` |
| `diverse.wbc` | Alternate JDK | `trusted.wbc` |
| `stage2.wbc` | Ordinary JDK | `stage1.wbc` |
| `stage3.wbc` | Ordinary JDK | `stage2.wbc` |

The script compares both stage-0 outputs, runs the alternate seed and
compares its output with stage 1 before it runs stage 1. Each comparison
covers the original bytes, input and output reports, and diagnostics.
The last three runs use a separate class path. Each builder compiles the VM,
package codecs and seven host files before it builds stage 0. The script checks
that only these classes enter the recovery host. The three runs must agree on
the seed identity, both header counts, compilation transitions and host limits.
A mismatch stops the build before the next seed runs.

After all five compiler builds agree, the script checks the example package.
On success the `compiler-fixed-point` CI job publishes the five compilers,
`examples/`, `fixed-point.json` and two inventory directories. The JSON records the
revision, commands, working directories, environment, parent identities,
reports and diagnostics. The `ecj` and `javac` directories list hashes by
logical path for the package inputs, Java sources, host files and generated
classes. Each includes the JDK release file. `recovery-source.json` and
`recovery.json` list the isolated host sources and classes. Both JDKs and the
ECJ jar remain opaque inputs. The two paths share the Java stage-0 sources.
Review the host origins before trusting either path. A native recovery release
has separate [ancestry requirements](#seed-ancestry).

### Recover the compiler offline

Start with the matching source tree, a local JDK for Java 26, Python 3.11 or
later and a reviewed cold build. Set `JAVA_HOME` and `EVIDENCE_SHA256`.
Obtain the SHA-256 digest of `fixed-point.json` from the reviewer through a
separate channel. A digest from the same untrusted directory as the seed
cannot establish trust. Choose a new output file under an existing directory.

```bash
python3 -I bootstrap/compiler/reproduce.py --recover fixed-point/stage3.wbc \
  --evidence fixed-point/fixed-point.json --evidence-sha256 "$EVIDENCE_SHA256" \
  --output recovered.wbc
cmp fixed-point/stage3.wbc recovered.wbc
```

The script checks the pinned record, five compiler results, parent links,
diagnostics and its own hash. It copies and checks the host sources before
running `javac`. The host checks the seed and lock before the first header
query. It checks the entire locked input before compiling. The script requires
the same compiler bytes and execution report before linking the output.

CI repeats this command from an export without Git metadata, Gradle, Java
stage 0 or the runtime package. It uses the digest of the preceding build
and publishes `recovered.wbc`. This checks recovery of that revision on the
Java VM. It does not attest to the seed's origin or promote a successor.

### Compile working tree edits

Use `--develop` to compile edits under `wheeler-compiler` before you have
reference bytes. Start from the reviewed source and seed for `--recover`.
Keep the recovery script, host sources, package manifest, core dependency,
lock and compiler policy unchanged. Use a new output path.

```bash
python3 -I bootstrap/compiler/reproduce.py --develop fixed-point/stage3.wbc \
  --evidence fixed-point/fixed-point.json --evidence-sha256 "$EVIDENCE_SHA256" \
  --output candidate.wbc
```

The pinned Wheeler seed reads the current files, including uncommitted edits.
It reads both package headers and compiles the resulting frame once. The
isolated host verifies the program, compiler entry and canonical encoding.
The script checks the report against the seed, policy, lock and output file.
It prints the new input and compiler identities with `comparison=none`.
It never runs the candidate.

The result has no independent comparison. Commit the edit and run the cold
build before using the candidate as a seed. CI tests the development command
by compiling a previous version of the sources with the current seed. It
compares every byte to the previous cold build after the command exits.

### Rebuild a changed compiler

Use the new source tree and its recovery script. Start with the previous
`stage3.wbc` and both cold builds' `fixed-point.json` files. Ask reviewers
for both evidence digests through a separate channel. You need no copy of
the new compiler. Choose a new output directory under an existing parent.

```bash
python3 -I bootstrap/compiler/reproduce.py --successor parent/stage3.wbc \
  --parent-evidence parent/fixed-point.json \
  --parent-evidence-sha256 "$PARENT_EVIDENCE_SHA256" \
  --evidence fixed-point/fixed-point.json --evidence-sha256 "$EVIDENCE_SHA256" \
  --output transition
cmp transition/successor.wbc transition/rebuilt.wbc
```

The script checks both pins and both five-stage comparisons. The revisions,
compiler archives, locked frames and compiler bytes must differ. The old
record identifies the only compiler that can start the build. The new record
identifies the script, VM sources, locked input, policy and expected output.
Both runs use the same isolated Java host as offline recovery.

The prior compiler reads the new headers and builds `successor.wbc`. The
host checks its digest, length, diagnostics and input and output reports
before running it. The successor must produce `rebuilt.wbc` byte for byte
and match the new cold build's complete execution report. The prior compiler
can take a different number of steps. Each VM invocation keeps the same
4,000,000,000-transition ceiling.

The command publishes both files together with `successor.json`, the host
inventories and the JDK release file. The record binds the two evidence
digests, both revisions, the host build and both compiler runs. `$WORKSPACE`
means the new source root. Keep both cold builds for review.

CI recreates the prior compiler at `d48ca0c99a5d7849439d4ec83d422407c159bb6e`
and checks its pinned digest. It runs the transition from the same minimal
export as `--recover` and compares both outputs with the new stage 1.
The CI pins for the two reports come from those builds. A release still
needs independent review of the inputs, host origins and rebuild evidence.

### Compare all example targets

`examples/stage0/` holds the reference artifacts for all 52 targets in
`wheeler.examples`. The host checks the package lock and selects the original
sources of each target and its reachable library modules. It orders modules
by name and saves each binary source frame in `examples/inputs/`. The script
checks every source window against the hashes in `source.json`.

The diverse compiler and stages 1, 2 and 3 compile all 52 frames in source
order. Each compiler gets a fresh 4 MiB output buffer and
at most 4,000,000,000 transitions without rewind history per target. The
host compares every output byte with stage 0 before it executes the program.
Each output directory has its own `wheeler.artifact-set.json`. For example:

```bash
cmp fixed-point/examples/stage0/variants.wbc fixed-point/examples/stage2/variants.wbc
```

Each artifact declares limits of 4,000,000 steps and 4,000,000 history
records. The VM runs 35 classical programs, including four under `quantum/`.
It checks host output, rewinds to the start or the last commit in
`calibrationcompiler`, then replays to the same final snapshot.

`HybridRun` executes the 14 quantum and three hybrid workflows on the local
state-vector targets. It restores each waiting job from a saved continuation
and checks the job ID. Replay repeats the workflow from recorded observations
without a target. Transaction abort restores classical state and discards
observations. It cannot reverse a measurement or cross the commit in
`quantumoptimizer`.

The `examples` record in `fixed-point.json` lists the inputs, program kinds,
artifact identities and compiler transitions. Classical records include host
bytes and rewind counts. Workflow records include the adapter, steps, submission
identities, measurements, globals and transaction outcome. Run and job IDs
stay local to each execution. Any diagnostic stops the build. Seed promotion
requires a separate review of the bootstrap chain.

## Present stage-0 work

Ordinary acceptance begins by rebuilding the alternate Java seed from source:

```bash
./bootstrap/gradlew -p bootstrap :stage0:clean :stage0:build
```

This command tests the Java seed alone. Run the cold build above to compare
the Wheeler stages.

Three different paths provide native evidence today:

- The bounded package compiler discovers, compiles, and executes source-backed
  cases from exact plans of at most eight modules. CI selects compiler package
  cases by complete identity before compilation and reduces canonical reports.
- The counted physical-product path binds the compiler graph to digest-checked
  archive ranges. It compiles selected modules without dependency source and
  links their retained functions through validated identity-based relocations.
  The archive index admits 1,024 entries. The module graph remains bounded at
  512 local modules, 64 externals, and 3,072 imports.
- The scalar AOT path executes a verified subset on x86-64 Linux. Stage 0 still
  owns that backend. Native execution does not imply self-hosted compilation.

The `nativemodulecompiler` and `nativecountedclosure` conformance targets
exercise the old scalar graph linker. The compiler library no longer exports
one function for each import count. Use `compileSourceSet` for separate
executable source windows or `compileInput` for a binary frame.

The `compiler` target accepts binary input. A four-byte little-endian zero
followed by a UTF-8 source selects the scalar profile. A length from 1 through
16,777,216 gives the package archive size in bytes. Append that archive and
its canonical bootstrap module manifest in that order.

Use `0xfffffffc` to inspect headers before building a package graph. Write
an unsigned 16-bit file count, then one unsigned 16-bit length and the
original bytes for each file. All integers use little-endian order. Each
of the 1 to 512 files must name a module and occupy 1 to 32,768 bytes.

The compiler reports one row per file. A row starts with the import count
in one byte, then the module name range and each import range in order.
Each range holds two unsigned 16-bit values: the byte offset from the start
of that file and the length in bytes. The compiler checks up to 64 imports
per file and 3,072 across the query. Graph construction checks duplicate
modules and binds the edges. A header report leaves `verification` and
`codeStart` at zero. A failed query writes no rows.

Use `0xfffffffe` to compile a closed set of sources in source order.
Append the file count and the zero-based root index as one byte each. Write
one unsigned 32-bit little-endian byte length per file, then the original file
bytes in that order. The frame must end with the last file. It accepts one to
eight files, each with 1 through 32,768 bytes of strict UTF-8.

A single class can omit the module header. Its functions and nominal types
keep their bare names. With multiple files, each file must name a distinct
module. The compiler reads imports from the files, rejects cycles and unused
modules, and emits dependencies before their callers.

A `quantum` or `hybrid` class must occupy the whole input without a module
header. Declare at least one register. The compiler assigns register and
circuit IDs in declaration order. A unitary method may call another unitary
method on the same register. Each method must use the register directly.
The compiler rejects recursion and expands each call at its use. A coherent
lift keeps its function ID. `Phase` and `CPhase` take finite literals. The
compiler rounds each angle once to binary64, including signed zero.

The workflow runs the entry statements. For example, `prepare(q, 0)` sets
the basis, `turn()` applies a circuit and `result = measure(q)` writes the
measurement to class state. A reverse block visits its calls in reverse
order. The classical entry contains only `HALT`.

Use `0xfffffffd` with the same lengths and source bytes to link a library.
Every file must name a module. No module may declare an entry. The root may
omit all functions. After the linker assigns IDs to the declared
functions, it appends `$library` with a single `HALT`. Source code cannot
call that entry. It takes one of the root's 64 function rows and one of its
4,096 instructions.

Only the root may declare mutable state. Its class, methods and signed state
share 256 name rows before the compiler merges equal spellings. A class with
just `main` can declare 254 globals. The compiler numbers them in declaration
order and sorts their names separately. The source-local interpreter still
accepts eight globals.

A typed `for` loop declares its local and evaluates its limit once. It tests
its condition before charging each iteration. `continue` runs the update
before the next test. `break` skips the update. In a nested `while` loop,
`continue` goes straight to that loop's test.

Use `0xffffffff` for a tool with one exact normal dependency on a library
that has no dependencies. The caller reads the expected identities from the
selected package lock. The header contains these fields in order:

| Byte offset | Field |
| --- | --- |
| 0 | `0xffffffff` as an unsigned little-endian word |
| 4 | Four unsigned 32-bit little-endian lengths, one for each payload below |
| 20 | 32-byte root package manifest digest |
| 52 | 32-byte library archive digest |
| 84 | 32-byte library package manifest digest |

Append the tool archive, tool module manifest, library archive and library
module manifest starting at byte 116. Bit 31 of the tool archive length selects
packed classical frames. In an ordinary package frame this is the high bit of
byte 3. In a locked frame it is the high bit of byte 7. Leave the marker and
all other lengths unchanged. Strip the selector before counting archive bytes.
A packed frame requires a nonempty tool archive. The selector does not enter
any package digest.

Each archive may use up to 16 MiB.
Each module manifest may use up to 262,144 bytes. All digests are raw SHA-256
bytes. The tool names the library and its exact version. Each graph must
match the package profile, target root, selected files and source imports.
The compiler links only library modules reachable from the tool. The combined
graph admits 512 modules and 3,072 imports. The input, output and compiler
scratch share the VM's 32 MiB live storage limit.

The compiler checks the `compiler` tool target, source identities and graph
before it emits a qualified root executable. All package roots use the same
typed body compiler, including roots with no imports. It resolves calls,
constructors, projections and exhaustive matches through the same declaration
tables. Expressions can use nested calls, arrays, slices and computed Boolean
guards. Both exits of a branch use function-local instruction coordinates.
A class can declare up to 256 scalar constants in any member order. A state
initializer or another constant can refer to a later declaration. A local
constant hides a bare import. `module::name` still selects the import.

The root owns the entry and globals. A dependency can declare ordinary functions,
reversible helpers and claims together. The linker qualifies each dependency
claim and binds its subject to the final function. Root claims keep their
source names. The compiler links record, variant and enum declarations even
from a module with no functions. Fields can name local types, public types
from direct imports and fixed scalar arrays. A local name hides bare imports.
Use `module::Type` to select one of two imports that export the same name.
Arrays and slices can hold local and imported nominal values. Two uses share
a descriptor when their elements resolve to the same type and their extents
match. A qualifier selects the element's module even when a local declaration
has the same name. The signature index uses the same lookup for parameters
and results. A public signature cannot expose a private type. A byte view or
slice cannot escape as a result. The locked frame admits one leaf library.

Each module gets one private variant per closed `Slot<T>` type. Its cases
are `Vacant()` and `Holding(T value)`. The compiler numbers nested slots
from the payload out. Use `long`, `boolean`, `Done`, a fixed scalar array
of up to 64 elements or another slot as the payload. The name includes
decimal array lengths and omits comments and spaces. It must fit 256 bytes
before module qualification. Each slot uses one of the module's 64 aggregate
rows, two of its 128 cases and one of its 256 fields.

The typed compiler recognizes `checkpoint()` and `commit()` as empty,
unqualified call statements. Each counts as one step. A checkpoint marks the
history in either direction. A commit discards the rewind log, so a reversible
function cannot contain one. Coverage keeps both transitions.

A `coherent rev void` method takes no arguments. Its body can add, subtract
or XOR a constant into signed state and call other coherent methods in
either direction. The verifier checks both streams even when the source
omits an inverse theorem. A checkpoint or assertion breaks coherence.

A reversible `long` function can name several binary expressions and return
one name. Each left operand must be a parameter. The right operand can be
another parameter or a signed constant. The compiler checks all bindings.
Only the returned expression fills the caller's result slot. Its inverse
checks the same operands before it restores the vacant slot.

Packing pools typed literals before the first branch target and shares
reads only while their source stays unchanged. A proof must hold for the
original instructions and the packed body. Reversible functions keep both
directions unchanged. The compiler verifies the linked container in private
storage before it copies any byte to the caller.

For admitted successful classical executions, the test report's
`workflow_steps` field carries completed transitions of the tested artifact.
It includes calls, callee bodies, executed inverse bodies, and termination.
It excludes work performed by the outer native interpreter. It is not elapsed time
or a proof bound. Native execution and report identities bind this retained count.

The separate source-local product API for root and loop calls admits 64 ordered arguments. Arguments can name
prior values, read state, or use signed and Boolean literals or constants.
A qualified name such as `product.values::VALUE` selects the imported constant
even when a local constant hides `VALUE`. Each state read uses the value at the
call site. Scalar values, UTF-8 and byte-view loans, and mutable word, byte,
region, and map loans keep their types. Qualified imported initializer,
void, and forwarded-result calls pass. A forwarded return must be exactly
`return callee(arguments);`. Unsupported expression tails reject before
publication. Its 256 call rows share 16,384 argument entries per column. Argument 65 rejects before argument or artifact publication. The
separate bounded helper compiler still admits at most seven arguments per call.
Generated inverses still reject argument-bearing calls. These are implementation
bounds, not language arity rules.

Counted archive compilation accepts the shared front's empty module qualifier
for a class-only source. Callable and claim names remain bare, with no injected
module declaration. Named sources keep their qualified names. A module has room
for 64 descriptors, including imported stubs and a library's synthetic entry.
The compiler checks serialized descriptors directly. The interpreter still
loads at most 24 functions. Block comments use the scanner's 262,144-byte
input limit. Source-product windows remain 32,768 bytes.

The bounded helper compiler can assign a signed call result to its existing
class-state slot. These calls admit zero through seven signed arguments. A prior
wrong-type or ambiguous local name rejects instead of falling back to state.
Helper selection, canonical names, and entry emission keep the destination global.
This does not provide general global tables, nominal test-body compilation, or
an inverse for argument-bearing calls.

Direct signed less-than assertions accept literals, folded constants, prior signed
locals or parameters, and the existing state slot on either side. Both operands
retain their complete signed value or slot index. Native encoding evaluates each
once in source order. False comparisons compile and trap before later mutation.
This does not supply general Boolean expressions or direct global literal-call
arguments.

Retained package-manifest products cover lexical and canonical policy, names,
paths, semantic versions, headers, target fields, selector admission and coverage,
collection policy, and row publication. Dependency and capability entry products
check capacity before field validation and ordering. They publish complete rows
before advancing counts and preserve exact failure offsets. Dependencies sort by
name. Capabilities sort by name, then path. Rejected rows leave storage untouched.
The source-list product owns traversal, ordering, coverage, and count commits for
up to 1,024 selectors per target. Failed collections retain admitted selector
prefixes, but publish neither a collection count nor a target row. Absent lists
remain valid for nonmodular targets. Present empty lists reject. Fixed manifest
words now use exact classification, not polynomial hash equality. Malformed
aliases cannot impersonate keys, kinds, or Booleans. Lock, workspace, and snapshot
readers share exact word admission without a hash-only compatibility path. Complete target
admission returns a validated tail coordinate after head, module, collection,
and test checks. The parser derives row fields without a target-result carrier.
Target capacity, adjacent ordering, publication orchestration, the remaining
collection loops, and other compiler modules still need physical integration.

Archive emission takes module and class names from lexical declaration products.
It checks class-name extents inside the owning source before publishing callable
or callable-free artifacts. Comments do not define another declaration identity.
Direct statements and loop limits resolve constants against packed name bytes.
They do not search raw source for a representative use. Unused names cannot alias
the module header, and invalid matching products cannot hide behind valid ones.

Loop bodies accept negative signed literals in declarations, comparisons and
updates. An update takes one signed literal or signed local. Both bytes of
`+=`, `-=` and `^=` must be adjacent. The compiler rejects a trailing operand
or a split operator before it publishes the artifact.

Nominal carrier coordinates name actual frame locals. They do not count the
optional serialized function result type. Final type linking preserves that
result and rejects carriers outside the frame. The linker keeps up to
1,048,576 type rows in 2 MiB of private storage. It checks the descriptor ID
before packing each row and writes the full four-byte code to the artifact.
Complete type-linker artifacts and typed-call execution remain distinct from
nominal source compilation.

Imported nominal source writers share a checked declaration encoder. Temporary
IDs cannot overwrite their record or variant kind tag. Complete selection, type,
and byte windows validate before any caller storage changes. These fragments
remain scaffolding, not retained semantic artifacts.

The final product publisher measures section extents before allocating artifact
storage. It verifies the complete private container before changing caller
output. Invalid code, types, entry, or proofs leave every caller byte unchanged.
Accepted publication preserves the unused output tail. Framing checks alone do
not establish executable validity.

`verifyLinkedArtifact` also checks quantum and hybrid artifacts. They carry
workflow and quantum sections after code, then any proofs. The verifier
checks the sorted name bytes before looking up register, circuit and proof
IDs. It accepts registers of 1 through 62 qubits, up to 4,096 circuits,
131,072 circuit operations in total and 131,072 workflow steps. The last
step must be the only `HALT`.

A dynamic circuit starts with preparation. Each measurement writes a fresh
result slot. A circuit can write up to 4,096 slots. A conditional gate must
read an earlier result. Reset allows another use of the qubit and keeps its
old result. A lift must name a coherent method. Circuit proofs check unitary
bodies and use circuit IDs. Equivalence requires the same register and equal
operations after adjacent inverse pairs cancel. `verifyArtifact` rejects
workflows because the classical interpreter would skip their effects.

Counted classical certificates carry generated-inverse or static-step claims.
The product boundary retains both argument words and rejects circuit rules rather
than rebasing circuit subjects as functions. Final verification checks a step
claim against the composed body and manifest limit.

The scalar constant evaluator now accepts exact expression-token windows against
counted products. It shares declaration precedence, consumes the complete window,
and checks equality-token adjacency. Dependency source is not an input to a
product-only evaluation.

Source classical claims now bind through shared member fronts and counted local
callables. Qualified callable names must name the source module. The source table
retains up to 64 inverse or positive signed step claims and copies each name into
at most 256 bytes. A separate two-column origin table retains declaration byte
starts and lengths, including visibility modifiers through the final semicolon.
Its claim ordinal joins the unchanged five semantic columns. Malformed batches
change no caller name, semantic cell, or origin cell. These are bound claims,
not accepted proofs of final code. Ordinary structured compilation
binds them from the complete detached scalar packet before artifact composition.
The archive boundary validates every packet row, including unused constants.
Identifiers and module qualifiers share a copied view with both starts rebased.
The reduced body columns do not replace that seven-column expression packet.
The classical artifact publisher consumes the same five-column claims, preserves
both argument words, and merges proof names into the existing canonical string
table without duplicating IDs. It verifies the final private container before
publishing bytes or identity. Claim-free ordinary modules reuse private scratch
without allocating new owned buffers. Generated-inverse coverage remains a
separate homogeneous-callable policy. Native test execution checks the selected
entry and its claims through the same typed passes as the package compiler.

`projectSourceClaimOrigins` blanks a validated origin window in a private source
copy. It checks the whole ordered, nonoverlapping batch and UTF-8 byte boundaries
before changing a byte. Line endings, source length, and all other bytes survive.
The caller retains the original semantic claims. This projection neither proves
source absence nor decides a bound against primitive placeholders.

Source-local artifacts now retain up to eight declared signed globals, including
unused state and full signed initial values. Initializers consume the complete
scoped scalar packet, not dependency bodies. Callable and callable-free archive
paths share canonical name ordering and write global descriptors before final
verification. Shared spellings reuse string IDs. Adding a global also remaps
class and callable name IDs where necessary. Invalid later declarations cannot
publish earlier globals. Root scalar reads and stores use frame or global
locations. You can assign a signed or Boolean value to an earlier local or
parameter. A signed local accepts `+=`, `-=` and `^=`. A Boolean local accepts
`^=`. For example, `total += total + 1` reads the original `total` before
updating its slot. Global updates evaluate the right side, load the old global
into the next local, update it and store it back at its declaration ordinal.
Binary values reserve two operand locals plus their result. Complete artifact
and callable execution checks compare against independent stage 0. They do not
establish general scope admission or nested global lowering. Root assertions now
share those locations and scalar emission. A predicate
must produce a Boolean, and literal-left comparisons preserve operand order.
Complete type/code preflight precedes publication. False assertions compile and
reject at runtime without changing the failing instruction's machine state.
Root signed call results also store at validated declaration ordinals.
Argument preparation and one result local precede the store, without a synthetic
global local. Nested call assignments reject until their owning lowering path
can bind the destination. A helper can read or forward `borrow bytes` as a
`borrow byteview`. Writes require `borrow mut bytes`. The host still requires
`borrow byteview` for binary input.

The compiler orders imported signatures by direct import rank and all 32 bytes
of the callable identity. Repeated calls share one verifier stub. Each call
keeps its own relocation without reopening dependency source. The standalone product path still needs native
global-instruction linking, global conditions, nested control and nominal entry
composition.

An exact `assert(global == literal)` uses zero-local `EXPECT_EQ` when the state
declaration precedes the assertion. Source-global products retain the original
declaration-name byte range for this selection. Later declarations, named
constants, and other predicates retain their generic scalar instructions.

Active source leases now accept exact immutable ASCII archive ranges. The publisher
validates the complete range before copying into one of eight generation-checked
slots. Symbol and callable intake no longer create an intermediate archive copy.
Scheduling uses two regions and seven buffers for any admitted module count,
including 512. This preserves the 32,768-byte source limit and removes per-owner
lifetime-buffer consumption from scheduling.

Counted archive compilation takes an explicit deployable, tool, or library target
kind. Executables bind exactly one ordinary `entry void main` and retain its
source-local ordinal. Their artifacts omit the synthetic library name and
function and terminate the selected body with `HALT`. Libraries retain their
canonical synthetic entry. The admitted source body profile does not expand
merely because entry binding succeeds.

Source binding and bytecode verification share the six canonical host-loan shapes.
Native verification selects the manifest entry rather than requiring the final
function. Calls and proofs may name later helpers, subject to their existing
signature, inverse, and actual-code checks. Entry and helper claims verify before
complete artifact hashing and publication. Relocation reports use the same
prepublication result record rather than allocating a replacement afterward.

Callable coordinate staging now uses the shared member, modifier, parameter, and
type fronts. It preserves source-relative module names and archive-relative
callable and parameter ranges. Its mutable columns are private scratch, not
published products. The closure owner validates every module before publishing
rows and reports. The aggregate adapter consumes this staging boundary through
its counted, claim-free primitive compiler. Original claims and globals still
need their aggregate coordinate joins before final nominal publication. The
adapter keeps carrier rows private through compilation and composition. Separate
phases bind original values and resolve supplemental operations. The adapter
validates every output backing before owned staging allocation, then constructs
the complete report before publishing any caller output. The counted compiler
borrows its selected source window without an additional exact-source copy.
Late nominal rejection preserves every caller buffer, not just the artifact and
identity. The remaining aggregate orchestrator still needs native frame extraction.

The structured compiler drops the dependency name index before it allocates
body and instruction tables. It keeps the signatures of local functions and
called imports. Loop and call writers share the same physical frame. The
compiler publishes relocations only after checking the complete artifact.

Local target binding handles the complete qualified name. Its byte walk uses
the sum of the qualifier bound, the `::` separator, and the identifier bound:
`256 + 2 + 256`. Neither name component may exceed 256 bytes.

Root manifest facts now reach final emission as an immutable product, not a
borrowed artifact view. Source-local emission shares its byte encoder. Name and
entry binding validate complete owner windows before rebasing. This closes one
metadata handoff, not complete nominal source compilation.

Source keywords, Boolean literals, primitive types, intrinsics, and native test
metadata now use exact word codes instead of token hashes. The fixed vocabulary
contains 92 spellings and does not limit identifier length. The longest intrinsic,
`setOutputLength`, takes a mutable bytes loan and a signed length. A compiled
entry can read a byte view, write bytes and publish the used part of the output.

The scanner admits
source whitespace, including tabs and Unicode separators but not nonbreaking
spaces. The exact set is `U+0009..U+000D`, `U+001C..U+0020`, `U+1680`,
`U+2000..U+200A` except `U+2007`, `U+2028..U+2029`, `U+205F`, and `U+3000`.
Line comments end at carriage return or line feed. ASCII classification does not
enter the Unicode whitespace helper. Test discovery indexes recognized names
before selection instead of reclassifying earlier token prefixes for every name.

The test runner checks class declarations and resolves type names before it
filters tests by tag. A misspelled declaration such as `tetU void run() {}`
stops the run. A valid class with no matching tests can return an empty report.
For each selected test, the runner rewrites its entry and passes the root
and its imports to `compileSourceSet` in separate windows. The typed compiler
resolves nominal types and lowers the selected body before execution.

Source aggregate products now admit `enum Flag { case Ready; }` as a nonempty,
payload-free variant. Enum tags follow lexical case order. Ordinary variants keep
declaration order. The unchanged 64-aggregate and 128-case bounds apply before
caller publication. An enum's name and each case name fit at most 256 copied bytes.

The evidence tests derive their graph and archive from checked-in source.
Comparable products match stage 0 byte for byte. Every selected imported-call
product matches complete frame metadata and forward/inverse instructions after
identity relocation. The tests also verify the linked container and pin its
identity. These subset checks do not establish a complete compiler fixed point.

## Platform ABI and native image plans

The first native profile has a canonical platform descriptor. It fixes loader
format, architecture, minimum OS ABI, little-endian 64-bit pointers, page and
alignment rules, resource bounds, CPU features, baseline libraries, and an exact
host-service set. Required services cover process arguments and exit, standard
streams, capability-relative file access and atomic replacement, directory
manifests, and raw page reservation, release, and protection. Monotonic deadlines
and target submission are optional named services.

Host calls use fixed-width scalars, checked byte spans, owned handles, and stable
status codes. They do not pass host objects or exceptions through Wheeler frames.
Profile 1 has no environment, wall-clock, network, random-device, unrestricted
path, dynamic-loader, or process-creation service. A host cannot grant one by
quietly noticing that its operating system has it.

`PlatformAbi` emits canonical schema-1 bytes and their SHA-256 identity.
`NativeImagePlan` binds that identity beside the portable WBC, capsule, backend,
runtime, compiler, sysroot, provider closure, options, link arguments, target,
runtime mode, and sealing and stripping policy. The plan identifies build inputs.
Unsigned native bytes receive a separate PREV. `UnsignedNativeImageRecord`
binds complete adapter-verified format, target, plan, ABI, capsule, PREV, and byte
count. `NativeImageSigningRecord` separately binds ELF repository signatures,
Apple code signatures, or PE Authenticode distribution bytes and evidence.
Signing products cannot alter the plan or PREV. `image record-elf`,
`record-macho`, and `record-pe` publish unsigned records. `record-signing`
publishes attached Apple or Authenticode metadata. `record-repository-signing`
requires a domain-separated Ed25519 authorization and a matching key in one
enabled repository policy entry. These commands do not invoke a signer. Apple
notarization and Authenticode certificate validation remain outside this profile.

Platform ABI, image plan, output, and signing records have strict 16 KiB canonical
parsers. They reject malformed UTF-8, schema or field drift, unknown values,
reordered records, comments, trailing data, and numeric overflow rather than
repairing transport.

The format-neutral application capsule is also fixed. Its bounded binary header
carries exact lengths and counts. One root binds the package instance, selected
target, qualified entry function, WBC, runtime mode, required capabilities, and
runtime, bytecode, proof, target, platform, and limit profiles. Sorted package
receipts bind repository, package revision, build input, PREV, export, and package
instance evidence without performing runtime resolution.

A sorted entry table carries WBC, immutable resources, proof data, native provider
data, and provenance. Each uncompressed entry has one logical name, SHA-256
identity, checked absolute range, power-of-two alignment, and fixed flags. The
sole startup flag belongs to the root WBC. Padding is zero, the transport is
consumed exactly, and SHA-256 of the complete canonical bytes is the capsule
identity. Schema 1 admits at most 128 entries, 64 receipts, 32 capabilities, and
32 MiB in total.

`wheeler image inspect <application.capsule>` verifies this framing and renders
root, profile, receipt, and entry metadata without execution. `wheeler image
verify <application.capsule>` additionally verifies and canonically re-encodes
every WBC, then requires the startup WBC's entry function to match the root
exactly. Both commands consume one bounded physical file and perform no package
resolution, adjacent lookup, extraction, provider loading, or capability grant.

Format-neutral embedded startup accepts the retained capsule bytes and an explicit
launch context. Capsule, runtime, bytecode, proof, target, platform, and limit
identities must match. The sorted capability grant must equal the root request and
the verified entry's no-input, UTF-8, binary, output, or duplex signature. Startup
rejects AOT, nonclassical roots, and external proof or native-provider payloads,
then executes one fresh root exactly once. It never accepts a path.

The first native adapters emit position-independent ELF64 for x86-64 or AArch64
Linux, static Mach-O for arm64 Darwin, and PE32+ for x86-64 or arm64 Windows.
One R-X segment or section contains a fixed image-relative locator and exact
runtime text. A separate page-aligned R-- segment or section contains the capsule.
ELF keeps the stack nonexecutable and omits section headers. Mach-O fixes page-zero,
arm64 entry state, and platform-version commands. PE fixes DOS, COFF, optional,
data-directory, section, alignment, and padding fields. No format maps writable
executable bytes. Verification checks every loader field and identity, rebuilds
exact bytes, and publishes the unsigned PREV only after success. Runtime text is
an input bound by the image plan. Signing and notarization remain separate output
identities.

`wheeler image build-elf`, `wheeler image build-macho`, and `wheeler image
build-pe` consume exact physical capsule, runtime, plan, and ABI files. They verify
all WBC before construction, self-verify the selected image before atomic
publication, and print the unsigned PREV. Their matching `inspect-elf`,
`inspect-macho`, and `inspect-pe` commands report canonically verified structure,
identities, and ranges. The verify commands additionally check every WBC and the
exact root without execution.

`wheeler image runtime-elf-x86-64 -o <runtime.bin>` atomically publishes the
first maintained x86-64 Linux entry shim. Its 113 import-free bytes locate
mapped ELF capsule framing without reopening the image, check the locator and
capsule magic, complete one fixed standard-output write, and exit through the
kernel. This proves loader entry and two host-service leaves. It does not verify
WBC or execute the capsule root. No complete native runtime or recovery image
ships yet.

`wheeler image runtime-elf-x86-64-aot <root.wbc> --capsule
<application.capsule> -o <runtime.bin>` adds the first native backend leaf.
Lowering verifies every capsule WBC, the exact root bytes and function, AOT mode,
and entry capabilities. The loaded runtime compares the complete mapped capsule
with one immutable copy of those verified canonical bytes before application
execution. The former unbound WBC-only path is gone. It accepts one canonical classical WBC containing one
zero-initialized `status` global, up to 31 additional shared signed globals, one
to twenty-four dense functions, bounded constants, checked global addition and subtraction, global XOR and
expectations, shared swaps, logged global replacement, forward checkpoint and commit markers, scalar updates, checked signed arithmetic, bitwise and 32-bit rotate operations, comparisons, assertions,
status reads and helper-owned status publication, forward branches and 4,096-iteration checked loops, bounded
recursive signed-result, Boolean-result, or void calls and parameterless forward or inverse
helper calls, up to sixteen exact signed or Boolean arguments, status stores, returns, and halt. Recursion stops at 64
simultaneous calls. Six arguments use the private register order. Up to ten more
use one aligned caller-owned stack area. An output-bearing entry may retain
up to 4,096 constant application bytes and 64 locals. An exact
`byteview, bytes` or `utf8, bytes` entry may instead read up to 4,096 complete
stdin bytes and
compute bounded stdout and process status at runtime. Canonical reborrows may
carry those byte handles through bounded helper calls. Signed and Boolean helpers
may fill and exactly clear caller-owned result slots through forward and inverse
relations. Those inverse calls prove current state and do not claim history rewind.
One 65,536-instruction fuel
cell bounds the selected entry and complete helper call tree. Other entries retain up to 256 locals and 512 instructions per function.
Computed values 0 through 124 become distinct x86-64 Linux process statuses. Unsupported
programs reject without projection or fallback. Output-bearing AOT replaces the
fixed loader probe with exact source-declared bytes. Dynamic I/O repeats native
reads until EOF, rejects input byte 4,097, validates status before output, and
reports that status as input-dependent. Borrowed helpers retain the same frame
bounds and cannot return or store handles as scalar values. Fuel instruction
65,537 traps before an effect and before application output publication. Typed
UTF-8 input uses strict RFC 3629 validity, scalar count, scalar, and width
operations without locale or replacement. Helpers share all scalar global state,
including status. One status writer must be reachable from the entry. The checked
entry epilogue alone commits final process status. The status-73 fixture launches
as a complete capsule-bound AOT ELF. General classical bytecode execution remains.

## Deriving the profile and graph

Publish the accepted feature contract:

```text
wheeler bootstrap-features \
  --profile bootstrap-1 \
  --output wheeler.bootstrap-features.yaml
```

Unknown profiles fail without output. Schema 1 contains exactly seventeen sorted
version-1 features:

```text
affine-borrows
boolean-scalars
bounded-loops
byte-output
byteview-input
checked-arithmetic
compile-time-constants
exhaustive-variants
fixed-scalar-array-fields
generated-inverse-proofs
module-linking
nominal-records
owned-regions
signed-scalars
static-calls
strict-utf8-input
word-buffers
```

Derive the compiler module graph from the canonical source archive:

```text
wheeler bootstrap-modules \
  --source-archive wheeler.compiler.wpk \
  --output wheeler.bootstrap-modules.yaml
```

The module manifest names schema, profile, root, external modules, and every local
module's canonical name, source path, source identity, and sorted imports. The
checker requires unique paths, closed local imports, declared externals, rooted
reachability, and an acyclic graph.

Schema ceilings are 10,000 local modules, 10,000 external modules, and 100,000
direct imports. The current native identity path accepts 512 local modules, 64
externals, 3,072 imports, and 262,144 input bytes, which covers the present
compiler graph.

## Options and limits

Schema 1 keeps the source-order frame layout and its original identity:

```yaml
schema: 1
compiler:
  profile: "bootstrap-1"
  source-maps: false
```

Source maps may be enabled only when normalized logical source identities enter
canonical output. Schema 2 adds `packed-frames: true` after `source-maps`. A
source-order build must use schema 1. Each layout has one encoding.

The schema-1 limits record is:

```yaml
schema: 1
limits:
  source-bytes: 16777216
  tokens: 100000
  nesting: 256
  declarations: 10000
  symbols: 10000
  instructions: 1000000
  diagnostics: 1000
  heap-bytes: 268435456
  stack-depth: 1024
  steps: 10000000
```

Each of these ten fields accepts a positive canonical integer up to
1,073,741,824. Schema 2 preserves those limits and appends two fields in order:

```yaml
  output-bytes: 4194304
  committed-transitions: 4000000000
```

Both host limits must be positive. The example shows their maxima. The first
sets the size of the VM output buffer. The second limits the number of calls to
`stepWithoutRewindHistory` that can commit during a compiler run. The host checks
this limit before each transition. The `steps` field still governs `run()` and
static step certificates in the emitted program.

`bootstrap/compiler/wheeler.compiler-options.yaml` and
`bootstrap/compiler/wheeler.compiler-limits.yaml` select the physical compiler
policy. The compiler uses packed frames, no source maps, 32,768 bytes and 4,096
tokens per source, 131,072 instructions across both directions, 32 MiB of live
storage, and 4,000,000 program steps. Both derivations must use the same records.
The Java and Wheeler decoders reject missing fields, excess values and changes
in field order before publishing an identity.

## Toolchain provenance

Each ordinary and diverse toolchain uses canonical
`wheeler.toolchain.yaml`:

```yaml
schema: 1
toolchain:
  kind: "independent-stage0"
  source: "<sha256>"
  builder: "<sha256>"
  dependencies: "<sha256>"
  environment: "<sha256>"
```

`kind` is `recovery-seed`, `independent-stage0`, or `host-source`. The remaining
fields bind reviewed source, builder, closed dependencies, and normalized
environment.

The category alone proves no independence. Promotion requires distinct complete
provenance and compiler identities, followed by review of the derivations.

## Seed ancestry

`wheeler.seed.yaml` binds one seed artifact to kind, target platform, output
identity and length, source revision and identity, build command, working
directory, builder, closed dependencies, environment, parent, and independent
attestations.

Accepted kinds are `alternate-stage0`, `recovery-release`, `system-toolchain`, and
`opaque-root`. An opaque root has no source or parent and must state origin,
transport, acquisition date, and reason. Other kinds require source
correspondence.

The seed-chain index uses SHA-256 identity of canonical record bytes. Every parent
and attestation must be present. Parent walks must be acyclic. An attestation names
the same source and output under a builder identity unused by the subject or
another attestation.

This forms a closed evidence graph. It cannot transform an opaque root into
source-derived bytes.

`wheeler.recovery.yaml` binds the graph, opaque-root totals, source archive, lock,
options, limits, fixed-point result, diverse-compilation result, acceptance set,
and parent recovery release. Validation rederives chain and opaque totals.

## Evidence command

The final stage-0 gate is:

```text
wheeler bootstrap-manifest \
  --source-archive wheeler.compiler.wpk \
  --source-lock wheeler.package.lock.yaml \
  --feature-manifest wheeler.bootstrap-features.yaml \
  --module-manifest wheeler.bootstrap-modules.yaml \
  --options-manifest wheeler.compiler-options.yaml \
  --limits-manifest wheeler.compiler-limits.yaml \
  --ordinary-toolchain ordinary-toolchain.provenance \
  --ordinary-compiler stage0.compiler \
  --ordinary-runtime stage1.runtime \
  --ordinary-verifier verifier.wbc \
  --stage-1 compiler-stage1.wbc \
  --stage-2 compiler-stage2.wbc \
  --ordinary-diagnostics ordinary.diagnostics \
  --diverse-toolchain diverse-toolchain.provenance \
  --diverse-compiler trusted.compiler \
  --diverse-runtime trusted.runtime \
  --diverse-verifier trusted.verifier \
  --diverse-output compiler-diverse.wbc \
  --diverse-diagnostics diverse.diagnostics \
  --acceptance-artifacts acceptance \
  --output wheeler.bootstrap.yaml
```

Every file argument names a physical nonsymlink file no larger than 16 MiB. Only
the two diagnostic files may be empty. The acceptance directory contains a closed
canonical artifact set and must include the compiler fixed point.

The command checks each input before and after reading, strictly decodes the
compiler archive and lock, validates profile and graph closure, hashes every
module source, independently decodes and re-encodes compiler artifacts, compares
complete bytes and diagnostics, verifies distinct derivations, and rederives the
acceptance-set identity. It never executes a candidate artifact.

## Canonical bootstrap manifest

Schema 2 binds twenty-one lowercase SHA-256 identities:

```yaml
schema: 2
source:
  archive: "<sha256>"
  manifest: "<sha256>"
  lock: "<sha256>"
  profile: "bootstrap-1"
  features: "<sha256>"
  modules: "<sha256>"
  options: "<sha256>"
  limits: "<sha256>"
ordinary:
  toolchain: "<sha256>"
  compiler: "<sha256>"
  runtime: "<sha256>"
  verifier: "<sha256>"
  stage-1: "<sha256>"
  stage-2: "<sha256>"
  diagnostics: "<sha256>"
diverse:
  toolchain: "<sha256>"
  compiler: "<sha256>"
  runtime: "<sha256>"
  verifier: "<sha256>"
  output: "<sha256>"
  diagnostics: "<sha256>"
acceptance:
  artifact-set: "<sha256>"
```

Construction enforces:

```text
ordinary.stage-1 == ordinary.stage-2
ordinary.stage-1 == diverse.output
ordinary.diagnostics == diverse.diagnostics
ordinary.toolchain != diverse.toolchain
ordinary.compiler != diverse.compiler
```

These relationships remain evidence components. Review, reproducible host builds,
strict verification, source comparison, and independent derivation complete the
trust case.

## Publication

A recovery candidate contains the compiler artifact, canonical source archive and
lock, bootstrap manifest, every provenance input, and the closed acceptance set.
Publication is content-addressed and all-or-nothing.

Cache paths, aliases, URLs, CI numbers, wall time, and usernames are transport
details outside artifact identity. The bootstrap manifest is generated and never
hand-edited. Losing a referenced provenance object makes the candidate
unverifiable and ineligible for promotion.

The [package appendix](packages.md) defines the archive, lock, repository, and
artifact-set identities used here.
