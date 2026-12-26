# WIP-0052: Bounded native structured-loop products

| Field | Value |
| --- | --- |
| Status | Implemented |
| Owners | Wheeler compiler, bytecode, verification, and bootstrap maintainers |
| Created | 2026-08-11 |
| Updated | 2026-09-04 |
| Area | Self-hosting, structured control flow, callable products, bootstrap |
| Depends on | WIP-0013, WIP-0038, WIP-0047, WIP-0049 |
| Supersedes | None |
| Superseded by | None |

## Summary

Compile bounded multi-statement `while` bodies from source-local callable products. The current native profile lowers one closed local update loop. Physical compiler modules also use loops whose bodies read buffers, write buffers, call helpers, branch, and update several locals. Those loops need counted block products, exact branch targets, and ordinary typed instructions.

The output remains canonical `.wbc` 1.0. A loop product is temporary lowering evidence, not another IR.

## Problem

A source parser that recognizes a loop header but only admits one fixed update body is not a structured-control-flow compiler. It rejects `CoreParsing.w`, `ManifestSyntax.w`, package token utilities, product archives, aggregate linkers, and other physical modules even when every instruction in the body is already supported.

Refactoring each loop into recursion hides the missing compiler feature. It also changes stack use, callable identities, cost evidence, and bytecode shape. Physical source must not be rewritten to fit an incomplete bootstrap parser.

The native compiler needs one bounded representation for nested source blocks. It must preserve source order and emit the same branch layout as stage 0.

## Scope

This proposal owns source-local classical loops with:

- one Boolean loop condition accepted by the bounded scalar profile
- one required static `limit`
- zero through 64 statements in the body
- local declarations, assignments, updates, calls, assertions, and supported intrinsics
- `if` guards whose branches remain inside the loop body
- at most four nested structured blocks

This proposal does not add `break`, `continue`, exceptions, unbounded loops, dynamic limits, reversible loop syntax, or coherent control flow. WIP-0035 owns reversible and coherent control.

## Products

One loop row contains:

1. owner-local function row
2. parent block row
3. source statement ordinal
4. condition product row
5. source range of the static iteration limit
6. first body statement row
7. body statement count
8. nesting depth

Block indexing first publishes the callable-local owner, parent block, depth, source extent, and local ordinal. Loop resolution joins each accepted block to its first child statement and child count. Statement rows retain their existing typed opcode, operand, ownership, call, and aggregate products. A loop does not copy or flatten its body.

Source extents diagnose malformed nesting, overlapping callable bodies, and detached roots. They do not enter final identity. Canonical instructions, limits, types, ownership events, relocation identities, and proof products already bind retained semantics.

## Validation order

For one callable:

1. scan braces and publish no rows
2. validate balanced source blocks and exact loop limits
3. assign function-local block and statement ordinals
4. resolve every condition, body statement, call, and owner product
5. compute the forward instruction extent
6. compute and validate branch targets
7. publish block and loop rows atomically
8. emit canonical instructions

No output byte, artifact rank, relocation row, or identity may publish before step seven succeeds.

## Canonical lowering

Forward code evaluates the condition, checks the static iteration bound, enters the body, and branches back through the canonical loop instruction forms. Body instructions retain source order. Nested blocks use precomputed instruction windows. No emitter searches source text or emitted bytes for a target.

This WIP does not add reversible loop syntax. WIP-0035 owns inverse loop relations and coherent control flow. Classical loop helpers use ordinary history semantics.

Stage 0 and the native compiler must produce identical function descriptors, local types, instruction order, operands, branch targets, and code padding.

## Bounds

The recovery profile admits per module:

- 64 local functions
- 4,096 source statements
- 1,024 structured blocks
- 256 loops
- 64 direct statements per loop body
- four nested structured blocks
- a loop limit from one through 16,777,216
- 4,096 final source-local instructions

The block and loop bounds are independent. Multiplying a body count by a limit never allocates products or unrolls code.

## Failure behavior

Compilation fails before publication for:

- a missing, zero, negative, nonconstant, or excessive limit
- an unbalanced or overlapping block extent
- a body statement owned by two blocks
- a branch target outside the owning function
- a condition that is not Boolean
- a body local used before definition
- a loan escaping through a back edge
- an ownership state that differs across loop entry and back edge
- unsupported nested control flow
- any statement, block, loop, local, or instruction bound breach

