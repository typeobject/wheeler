# WIP-0050: Native aggregate source lowering

| Field | Value |
| --- | --- |
| Status | Implemented |
| Owners | Wheeler compiler, aggregate, ownership, bytecode, and bootstrap maintainers |
| Created | 2026-08-09 |
| Updated | 2026-09-09 |
| Area | Self-hosting, aggregate lowering, ownership, relocation, compiler products |
| Depends on | WIP-0013, WIP-0028, WIP-0046, WIP-0047, WIP-0049 |
| Supersedes | None |
| Superseded by | None |
| Follow-up | WIP-0505, WIP-0508 |

## Summary

Lower record, variant, enum, fixed-array, and slice source into source-local semantic products without importing dependency source. Resolve local and imported nominal references to WIP-0046 aggregate identities. Compile aggregate instructions into WIP-0047 body products, then discard all source ranges and generated scaffolding.

This work is split from WIP-0049 because aggregate parsing, descriptor construction, ownership projection, and temporary nominal declarations have different failure boundaries. WIP-0049 still owns module compilation. This proposal owns aggregate semantic products and canonical emission. [WIP-0051](WIP-0051-native-aggregate-frontend-products.md) owns publication of primitive-frontend values and splice coordinates.

## Source boundary

A module may read its own source while its `ActiveSourceSlots.w` lease is live. It may also read counted public products from direct dependencies. It may not read a dependency source range, body, token stream, or host `Program` object.

Source-local ranges are temporary parse evidence. They do not cross an import edge and do not enter aggregate, callable-body, graph, or artifact identity.

## Source aggregate products

`SourceAggregateProducts.w` scans canonical source with the native Wheeler scanner. Comments and documentation are removed before declaration matching. The aggregate product has these fixed columns:

1. kind
2. name start
3. name length
4. first case
5. case count
6. first member
7. member count
8. visibility
9. declaration start
10. structural element kind
11. structural element type
12. fixed-array length
13. declaration end

Variant cases carry their aggregate owner, name range, first member, and member count. Members carry their aggregate owner, optional case owner, name range, type range, resolved type kind, and primitive code, local aggregate row or imported closure row.

An `enum` publishes the same variant kind with nonempty, payload-free cases.
For example, `enum Flag { case Ready; case Busy; }` assigns `Busy` before `Ready`,
matching stage 0's lexical tag order. Ordinary variants retain declaration order.
An enum's name and each case name must fit the 256-byte copied-name bound. Neither form admits
an empty declaration. The case walk reserves one visit for the closing delimiter,
so 128 cases fit and the first excess case rejects without publication.

The first profile admits sixty-four aggregate declarations, 128 variant cases, and 256 members per module. Duplicate aggregate, case, or member names, malformed members, unterminated declarations, unresolved types, and a bound breach fail before one caller row changes.

Fixed arrays and slices shall publish structural descriptor products rather than invented declarations.

## Type resolution

Each source-local type range resolves to one of:

- a primitive type code
- a source-local aggregate row
- one public aggregate product from a direct dependency
- one locked external aggregate product

Unqualified matching follows local shadowing and direct-import ambiguity rules. Qualified matching binds the written dependency rank before name and kind matching. Equal identities do not cure ambiguity.

Resolution publishes a stable aggregate identity and kind. No final numeric descriptor ID is available at this phase.

## Imported nominal scaffolding

The temporary compiler source may need a declaration so the source-local type checker can admit an imported nominal signature. Such declarations use the grammar-valid reserved name `WheelerNominal<product-row>`. The internal `__wheeler_nominal_` namespace is also unavailable to authored declarations. Generated declarations carry only the shape needed for type checking.

Each generated descriptor publishes a projection from its temporary owner, kind, and source-local ID to the imported aggregate identity. WIP-0048 resolves that identity to the final descriptor row. Temporary descriptors, members, cases, strings, functions, and instructions are excluded before body archival.

Generated names and allocation offsets do not enter an identity. A local use of the reserved prefix fails before source or output mutation.

## Instruction lowering

The native compiler core shall lower:

- record construction and field projection
- fixed-array construction and indexing
- slice construction and indexing
- variant construction, case tests, and payload projection
- ownership move, loan, release, and drop events for aggregate values

Instruction operands retain source-local aggregate references until `AggregateOperandRelocations.w` publishes stable target identities. Code rewriting remains atomic under `IdentityRelocationEmitter.w`.

`InstructionForms.w` remains the sole operand-count owner. Unknown aggregate opcodes fail rather than passing through as opaque instructions.

## Ownership

Aggregate ownership products name the aggregate projection behind each owner-bearing local. Shared and mutable loans are nonescaping. Moves consume the source owner. Releases close the exact loan. Function exit requires every owned aggregate local to be moved, returned, or dropped.

