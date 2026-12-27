# WIP-0044: Counted native compiler closure execution

| Field | Value |
| --- | --- |
| Status | Implementing |
| Owners | Wheeler compiler, bootstrap, package, and conformance maintainers |
| Created | 2026-08-07 |
| Updated | 2026-09-09 |
| Area | Self-hosting, module closure, linking, bootstrap |
| Depends on | WIP-0007, WIP-0009, WIP-0043 |
| Supersedes | None |
| Superseded by | None |

## Summary

The native compiler shall consume the canonical compiler package closure without an arity-shaped frame. WIP-0043 proved graph-complete execution for the seven-source recovery frame. This WIP replaces that transport bound with counted closure tables already validated by bootstrap evidence.

The target is the physical compiler closure, not an intermediate collection of larger tuples. The [self-hosting status map](self-hosting-status.md) points to the current graph and physical evidence. Native closure metadata already admits 512 local modules, sixty-four externals, 3,072 imports, and 262,144 canonical manifest bytes. Package-target validation admits 512 targets, 8,192 source selectors, 512 dependencies, 512 capabilities, and 131,072 tokens within the same manifest-byte ceiling. The compiler shall use those facts instead of reconstructing another graph format.

## Problem

`NativeModuleCompiler.w` receives zero through seven imported source frames followed by one root. That boundary is useful differential evidence and an unsuitable compiler interface. Raising it to eight by adding another loan would preserve the defect.

A self-hosting compiler needs:

- one validated package source archive.
- one validated rooted module manifest.
- counted module and import tables.
- deterministic source offsets independent of archive arrival.
- bounded work storage for active linking.
- executable-owner metadata whose size follows the closure, not a record constructor.
- one final root artifact published after complete verification.

The archive, manifest, package lock, and compiler options already have validate-before-identity codecs. Native compilation must consume those identities without weakening them.

## Goals

- Accept the canonical compiler archive and bootstrap module manifest as physical inputs.
- Revalidate package, source, path, module, import, and root identities before planning.
- Reuse the 512-module and 3,072-import closure ceilings.
- Replace packed forty-nine-bit graph facts with counted node and edge columns.
- Preserve canonical dependency-import and root-import order.
- Keep only bounded active linked sources mutable.
- Carry executable-owner identity through arbitrary closure depth.
- Publish one verified artifact or no artifact.
- Retain the seven-frame API only as a conformance fixture.

## Non-goals

- Add records, variants, aggregate layouts, or arbitrary ownership calls. [WIP-0045](WIP-0045-counted-native-module-symbol-products.md) owns those module products.
- Increase any package-schema ceiling.
- Infer source modules from directories.
- Trust archive order, manifest order, cache order, or allocation order.
- Check in `wheeler.bootstrap.yaml` before fixed-point and diverse-compilation evidence exists.

## Inputs

The compiler receives four immutable physical inputs:

1. canonical `wheeler.compiler.wpk` bytes.
2. canonical `wheeler.bootstrap-modules.yaml` bytes.
3. the selected root module name.
4. exact compiler options and limits identities.

Each physical evidence file remains nonsymbolic and at most 16 MiB. The package archive and module manifest must agree on every source path and SHA-256 identity. The selected root must be reachable and belong to the compiler tool target.

No input receives a trusted identity before complete structural and semantic validation.

## Closure plan

The closure plan uses counted fixed-capacity columns:

```text
ClosurePlan {
    module_count
    import_count
    root_module
    module_name[module_count]
    source_path[module_count]
    source_start[module_count]
    source_length[module_count]
    first_import[module_count]
    direct_import_count[module_count]
    import_target[import_count]
    import_rank[import_count]
    leaf_first_order[module_count]
    executable_owner[module_count]
}
```

Names and paths refer to validated ranges in immutable manifest or archive storage. Imports refer to module indices only after complete binding. `import_rank` preserves the dependent header. Frame arrival has no representation.

The planner rejects a cycle, detached source, duplicate module or path, unbound import, source-identity mismatch, count overflow, offset overflow, or changing input before publishing the plan.

## Execution

Execution follows leaf-first order. A source may be in one of three states:

- immutable archive source.
- active linked source.
- released linked source whose facts have been transferred to all dependents.