Scratch rows and source coordinates have no identity. Failure leaves artifact bytes, product counts, branch rows, ownership rows, and identities untouched.

## Implementation split

### Block indexing

`SourceStatementProducts.w` publishes balanced callable-local block rows and parent links. Focused fixtures cover an empty body, four nested blocks, a nonzero archive origin, excess depth, stale and overlapping body extents, a detached root block, and atomic failure. Adjacent-loop syntax remains with loop statement indexing.

### Structural loop indexing

`SourceLoopProducts.w` consumes validated block rows while the callable source lease is live. It publishes block-grouped direct statement windows, lexical function ordinals, signed less-than condition ranges, literal or identifier limit ranges, loop parents, body windows, and depths in one transaction. Empty through sixty-four-statement bodies work. Literal bounds fail here. Named bounds remain unresolved until the module-symbol join. A detached or reused child block, forged parent, invalid condition, zero or excessive literal limit, or sixty-fifth body statement leaves every caller row untouched.

### Loop resolution

`ResolvedLoopProducts.w` consumes structural conditions, callable values, and counted module symbols. It resolves signed literal or uniquely named prior-local operands, then binds each limit to a positive literal or one unique resolved signed constant owned by the current module. Archive-relative symbol names are rebased before comparison. Missing, ambiguous, unresolved, Boolean, zero, negative, or excessive named bounds fail before publication. The resolver preserves parent and body windows and publishes source-independent condition and loop rows atomically.

`LoopBodyValues.w` owns unique visible-name and source-type joins against callable value products. `ResolvedLoopBodyProducts.w` uses those joins to resolve direct signed declarations, Boolean literal and signed-local equality declarations, type-checked signed and Boolean assignments, Boolean assertions, both literal orderings of signed less-than assertions, signed local-to-local less-than assertions, checked local updates, and borrowed word and byte reads and writes plus immutable byte-view reads from the block-grouped statement window. Named operands bind one visible callable value. Body scratch locals form one monotonic window. Later statements cannot reuse an earlier statement's temporaries. It records exact local bases, closed opcodes, operand forms, and operand values in one transaction. Unsupported leaf statements and ambiguous names publish nothing. Control-parent rows stay out of the direct-body table while their resolved child leaves remain available to structured composition.

`LoopNestedConditions.w` resolves owner-scoped Boolean, equality-literal, and less-than-literal guards. `LoopNestedBlockProducts.w` owns their one-arm windows over heterogeneous direct bodies. It validates the child link and complete body before publishing canonical comparison, branch, update, and join windows. `LoopNestedLoopProducts.w` performs a recursive extent pass before emitting a nested loop. Each preceding loop frame rebases later source locals exactly once. Only root windows enter callable composition, while nested window coordinates remain available for verification. The admitted two-level fixture matches stage 0 byte for byte. The shared structural bound rejects a fifth nested loop before product publication.

`LoopCallProducts.w` emits validated zero- through seven-argument signed, Boolean, and void call windows with typed evaluation and transfer locals plus stable target-identity relocations. Each argument source must precede the call-local window and match the target's source-independent parameter type. `LoopBackEdgeProducts.w` consumes source-independent instruction windows, ownership state rows, and instruction-derived loan events. Entry and back-edge state must match exactly, and every loan acquired in the body must release before the jump.

### Canonical emission

`LoopBufferOperands.w` distinguishes owned coordinates from borrowed owners that need explicit reborrow temporaries. Direct word reads admit either one signed local index or one nonnegative sixteen-bit literal plus one signed local. The latter keeps the literal, local, checked-add result, storage result, and declaration result in distinct typed locals. Byte-view-to-byte copies also admit a read index formed from two signed locals. Their write owner, write index, read owner, addends, checked-add result, and storage result remain distinct.

`ResolvedLoopBufferProducts.w` resolves direct writes and indexed buffer-to-buffer copies without host splitting. `LoopBodyInstructionEncoding.w` is the sole encoder and local-width authority for resolved direct loop statements. `LoopInstructionProducts.w` and `LoopNestedBlockProducts.w` share it, and the nested path now consumes the canonical resolved checked-add opcode rather than its former 1024-based private dialect.