The source-to-final path must pass its counted event stream through
`AggregateLoanVerifier.w` before body identity publication. That join remains
open. Instruction coordinates and selected aggregate/member projections do not
construct or verify the loan stream. Generic instruction events also include
primitive region, buffer, and map operations. A generated scaffolding owner cannot
appear in the retained stream.

## Bounds

The first profile retains existing limits:

- sixty-four source-local aggregates per module
- 128 variant cases per module
- 256 members per module
- 4,096 closure aggregates
- 8,192 closure cases
- 16,384 closure members
- 256 locals per source-local function
- 4,096 instructions per source-local module

Scratch token, declaration, descriptor, and projection windows are independently bounded. No limit is inferred from another buffer's capacity.

## Implementation status

- [x] `SourceAggregateProducts.w` visits the compiler's class member fronts and binds fields after the final declaration. Module paths and callable bodies cannot introduce declarations. `SourceAggregateSyntax.w` shares exact name lookup across declaration, constructor, case and field products. Scalar arrays share a descriptor by element and extent.
- [x] Native evidence covers public and private records, variants, empty and populated cases, mutually recursive record and variant types, exact source ranges, and malformed-member nonpublication. `projectSourceAggregateLayouts` converts validated source products into descriptor-compatible local aggregate, case, member, structural-array, and source-string rows. Recursive member codes use per-kind local descriptor IDs. `appendProjectedAggregateLayouts` validates and rebases those rows directly into counted closure windows without a temporary artifact. `SourceAggregateStrings.w` validates every ASCII name range, copies the bytes into bounded immutable string storage, and publishes counted ranks and extents before the local source is released.
- [x] `NativeCompilerSourceEnumProductsExampleTest` compares every aggregate, case, and member cell, including unused tails. It checks lexical enum order against stage 0 without sorting ordinary variants, forward enum fields, UTF-8 source coordinates, exact aggregate/case/name ceilings, first-excess rejection, malformed declarations, complete rewind, and replay. These are source-product checks, not complete nominal test compilation.
- [x] Primitive and recursive local nominal member types resolve before source release. `LocalNominalReferences.w` also indexes local nominal uses in callable signatures, parameters, bodies, and constructors while excluding aggregate declarations. `LocalNominalCarriers.w` rewrites those ranges to compact signed carriers and retains old-to-new coordinates. `LocalNominalCarrierProjections.w` separates value, constructor, and signature uses and binds value carriers to exact function-local coordinates. `CountedLocalNominalCarriers.w` carries value projections into closure coordinates for final local-type rewriting.

  `AggregateExpressionProjection.w` replaces outer aggregate expressions with offset-stable scalar placeholders before primitive compilation. Nested expressions share one placeholder statement. `AggregateFrontendBindings.w` derives each operation function from its exact destination value product. `AggregatePlaceholderPlacements.w` derives exact splice ordinals from compiled zero-local placeholders. `PrimitivePlaceholderProjection.w` then validates and removes those instructions before aggregate composition and adjusts function lengths and subsequent splice ordinals. `AggregateExpressionTemporaries.w` gives nested operations source-ordered locals while retaining each named outer destination.

  `SourceCallableTypeProducts.w` freezes primitive and local nominal signature types before temporary carrier source is discarded. `SourceStatementProducts.w` publishes callable-owned source ranges, named parameters, statement-result locals, and function local counts in the aggregate-aware compilation transaction. Nested aggregate temporaries are appended to the same value window. Local nominal carrier, destination, owner, argument, function, direction, and provisional placement coordinates are derived from those products rather than supplied by the caller.

  Local constructor descriptor and case targets are resolved before primitive artifact publication. Record and variant field owners are derived from callable-local nominal products, not supplied as fixture rows. The aggregate-aware compiler now joins those products into canonical operands and publishes an exact supplemental instruction product beside the primitive artifact. Decoded primitive products determine exact placeholder splice points. Assignment temporaries and their moves are removed as one validated bridge before selector composition. Primitive bytes, identities, metadata, supplemental bytes, and composition rows remain staged until every check passes. The complete source-product fixture exercises record and variant constructors plus record-field and variant-payload projections through this transaction.

  Indexed field chains resolve the producer member's structural target before fixed-array projection. Direct fixed-array parameters bind by exact canonical type spelling. Duplicate descriptors publish neither owner nor value products. Slice constructor destinations bind exact callable structural descriptors. Indexed slices use the same owner projection and select `SLICE_GET`. Missing or wrong-kind descriptors publish nothing. Duplicate cases and unresolved types publish nothing.