The compiler does not reserve 32,768 mutable bytes for every module. It allocates bounded work slots for active frontier sources and checks liveness before reuse. Immutable archive bytes remain the source of truth.

Constant-only edges run before executable edges for one dependent. Executable owners follow dependent import rank. Exact repeated constants and executable owner groups are retained once. The root compiles only after every selected dependency has completed.

## Ownership

Archive and manifest inputs are shared byte-view loans. Plan columns live in one owned region. Every active linked source has one owner and one slot generation. Reuse requires the prior owner to be destroyed and the generation to advance.

A source range never outlives its archive or manifest loan. A linked UTF-8 owner never outlives its work slot. The final artifact borrows neither.

## Determinism

The manifest module table, dependent-header import rank, and leaf-first plan order are authority. Hash-table iteration, archive entry order, frame order, allocation addresses, and worker completion order are not.

Equal validated inputs and limits produce equal plan columns, linked source, `.wbc` bytes, diagnostics, and transition counts.

## Limits

The first implementation retains existing proved ceilings:

- 512 local modules.
- sixty-four external modules.
- 3,072 imports.
- 262,144 manifest bytes.
- 32,768 bytes per physical or active linked source.
- 16 MiB per physical evidence file.

The work-slot profile owns eight active sources and `8 * 32,768 = 262,144` mutable source bytes. Four eight-word metadata columns bring `ACTIVE_SOURCE_SLOT_ARENA_BYTES` to `262,144 + 4 * 8 * 8 = 262,400`. The slot count remains independent of the module limit.

[WIP-0513](source/WIP-0513-immutable-source-lease-ranges.md) removes temporary archive copies from lease publication. Symbol and callable intake copy only the published active source for scanning. Scheduling consumes immutable archive ranges directly and owns seven buffers for any admitted module count. The original three-method physical selection passes after this change, with unchanged source and VM limits.

## Migration

1. Decode archive source offsets without copying source payloads.
2. Join archive paths and identities to the validated module manifest.
3. Materialize counted node and import columns.
4. Reproduce seven-frame scalar artifacts through the closure executor.
5. Add bounded active-source slot allocation and generation checks.
6. Compile progressively larger real compiler subclosures.
7. Retire the seven-frame API from production entry points.
8. Compile the complete physical compiler closure.

Compatibility wrappers do not remain in production. The seven-frame path stays only where differential tests need a small physical fixture.

## Progress

- [x] Core ranged SHA-256 admits every block in a 16 MiB physical evidence file. Input loading, schedule expansion and block compression share three buffers. Each phase fits the native frame of 256 locals. Digest checks cover a full block followed by two padding blocks and rewind.
- [x] `compiler/closure/ArchiveSources.w` validates the outer archive digest, every entry digest, canonical sorted paths, complete framing, and exact path/data offsets before publishing any column.
- [x] Archive source columns admit 1,024 entries. Entry 1,025 fails before hashing or mutation. WIP-0478 widens archive columns and WIP-0479 carries their coordinates through closure planning.
- [x] `PackageTarget.w` parses the complete canonical package manifest and binds one untested `compiler` tool target to the bootstrap root module and source path. Noncanonical layout and another target kind publish nothing.
- [x] Package syntax, names, paths, semantic versions, and manifest parsing moved under `compiler/packages`. The package library consumes those compiler-owned modules instead of carrying another parser.
- [x] Three-entry evidence checks physical path and payload offsets. Damaged outer evidence preserves caller columns.
- [x] `compiler/closure/ModuleManifest.w` owns canonical syntax, binding, root, cycle, and reachability validation. Conformance identity publication calls that owner.
- [x] `ArchiveModuleSources.w` joins every manifest-selected physical compiler module to exact digest-matching archive ranges. A mismatched source identity leaves publication untouched.
- [x] The manifest parser materializes counted module, external, import-owner, and resolved-target columns through 512 modules and 3,072 imports. Graph validation traverses each selected owner's counted edge window instead of rescanning all imports.
- [x] `PackageManifest.w` parses target rows and the two trailing collections in separate frames. A missing section at the end of an exact token window returns an error at offset zero. `ConstantExpressions.w` checks a signed magnitude inside its expression before reading it. Both modules fit the 256-local frame.
- [x] `CompilerInputs.w` opens the archive and manifest for both physical compilation and the eight-module fixture. `ClosurePlan.w` checks every module and import name against its source header before the caller consumes the plan. Missing, extra and substituted edges reject even when all source digests match.
- [x] The serialized `compiler` executable compiles a 257-module constant chain from the archive and manifest. `CompilerExecution.w` uses the same module products for a lone root, scalar imports and callable dependencies. The byte comparison uses the original module graph.
- [x] The binary compiler entry also links local callable dependencies with primitive signatures. A 26-module executable matches stage 0 byte for byte, runs, rewinds and replays.
- [x] `PackageFrames.w` checks one exact normal dependency against the root manifest, library archive and library manifest digests in the lock. Each graph matches its own profile and selected sources. A missing source or mismatched digest leaves the output untouched.
- [x] `LockedPackages.w` resolves external names, marks their library dependencies and walks the joined graph from the tool root. Interleaved local and library calls match stage 0 byte for byte. A shared direct and transitive import receives one function ID. The combined graph still admits 512 modules and 3,072 imports.
- [x] A 257-module chain plans and classifies with its root last. The complete physical compiler closure plans and classifies without truncation.
- [x] Every physical compiler source is at most 32,768 bytes and classifies within 4,096 semantic tokens. Shared loop-body layouts brought the last oversized source below the archive publication ceiling. Backend statement, compiler-core, and local-type owners replaced the earlier oversized modules.
- [x] `ClosureSchedule.w` checks the complete permutation and source ranges
  before acquiring a slot. The eight-module fixture checks contiguous
  import windows, unique targets and ranks before it copies a source.
  Both paths fit 256 locals per function.