`LoopInstructionProducts.w` consumes resolved loop, nested-control, and direct-body products. It emits canonical limit, iteration, comparison, branch, body, and back-edge instructions after a complete extent pass. Body-local and named-operand coordinates rebase into a private staging table. Published rows stay immutable. `LoopLocalTypeProducts.w` publishes the corresponding frame, guard, and body local suffix. `InstructionForms.w` remains the operand-count owner. Forward branch targets match stage 0 byte for byte for the admitted signed and Boolean declaration, literal and prior-local assignment, assertion, update, and borrowed word, byte, and byte-view body profile. `LoopCodegen.w` still owns the older fixed one-update parser path.

### Physical closure adoption

Adoption starts with `CoreParsing.w`, whose two loops compact and shift token columns. It then covers `ManifestSyntax.w`, `CompiledBodyArchive.w`, package token utilities, and the remaining physical modules in dependency order.

## Implementation status

- [x] The loop writers walk the same roots and children to measure and emit code. A bad later child leaves earlier calls and branches untouched. Buffer code and local types decode the same borrow bits. The scanner accepts all eight writer modules and every function fits 256 locals.

- [x] Closed single-update local loops have canonical source identities, resolution, local types, instruction forms, and code generation.
- [x] Physical closure probes identify multi-statement loop bodies as a repeated source-product boundary.
- [x] `pairSourceGroups` matches braces, brackets and parentheses for blocks, statements and aggregate operands. A crossed pair, a sibling's closing brace or a 65th statement leaves all output columns untouched. Block, loop and statement planning fit the 256-local frame.
- [x] `SourceStatementProducts.w` publishes source-independent function owners, parent rows, depths, extents, and local ordinals atomically for empty through four-level nested blocks. Top-level statement indexing consumes a complete balanced multi-statement loop as one range instead of swallowing the following statement. Excess depth, stale or overlapping callable extents, and detached root blocks preserve caller rows.
- [x] `SourceLoopProducts.w` publishes exact structural statement, signed condition range, literal or named limit range, body window, parent, and depth rows. Empty, adjacent, and sixty-four-statement bodies pass. Invalid literal bounds and forged block graphs publish nothing.
- [x] `ResolvedLoopProducts.w` checks each operand against the structural parser's token boundary. It accepts slot 255 and a named limit of 16,777,216. A bad range, reversed flag, repeated condition or later definition leaves both tables untouched.
- [x] `LoopScalarRelations.w` binds declarations, assignments, assertions and nested guards after the scalar parser consumes the full expression. Header and body resolution use the same name and type checks. All resolver functions fit the 256-local frame.
- [x] Resolved loop products join named compile-time limits from counted module symbols. Literal and named bounds publish the same source-independent value. Malformed symbol products publish nothing.
- [x] `ResolvedLoopBodyProducts.w` publishes direct signed declarations, Boolean literal and signed-local equality declarations, type-checked signed and Boolean assignments, Boolean assertions, local-to-literal, literal-to-local, and local-to-local signed comparisons, checked local-update, borrowed-word direct and literal-plus-local indexed reads, borrowed-word writes, mutable-byte read/write flow, and immutable byte-view reads with exact monotonic local bases. Named sources require one visible prior value. Unsupported, cross-type, malformed-index, wrong-owner, or ambiguous body rows publish nothing. The borrowed-word fixture presets the caller row and proves failed reads and writes leave the count and sentinel unchanged. A complete source-product artifact fixture covers byte-view reads, mutable-byte reads and writes, byte-buffer copies, byte-view-to-buffer copies, parameter loans, exact local coordinates and types, verification, and byte-for-byte stage-0 equality.
- [x] The current nested-control profile joins one-arm signed local equality, less-than, and Boolean guards with measured direct child products inside the enclosing loop window. It also composes one nested loop with its own frame, limit, condition, body, branch targets, and back edge. Guard branches, loop branches, local types, Boolean assignment, and buffer children match stage 0. `LoopNestedBlockProducts.w` rejects detached children atomically. `LoopNestedLoopProducts.w` validates recursive extents before publication. `LoopCallProducts.w` publishes source-independent call code, types, and relocations. `LoopBackEdgeProducts.w` validates ownership state and back edges. Deeper reversible block forms remain with WIP-0035.
- [x] `LoopLocalTypeProducts.w` publishes exact signed and Boolean loop-frame and direct-body local types. The admitted suffix matches stage 0.
- [x] The shared dependency-free `LoopBodyOpcodes.w` and `LoopBodyLayouts.w` authorities compile byte for byte from immutable archive ranges and enter the retained physical product prefix.
- [x] Ownership and loan joins validate loop back edges. Mismatched state and escaping body loans fail atomically.
- [x] Zero-argument signed, Boolean, and void call joins publish canonical code, local types, and stable relocation identities atomically.
- [x] One- through seven-argument call joins validate source order and exact target parameter types, emit typed argument transfer windows, and relocate the call instruction rather than its evaluation prefix. Call products feed the same instruction windows consumed by back-edge validation.
- [x] `LoopBodyInstructionEncoding.w` owns direct-statement byte encoding and local widths for outer and nested loop products. Borrowed word and byte reads, writes, and indexed copies emit typed owner temporaries. Immutable byte-view reads use the same measured path with `BYTES_GET` and a byte-view temporary. Owned buffers retain the shorter form. The old nested-block update opcode dialect is gone.
- [x] `LoopInstructionProducts.w` emits canonical forward instruction windows and exact branch targets for direct signed and Boolean declarations, literal and prior-local assignments, assertions, checked local updates, borrowed word and byte operations, literal-plus-local word reads, local-plus-local byte-view copies, WIP-0417 UTF-8 scalar and width projections, WIP-0418 focused multiplication and addition declarations, WIP-0419 local-right nested guards, WIP-0420 complete package-manifest token loops, WIP-0421 bounded package-name state machines, WIP-0422 workspace and logical path machines, WIP-0424 semantic-version core validation, WIP-0425 prerelease validation, WIP-0426 semantic-version coordinate traversal, WIP-0427 identifier precedence, WIP-0429 owner-local prerelease loop calls, and WIP-0432 package-canonical coordinates without mutating resolved products. `LoopOffsetInstructionEncoding.w` owns both checked-index encodings and keeps the general body encoder below the physical-source limit. Only loop-owned locals are rebased. Enclosing parameters and locals retain their coordinates. The admitted fixture matches stage 0 byte for byte.
- [x] Canonical call and nested-block instruction windows match stage 0. Zero-argument and typed one-argument call fixtures pin every emitted form and relocation coordinate. One-arm equality, less-than, and Boolean nested-block windows match stage 0 byte for byte. WIP-0035 owns inverse windows.
Physical source-product artifact integration, beginning with `CoreParsing.w`, moved to WIP-0054. This WIP's authority ends at validated source-independent loop code, types, relocations, and ownership back edges.

## Acceptance

- Empty through 64-statement loop bodies match stage 0 byte for byte.
- Four nested structured blocks match stage 0 byte for byte.
- Calls, buffer reads, buffer writes, assertions, and local updates work in one loop body.
- Invalid limits, blocks, types, ownership states, and branch extents publish nothing.
- Loop products survive source release and contain no dependency source.
- WIP-0054 consumes these products for `CoreParsing.w` without extending the scalar-helper parser.
- No compatibility parser or recursive source rewrite enters the product layer.

## Rejected alternatives

### Rewrite physical loops as recursion

Rejected. It changes semantics and hides an incomplete compiler behind source churn.

### Unroll to the static limit

Rejected. The limit is a runtime guard, not a code-size multiplier.

### Recover blocks from emitted jumps

Rejected. Byte offsets are output, not semantic source products.

### Retain a second control-flow IR

Rejected. Block rows are temporary lowering evidence. Canonical `.wbc` remains the sole semantic IR.

## References

- [WIP-0047: Counted native callable bytecode products](WIP-0047-counted-native-callable-bytecode-products.md)
- [WIP-0049: Bounded native source-product compilation](WIP-0049-bounded-native-source-product-compilation.md)
- [Bootstrap evidence](../../public/reference/bootstrap.md)
