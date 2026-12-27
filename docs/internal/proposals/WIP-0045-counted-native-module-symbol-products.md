# WIP-0045: Counted native module symbol products

| Field | Value |
| --- | --- |
| Status | Implementing |
| Owners | Wheeler compiler, package, bootstrap, and conformance maintainers |
| Created | 2026-08-08 |
| Updated | 2026-09-12 |
| Area | Self-hosting, symbols, module linking, compiler products |
| Depends on | WIP-0007, WIP-0017, WIP-0028, WIP-0044 |
| Supersedes | None |
| Superseded by | None |

## Summary

The native compiler shall link counted module products instead of flattening a closure into one larger source. Each completed module publishes bounded declarations, types, values, and callable signatures. Dependents consume those facts through validated import edges. The source lease is then destroyed. WIP-0046 owns aggregate layouts, ownership projections, and aggregate loan checks. WIP-0047 owns callable bytecode products and relocation.

WIP-0044 owns package evidence, closure planning, source leases, and leaf-first order. This WIP owns the semantic product transferred across an edge. The separation matters. A 512-module limit is useful. A 512-source concatenation is not.

## Problem

The seven-frame recovery compiler links scalar declarations by rewriting source text. That proves differential behavior for small graphs. It does not provide a production module format.

Text flattening fails for the physical compiler closure because it:

- repeats transitive declarations at every fan-out.
- makes linked size grow with topology instead of one module.
- ties symbol identity to insertion offsets.
- cannot retain broad dependency frontiers in eight source slots.
- conflates duplicate declarations, qualification, and ambiguity.
- offers no stable owner for records, variants, arrays, loans, or callable bodies.

Raising the linked-source byte limit would postpone the failure and make the bootstrap evidence dearer.

## Goals

- Publish one counted semantic product per validated local module.
- Keep scalar declaration names as immutable archive ranges until an owned identity is required. Copy callable names into a bounded product before dependency source release.
- Preserve dependent-header import rank.
- Distinguish local, public, private, qualified, ambiguous, and unresolved names.
- Resolve constants without copying dependency source.
- Carry callable signatures, ownership, and result-slot layouts across arbitrary depth.
- Hand aggregate type references to the counted products specified by WIP-0046.
- Hand completed signature products to the bytecode product and relocation work in WIP-0047.
- Publish a final `.wbc` only after every selected product verifies.

## Non-goals

- Change `.wbc` 1.0 or introduce a second semantic artifact.
- Raise WIP-0044 package or closure limits.
- Keep a compatibility source flattener in the production path.
- Treat a source lease, module product, object fragment, final artifact, or cache record as the same owner.
- Promote recovery bits before fixed-point and diverse-compilation evidence exists.

## Product model

A local module advances through these states:

```text
archive source
    -> staged source lease
    -> declaration product
    -> resolved product
    -> verified body product
    -> released source lease
```

The first product uses counted columns:

```text
ModuleProduct {
    first_symbol[module_count]
    symbol_count[module_count]
    imported_public_count[module_count]
    module_name_range[module_count]
    class_name_range[module_count]

    owner[symbol_count]
    kind[symbol_count]
    visibility[symbol_count]
    name_range[symbol_count]
    type[symbol_count]
    identity[symbol_count]
}
```

An edge does not own another copy of the symbols. It names a completed dependency module and records the visible product count at the dependent's import rank. External package products require the same representation plus a locked package identity.

## Declaration names

`ModuleSymbols.w` retains the module and class names from its existing lexical
header pass. Each name has an absolute archive start and a byte length. The four
512-entry columns share the declaration transaction. Invalid headers, malformed
constants, and noncanonical column capacities leave every caller name column
unchanged, including names from earlier modules in the private pass.

Class-name coordinates come from the validated `classical class` prefix. Comments
and whitespace do not define another class. The source lease may disappear after
indexing because the immutable archive owns the named bytes. Archive emission
consumes these facts instead of searching raw source for declaration words.
The emitter checks that the class range stays inside its owning source and fits
its existing 256-byte name profile, including callable-free products.

`NativeCompilerDeclarationNamesExampleTest` compares every active and inactive
name cell, rejects malformed second declarations without publishing the first,
and checks full VM rewind. Archive-name tests compare complete artifacts and
reject invalid or first-excess extents before publication. These changes do not
widen the source-lease or identifier grammar profiles.