- [x] `SmallClosureExecutor.w` bridges an exact seven-import counted fixture to the differential executor. Direct constants, a redundant DAG, three executable owners beside four constants, and private helper edges match stage 0 byte for byte from package and manifest inputs.
- [x] `CountedConstantExecutor.w` consumes counted closure and product columns directly. A 257-module executable forwarding chain compiles without `BoundedGraphPlan` or dependency source.
- [x] Only `wheeler-conformance` builds the seven-frame API and `GraphExecutor.w`. The compiler tool and library omit the old wrappers. The typed compiler matches the counted fixture and stage 0 on all four eight-module graphs with the source order reversed.
- [x] `ActiveSourceSlots.w` owns eight active linked sources, exact 32,768-byte publication, generation-checked leases, lowest-slot reuse, deterministic exhaustion, and byte destruction on release.
- [x] `ClosureSchedule.w` stages every source in leaf-first order, transfers no archive loan, releases each lease after staging, and publishes per-module slot generations only after the complete pass. The 257-module chain reaches generation 257.
- [x] WIP-0045 owns semantic module products. Scalar compilation transfers validated declarations and values instead of retaining linked source. The callable phase publishes typed physical compiler signatures and body ranges. The graph-derived evidence test owns their current counts. WIP-0049 now compiles complete primitive local classes against imported signatures without dependency bodies.
- [x] WIP-0105 represents unwritten owned-buffer pages sparsely without changing logical quotas, snapshots, rewind, or observations.
- [x] WIP-0115 dispatches committed transitions through the implemented root-task profile without a singleton runnable-set search.
- [x] WIP-0123 closes exact local Boolean call-conditioned literal returns. WIP-0125 removes transient task-status writes from successful committed root transitions. Complete selected physical evidence with 62 callable-bearing direct routes passes in 18 minutes and 43 seconds under the fixed deadline.
- [x] WIP-0134 indexes operand roles directly, fuses immutable frame updates, and consumes owned-storage preflight once. A same-host `ResolvedReturnCallKinds.w` route falls from 286.44 to 273.59 seconds with byte-identical output.
- [x] WIP-0158 gives no-history owned buffers private committed chunks while preserving persistent snapshots and rewind boundaries. The same focused physical route remains byte-identical and falls to 230.90 seconds under sustained host load.
- [x] The complete physical compiler closure compiles. The cold build compares all bytes of the packed tool after each locked rebuild.
- [x] The binary entry returns module and import ranges for the recovery launcher. `ClosurePlan.w` reads up to 512 original source windows through the same header pass as source compilation. A bad final window leaves the caller buffer unchanged.