- [x] Scalar fixed-array member types publish deduplicated structural descriptors in encounter order. Invalid lengths, nonscalar elements, and nonescaping slice members publish nothing.
- [x] `AggregateSourceProjection.w` blanks validated local record and variant declarations at stable offsets before primitive body compilation. Newlines remain in place, call offsets do not move, and invalid ranges publish nothing.
- [x] Source products cover nonescaping slice construction and indexing outside aggregate storage. Callable destination types select exact slice descriptors, while aggregate-stored slices remain rejected.
- [x] `ImportedNominalProducts.w` resolves qualified or unqualified nominal names from public WIP-0046 aggregate rows and counted artifact-string products. Qualification binds dependency rank. Equal unqualified matches remain ambiguous, and malformed string products fail closed.
- [x] `ExecutableTypes.w` resolves callable parameters and results before body compilation. The index shares field lookup and descriptor IDs across modules. Tests compare type codes with stage 0 for local and imported nominals, forward references, fixed scalar arrays and slice parameters. A private export, ambiguous import or escaping loan rejects the whole index.
- [x] `ExecutableLayouts.w` resolves nominal array and slice elements in the
  owner's scope before assigning each sequence a descriptor. The element's
  closure row distinguishes two records with the same local ID. Tests cover
  qualified and bare uses, shadowing, an extent of 64 and private exports.
  The compiler reproduces the four-file `ModuleMain.w` program byte for byte.
- [x] The typed compiler numbers private `Slot<T>` variants at first use.
  Nested payloads precede their containers. `BodyFrame.w` pairs each type
  with its closing angle so both expression walks skip the payload.
  Tests compare `Variants.w`, nested slots, fixed array payloads and two
  modules with the same slot spelling against stage 0. They check the
  256-byte name limit and reject malformed types before publication.
- [x] `ExecutableLayouts.w` binds record and variant fields to local declarations and direct public imports before qualifying the descriptor names. The compiler and test runner compare the same qualifier tokens. Tests compare complete executable bytes against stage 0 for a record and variant with the same imported name, local shadowing, self qualification and a chain of type-only dependencies. Private, ambiguous and transitive references leave the output untouched.
- [x] The native compiler derives aggregate locals from complete callable-owned frontend products and derives splice coordinates from decoded primitive placeholders as specified by WIP-0051.
- [x] Placement and projection check the same zero and optional move against the encoded bytes. Projection walks each forward and inverse run once, removes one placeholder per outer expression and checks the original byte length before publication. Both passes fit 256 locals.
- [x] Source-projected recursive records, variants, and fixed arrays pass through counted layout and string products into `LinkedAggregateSections.w`. Native evidence checks final record fields, recursive descriptor codes, variant cases and payloads, and structural-array descriptors without a temporary aggregate artifact.
- [x] `SourceAggregateOperations.w` indexes nominal and variant constructors, field and indexed projections, and slice constructors in source order. It publishes bounded expression, type, selector, index, and top-level argument ranges only after every aggregate expression is framed. Nested calls and indexes do not split arguments. Matching delimiters let the compiler emit rows in evaluation order as expressions close. Each argument gets its final owner on the first write. A field chain includes the previous result, even across trivia. Module headers, region allocation and fixed-array type brackets contribute no operations.
- [x] `AggregateConstructorTargets.w` resolves local record, variant-case, and fixed-array constructor ranges against counted source products. Exact name and kind matches publish descriptor and case coordinates atomically.
- [x] `AggregateProjectionTargets.w` validates explicit owner aggregate and variant-case rows before resolving record fields, variant payloads, or fixed-array indexes. Member names resolve only inside the selected owner window.
- [x] `AggregateResolvedOperands.w` joins ordered argument locals, destination locals, owner locals, descriptor rows, case rows, and member rows. Constructor arguments must occupy contiguous evaluated locals. Indexed and slice forms require exact arity. Failure leaves resolved rows untouched.
- [x] `AggregateInstructionComposition.w` walks both instruction streams once in function and direction order. Equal splice ordinals keep source order. Only primitive instructions advance the ordinal. The composer checks opcode arity before computing a length and publishes all three prefixes together. The largest function uses 172 locals. `appendSupplementalBodyArtifact` retains one aggregate code product beside the module artifact. `appendComposedFunctionProduct` carries both ranks into closure instruction rows, and `LinkedInstructionCode.w` emits their merged bytes.
- [x] `ResolvedAggregateOperations.w` joins each source syntax row to an exact resolved opcode and operand row. The source kind constrains the admitted opcode before canonical rows or output bytes are allocated.
- [x] `AggregateCodegen.w` shares three, four and five operand writers with `InstructionEncoding.w`. Scanner and frame tests cover declaration, layout, operation, target and instruction products. `AggregateInstructionProducts.w` validates a complete counted operation window and lowers it to canonical bytes. Native evidence drives indexed source expressions through resolved products and every canonical form. Record construction and field projection match stage 0. Invalid operands or unknown aggregate opcodes fail before a header byte is written.
- [x] `compileAggregateSourceModuleProductWithImports` projects declarations and aggregate expressions, rewrites classified local nominal carriers, validates imported nominal scaffolding and projections, then compiles primitive body portions through nonretained signed carriers. It withholds nominal and exact function-local carrier projections until compilation succeeds. The carrier artifact contains no generated descriptor. Resolved aggregate instructions now compose with primitive instruction rows through source-artifact selectors. The archive retains both products, counted closure rows retain both ranks, and final linked code emits their canonical order. Complete source-product compilation derives local and splice products from the primitive frontend rather than fixture projections.
- [x] `ImportedNominalStubs.w` emits collision-checked record and variant declarations in target-row order and publishes owner-scoped temporary source-code projections. Input arrival order cannot change names, descriptor order, or projections.
- [x] `ImportedNominalReferences.w` rewrites sorted resolved type ranges after imported-call rewriting, accounts for every prior call-name width change, and inserts declarations before their first use. Its bounded-core projection uses nonretained signed carriers for primitive body compilation. An overlap, stale transformed range, kind mismatch, duplicate namespace, or capacity failure publishes nothing.
- [x] `InstructionOwnershipProducts.w` derives instruction-ordered events from primitive and supplemental artifacts through validated composition selectors. Supplemental aggregate creation can enter callable body identity without reading the primitive artifact at the same offset. `FrameLocalProjections.w` maps create, move, loan, release, and drop event locals to unique aggregate and member rows. A move requires identical source and destination projections, and failure leaves caller rows untouched.
[WIP-0508](WIP-0508-checked-imported-nominal-fragments.md) gives both imported
source writers one checked declaration-fragment owner. Complete type-ID windows
must fit below the kind tag before any fragment byte or projection cell changes.
The reference writer calls that owner while retaining insertion before first use.
The standalone writer retains insertion before class close. This replaces their
duplicate encoders, not the remaining source-to-final nominal join.