## Symbol identity

A symbol receives an identity only after its owner module, kind, visibility, canonical name, and complete type shape validate. The identity input is length-delimited and domain-separated:

```text
SHA-256(
    "wheeler-module-symbol-1",
    package instance identity,
    module identity,
    symbol kind,
    canonical name,
    canonical type shape
)
```

Source offsets are evidence ranges, not identities. Declaration order breaks no tie. Equal names in different owners remain different symbols.

A resolved scalar module product uses domain `wheeler-scalar-module-product-1`. It binds the package archive identity, source identity, canonical module name, direct local dependency-product identities in header rank, and each local symbol identity, resolution bit, and signed value in declaration order. Leaf-first publication requires every dependency identity to exist first. An external edge fails closed until its locked package product identity is available.

## Name resolution

Unqualified lookup checks the local product first, then public symbols from direct imports in dependent-header rank. One candidate resolves. No candidate is unresolved. Several candidates are ambiguous even when their declarations happen to be byte-identical.

Qualified lookup selects one exact imported module before selecting a public symbol. Private symbols never cross an edge. Repeated import paths retain one owner identity and do not create another declaration.

Resolution diagnostics identify the dependent module, source range, requested name, and sorted candidate owner identities. They do not depend on archive order, hash-table order, or allocation addresses.

## Scalar phase

`ModuleSymbols.w` walks complete members and gathers the scanner rows for
signed and Boolean constants in declaration order. It keeps the original byte
ranges and records the owner, visibility and type before evaluating any
initializer. A forward reference can cross state, a type or a method. Each
source uses one generation-checked lease. The compiler releases the lease
before visiting the next module.

A dependent edge receives the completed dependency's public-symbol count only after leaf-first order proves that dependency complete. Values, references, qualification, duplicate candidates, and constant-expression evaluation remain later phases. A declaration index is not a resolved constant table.

## Detached scalar products

`ConstantProductSchema.w` owns the expression-input table. One count word
precedes up to 16,384 seven-word rows: name start, name length, type, signed
value, resolution flag, module start, and module length. The full table needs
`1 + 16,384 * 7 = 114,689` words. A zero module length means unqualified.
Identifiers and qualifiers each admit at most 256 bytes. The copied view has an
independent 1 MiB budget. Qualifiers are copied per row, not deduplicated.

`ScopedConstantProducts.w` validates the complete packet before copying either
name space into one detached view. Both input views and every scalar fact remain
unchanged. It rebases both starts, preserves caller prefixes and tails, and
publishes the count last. Result-record allocation also precedes publication.
The copier allocates no owned buffer or region. An empty packet changes only
the output count.

The archive compiler consumes the same preflight before reducing rows to the
six body-lowering columns. Malformed unused rows reject too. The complete packet
travels beside those columns so qualification is not lost before source proof
binding. Neither boundary accepts dependency bodies.

Transport preserves duplicate and unresolved rows. `ProductConstantLookup.w`
remains the lookup authority and requires one resolved match. The bare-name-only
copier and duplicate schema constants are removed, not kept as aliases.
Forty-three copier cases cover qualified selection, ambiguity, signed endpoints,
Boolean and unresolved facts, UTF-8 offsets, whole-buffer preservation, and
capacity rejection. Representative executions rewind and replay. Terminal
product and name-budget cases run explicitly without history.

## Callable phase

Callable products add parameter and result types, loan modes, effects, helper identity, body range, local limits, result-slot layout, and compiled body identity. Signature identity uses domain `wheeler-callable-signature-1` and binds the package archive, owner source, visibility, effects, name, result type, and ordered parameter types and loan modes. Parameter names, archive offsets, and body bytes are not part of signature identity. `ModuleCallables.w` starts this phase with validated canonical signature and complete forward/reverse body ranges. `CallableSignatureProducts.w` separates canonical result and parameter type ranges, owner, shared-loan, mutable-loan modes, and entry, reversible, coherent, or test effects. `ModuleCallables.w` copies validated callable names into a 1 MiB source-independent product before source release. Fixed-array brackets and lengths remain in the exact type range. The ranges are archive evidence, not transferred source or callable identity. WIP-0046 specifies the aggregate layout behind a nominal or structural type reference.