### Metadata lookup maintenance

Module lookup compares validated names once per binary-search probe. The same
three-way comparison enforces canonical module, external, and import order.
It compares bytes and then lengths, without a hash shortcut or scratch cache.
Source-path equality retains its separate 256-byte window.

The name scanner admits all 128 name bytes without charging the closing quote
against those iterations. The former loop rejected the last admitted byte
because it needed another iteration to find that quote. Prefix-related names,
a difference at byte 128, underscores, and digits bind exactly. Unknown names,
duplicate imports, reversed prefix order, and byte 129 reject before identity
publication. Small accepted and rejected inputs retain full rewind checks.

The signed-ordering graph exposed the duplicate lookup work. The 451-module,
2,141-import graph took 89,933,896 transitions before this maintenance. The
updated parser takes 88,834,564 under the unchanged 89-million ceiling. This
measures graph admission and identity, not native compilation of those modules.
The owning bootstrap test retains the current input and transition assertions.

### Counted owner windows

The parser appends every module's imports before advancing the module index.
Counted edge owners are therefore nondecreasing. Binding changes targets, not
owners or row order. The private graph validator consumes those parser-owned
columns, not an independently supplied graph.

The parser records each owner's exclusive edge end in a single pass. Two
adjacent ends delimit one import window. Empty owners share an end with their
predecessor. Negative targets refer to external modules and have no local row.

The walk starts at the root and follows each owner's imports in header order.
It records the module on exit, matching the source linker's order for function
and type IDs. Choosing the lowest ready module can move a later subtree ahead
of the first import. The private-helper fixture checks the exact order across
four constants and a three-function dependency chain.

Three 512-word columns hold edge ends, parents and resume positions. A zero
position means unseen. A positive position marks an active module. An edge to
an active module closes a cycle. A negative position marks a completed module,
so a shared dependency contributes one row. Each step consumes one import or
finishes one module. A short order rejects detached components before identity
publication. The closure planner uses this order without sorting the graph again.

Focused tests exercise diamonds under every root position, empty and last
owner windows, external targets, local row zero, reachable and detached cycles,
512-module chains in both directions, and independent module/import excess.
Small cases compare complete input and forty-byte output storage, including the
eight bytes beyond the published identity, then fully rewind. The large chains
and combined-capacity cases discard all history and claim no rewind evidence.
Parser columns remain private scratch, not atomic caller products.

A single canonical manifest fills 512 module rows, 3,072 import rows, and all
sixty-four external declarations. A four-million-transition regression check
covers the validator, including the complete walk. This test measures metadata
occupancy. It does not compile the modules.

The unchanged 216,281-byte nominal-overlay manifest previously reached the
89-million ceiling without an identity. With counted windows, the same bytes
publish the same independently computed digest in 77,181,931 transitions. This
uses a preserved input, not accepted overlay package identities or lock evidence.
The 89-million physical graph and 80-million large-fixture limits stay unchanged.

Nine restored mutants break either window bound, the last edge, local-zero
indegrees, external exclusion, zero-incoming selection, reachability, arena size,
or the graph-work bound. The local-zero mutant exposed a missing root-zero cycle
control before that control was added. Full source hashes and inventories restore
after each final failing run.

## Acceptance

- The counted closure executor reproduces every seven-frame differential byte for byte.
- A 257-module chain crosses the former native closure boundary and publishes correctly.
- The complete manifest-selected compiler closure plans without truncation.
- Module and import order are invariant under archive-entry permutation.
- Invalid archive, manifest, source identity, root, offset, cycle, or bound publishes nothing.
- Active work slots cannot be read after release or stale generation.
- No executor API names a module arity.
- No authored file reaches 1,000 lines.
- No Wheeler source directory exceeds ten files.

## Rejected alternatives

### Add frame eight

Rejected. It extends a transport tuple and leaves the physical compiler closure 192 modules away.

### Allocate one full source slot per module

Rejected. The closure table bound is not permission to reserve 16 MiB of mutable linked-source storage.

### Reparse archive order as module order

Rejected. Archive order is serialization, not authority.

### Raise closure limits first

Rejected. The current proved limits already cover the physical compiler closure. Unused capacity is not the missing implementation.