[WIP-0505](WIP-0505-nominal-carrier-frame-coordinates.md) repairs the final
conversion from frame-local carrier coordinates to serialized type positions.
The optional result word is not local zero. Original carrier evidence below did
not cover value-returning functions or the first nonexistent frame local.
[WIP-0184](WIP-0184-sparse-aggregate-ownership-projection.md#shared-frame-keys)
shares the frame-key locator with instruction owner projection. It preserves both
schemas and their separate payload columns. This removes duplicate lookup, not
the open driver-owned ownership composition.

- [x] `LinkedLocalTypes.w` consumes temporary owner, source-code, and aggregate-row projections before final descriptor emission. `ImportedNominalCarrierProjections.w` adds exact module, local-function, and local-type coordinates for nonretained signed carriers. The linker validates every coordinate and signed source slot before replacing it with the target record or variant descriptor. Missing, duplicate, or kind-inconsistent projections fail before publication.
- [x] `AggregateOperandRelocations.w` maps temporary owner, kind, and type IDs to aggregate rows and stable product identities. Strict local resolution and filtered imported projection share one lookup and atomic publisher. WIP-0184 records the boundary checks and deletion of the separate projection implementation. Duplicate projections leave relocation rows and identities untouched.
- [x] Counted aggregate archival accepts exact generated suffix counts, validates every retained case and member range before mutation, and excludes the generated aggregate, case, and member suffixes. Native evidence covers successful prefix retention and failure before publication.
- [x] The aggregate product linker reproduces a stage-0 record-bearing source artifact byte for byte. Focused source-product fixtures cover record and variant constructors, fixed arrays, slices, field chains, ownership, and malformed nonpublication. WIP-0051 owns physical frontend publication.

## Acceptance

- Recursive records and mutually recursive record and variant graphs compile.
- Imported nominal signatures compile without dependency source.
- Local and imported aggregate instructions relocate through stable identities.
- Aggregate owner, move, loan, release, and drop products match stage 0.
- Invalid syntax, ambiguity, privacy, kind, ownership, or capacity leaves publication untouched.
- No retained row names a temporary descriptor or generated source range.
- No authored file reaches 1,000 lines.
- No Wheeler source directory exceeds ten files.

[WIP-0051](WIP-0051-native-aggregate-frontend-products.md) specifies frontend value publication, primitive source projection, and nested-expression postorder.

## Rejected alternatives

### Copy dependency declarations

Rejected. Dependency source is not a semantic product, even when only the header is copied.

### Retain temporary descriptors

Rejected. Scaffolding exists to satisfy a source-local checker. It has no package identity and cannot survive final ID assignment.

### Patch descriptor IDs after emission

Rejected. Stable identities resolve before canonical emission. Numeric patching would make allocation order observable.

### Treat every nominal as a record

Rejected. Record, variant, array, and slice kinds have distinct bytecode descriptors and ownership behavior.