Primitive owners transfer through unqualified parameters. `borrow T` and `borrow mut T` remain nonescaping loans. A product cannot erase a loan, manufacture an owner, or derive an aggregate layout from a host type.

## Ownership and reversal

Archive and manifest inputs remain shared byte-view loans. An active source slot owns mutable source bytes under one generation. Product columns own copied scalar facts and immutable archive ranges. The final artifact owns no source or product loan.

Indexing and linking are forward compilation. VM rewind may restore machine state while history exists. Releasing a source lease destroys bytes. It is not source-level inverse execution or uncomputation.

No caller column changes until the complete indexing pass succeeds. A malformed declaration, stale lease, count overflow, unresolved owner, or invalid edge leaves publication untouched.

## Limits

The initial product profile admits:

- 512 local modules.
- 3,072 direct imports.
- 16,384 scalar symbol declarations across the closure.
- 256 scalar constants per module.
- 4,096 semantic source tokens per module.
- 32,768 source bytes per module or active lease.
- eight active source slots, with peak one during declaration indexing.

These are independent capacities. Sixteen thousand symbols do not allocate sixteen thousand source slots.

## Migration

1. Index scalar declaration products from counted closure sources.
2. Give every product and symbol a stable identity.
3. Resolve imported constant references from products.
4. Compile arbitrary counted scalar closures without `BoundedGraphPlan`.
5. Add callable signatures and body products.
6. Consume WIP-0046 aggregate product identities from callable signatures and bodies.
7. Add full ownership and loan checking across imported calls.
8. Compile the physical compiler closure one module product at a time.
9. Delete production source flattening and the small counted adapter.

The seven-frame executor remains differential conformance evidence until step 9. It does not define product capacity or topology.

## Progress

- [x] `ModuleSymbols.w` stages one validated source lease at a time and publishes only after the complete pass.
- [x] Scalar products carry owner, archive name range, kind, visibility, and signed or Boolean type.
- [x] Each local edge records its completed dependency's public-symbol count at header rank.
- [x] A 257-module chain publishes 257 symbols, root import count one, peak source count one, and root generation 257.
- [x] One module publishes exactly 256 scalar declarations across intervening members. Declaration 257 fails before publication.
- [x] The archive and typed source entries resolve constants after type and method declarations. Both preserve visibility and reject unresolved initializers.
- [x] The 376-module measured symbol fixture publishes the complete declaration set with peak active source count one.
- [x] Malformed constant syntax leaves product and completion publication untouched.
- [x] `SymbolIdentities.w` gives every scalar product a package-archive-, module-source-, kind-, visibility-, type-, and name-bound SHA-256 identity after complete range validation. Chain endpoints match an independent Java digest.
- [x] Literal and same-module scalar expressions publish values through the existing bounded evaluator.
- [x] `ImportedConstantValues.w` packs direct public products in header and declaration order. The existing bounded evaluator resolves arithmetic, comparison, Boolean, unqualified, and qualified imported expressions from that table.
- [x] Exact direct-import forwarding crosses a 257-module chain. The final value remains 41 without retaining dependency source.
- [x] Two equal unqualified names remain an unresolved ambiguity. A qualified reference selects one exact module product.
- [x] `CountedConstantExecutor.w` compiles an executable root from counted products without `BoundedGraphPlan` or dependency source. A 257-module forwarding closure is byte-identical to the corresponding stage-0 normalized root compilation.
- [x] `ProductRootSource.w` removes only the root header and substitutes resolved signed, Boolean, unqualified, and qualified product values. It neither copies nor scans dependency source.
- [x] `ScalarModuleIdentities.w` publishes package-, source-, module-, dependency-, symbol-, resolution-, and value-bound identities after one complete local leaf-first pass. Independent Java digests match both endpoints of a 257-module chain.
- [x] Scalar, symbol and callable products share the package and source digest writer. Scalar publication checks archive names, manifest digests, direct imports and symbol runs before reading them. A bad root leaves the leaf unpublished. The last symbol slot accepts the minimum signed value.
- [x] External edges leave scalar module identity publication untouched until locked external product identities exist.
- [x] `CompiledCallableBodies.w` compiles one source-local callable or every callable owned by one module to canonical `.wbc` and hashes the exact artifact. Owner, borrowed, mutable-loan, and local-call products match stage 0 byte for byte without reading dependency source.
- [x] Reusing artifact storage clears the complete destination first. Canonical alignment padding cannot retain a prior product byte.
- [x] WIP-0047 resolves imported calls to compiled callable bytecode products. `CallableDependencyProducts.w` counts and packs public, available products in header rank with one walker. It validates the last external target before publishing any local row. External module 63 can name callable 4,095.
- [x] `ModuleCallables.w` publishes owner, visibility, canonical name, complete signature range, forward/reverse body range, and parameter count after one complete staged-source pass. It validates all name ranges before copying a byte or product start into the bounded source-independent name product. `CallableTypeProducts.w` freezes primitive type codes before source release. Its closure form publishes complete primitive signatures beside nominal peers and marks unsupported signatures explicitly instead of rejecting or defaulting them.
- [x] `DeclarationInputs.w` checks import windows and source leases for both declaration passes. Each pass reuses its scanner columns across the graph and publishes the active prefixes only after the final module succeeds. The scanner and frame tests cover both passes and the shared helpers.
- [x] Private callable products stay local. Direct edges count only public dependency callables in header rank. WIP-0191 further excludes public callables whose complete signature is unavailable to the consuming source-product profile. Nominal peers remain available to aggregate compilation without poisoning primitive target views.
- [x] The physical compiler closure publishes 1,335 callable signatures with peak active source count one.
- [x] Canonical result and parameter type ranges, owner or loan mode, and effect bits publish in counted columns. A fixture distinguishes owner, `borrow`, and `borrow mut` parameters.
- [x] `CallableIdentities.w` publishes package-, source-, visibility-, effect-, name-, result-, parameter-type-, and loan-bound signature identities. Independent Java digests match a leaf and root product. An invalid loan mode publishes nothing. Physical signature-stub artifacts now copy these identities into validated cross-owner call relocation rows.
- [x] Reversible value products publish the fixed two-local result-slot width. Void and ordinary value products publish zero.
- [x] Compiled source-local body products decode their canonical function table and publish exact function count and maximum local-register count.
- [x] Closure-wide counted function rows publish exact compiled local limits and artifact ranks.
- [x] Module and class names use lexical archive coordinates, not raw-text rediscovery.
  All four name columns publish only after complete declaration indexing.
- [x] Name tests check every active and untouched cell, malformed later modules,
  exact column capacities, and rewind. Archive tests check callable and
  callable-free products, the 256-byte name boundary, and source-local extents.
- [ ] Ambiguity, privacy, type, and unresolved diagnostics carry stable candidate identities.
- [x] Counted scalar closures compile without a seven-node plan.
- [x] `compileCallableModuleProductWithImports` compiles imported primitive calls from signature products alone by appending deterministic nonexecuted recursive stubs. Stub generation accepts no dependency-source argument. The retained local prefix excludes stubs and compiler-added entries.
- [x] Source-local owner, borrowed, and aggregate product fixtures compile.
- [ ] WIP-0049 compiles every physical module from local source and counted products.
- [ ] The complete physical compiler closure compiles.

## Acceptance

The WIP is complete when:

- direct, private, shared, redundant, chain, fork, diamond, and mixed scalar graphs match stage 0 without source flattening.
- archive permutation changes no product, diagnostic, transition count, or artifact byte.
- duplicate, private, qualified, ambiguous, and unresolved symbols have differential diagnostics.
- callable products preserve exact types and loan modes. WIP-0046 preserves aggregate ownership and layout identities.
- the physical compiler closure compiles within declared product, source-slot, memory, and transition bounds.
- stage 1 compiles byte-identical stage 2, and diverse compilation confirms the promoted source.
- the seven-frame adapter has no production caller.

## Security and trust

Product tables are untrusted until complete validation. Bounds apply before allocation and mutation. Counts cannot wrap. Ranges must remain inside the validated archive. An edge cannot name an unfinished local product. External products must match the lock-selected package instance.

A product identity establishes exact facts. It does not establish source correctness, proof validity, publisher authority, completion durability, or bootstrap diversity.
