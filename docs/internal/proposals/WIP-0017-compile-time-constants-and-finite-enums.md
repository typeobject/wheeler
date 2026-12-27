# WIP-0017: Compile-time constants and finite enums

| Field | Value |
| --- | --- |
| Status | Implementing |
| Owners | Wheeler language, compiler, bytecode, quantum, proof, and tooling maintainers |
| Created | 2026-07-18 |
| Updated | 2026-09-12 |
| Area | Named values, finite types, constant evaluation, reversible and coherent semantics |
| Depends on | WIP-0001, WIP-0005, WIP-0006 |
| Supersedes | None |
| Superseded by | None |

## Summary

Wheeler supports typed compile-time constants and finite enum types. A constant is a name evaluated by the compiler. It creates no global storage, runs no initializer, and depends on no module load order. WIP-0029 reuses this bounded evaluator for const-generic lengths, widths, moduli, shapes, resource limits, and finite-basis sizes. It does not add arbitrary compile-time program execution.

An enum is the nullary form of Wheeler's closed variant model. It is not a second object hierarchy. Enum members have semantic names, but they have no hidden ordinal, integer conversion, singleton identity, or wire value. Protocol encoding stays explicit through normal Wheeler functions, named constants, exhaustive matches, and checked decoders.

The difference matters. `Opcode.Halt` names one case in a finite type. `OPCODE_HALT = 0x0001` names a bytecode value. An invisible ordinal must not connect them, because source reordering could then change a protocol or quantum basis.

This WIP is required before the Wheeler-written compiler, verifier, and interpreter grow much larger. Those modules should stop repeating raw integers for opcodes, sections, tokens, proof rules, diagnostics, and package records.

## Motivation

Current bootstrap slices use raw `long` values for protocol identities. That works for a few cases, but it does not scale. Reviewers must remember which domain owns `513`, unrelated values can be compared, and repeated tables can drift.

Constants give limits and wire values one source name. Enums give finite semantic domains nominal separation and exhaustive handling. Wheeler needs both, with clear roles:

- constants are values known during compilation.
- enums are closed choices.
- codecs define representations at trust boundaries.
- variants are closed choices with payloads.
- proofs establish properties of those models.

A finite choice is a sum type, not a small integer with a different font. Wheeler adds explicit boundaries for reversal, coherent work, artifacts, and host effects.

## Use cases

1. A verifier compares an encoded instruction with `OPCODE_HALT`, imported from one bytecode-format module, instead of `1`.
2. A decoder returns `OpcodeDecode.Value(Opcode.Halt)` or `OpcodeDecode.Unknown(raw)`. A match over `Opcode` is exhaustive.
3. A package codec uses `MAX_PLAN_NODES` as a compile-time bound. No state slot or initializer appears in `.wbc`.
4. A reversible transformation permutes all members of a finite enum. The compiler checks bijectivity and derives the inverse table.
5. A future coherent enum permutation acts on a power-of-two finite basis with no invalid bit patterns. Wire codes do not become amplitudes by proximity.
6. Two imports export `MAX_DEPTH`. Unqualified use fails as ambiguous. Canonical module qualification resolves the owner.

## Goals

- Provide typed scalar `const` declarations and bounded deterministic evaluation.
- Provide `enum` as exact source sugar for a payload-free closed variant.
- Preserve one nominal sum-type, matching, visibility, and metadata model.
- Keep semantic enum membership separate from integer/wire encoding.
- Support exhaustive classical matches over enum members.
- Define reversible enum operations as checked finite permutations.
- Define a sound path for coherent enum operations without reserving unsupported syntax.
- Support public export, direct import, and canonical module qualification.
- Give compiler, Tree-sitter, formatter, documentation, and diagnostics stable nodes.
- Replace raw bootstrap numeric tables before expanding the native verifier/interpreter opcode surface.

## Non-goals

- Mutable static fields, Java class initialization, static blocks, reflection, or process-wide registries.
- Implicit enum ordinals, `.ordinal()`, auto-numbering, integer casts, or persisted declaration positions.
- A parallel enum runtime beside tagged variants.
- Bit-flag enums. Bit masks remain named `const long` values or a later checked flag-set type.
- Arbitrary compile-time execution, macros, user-defined constant functions, file reads, environment access, network access, clocks, randomness, or provider SDKs.
- Declaring that every enum is automatically reversible, coherent, measurable, or safe to decode.
- Dynamic target-resident quantum control in this WIP.
- Keeping raw-literal compatibility aliases after bootstrap migration.

## Source syntax

### Constants

A constant is a member declaration with an explicit type and initializer:

```java
public const long MAX_FRAME_DEPTH = 8;
private const boolean VERIFY_OPERANDS = true;
public const long OPCODE_CALL = 0x0200;
```

`const` is not `state`. It creates no global slot, cannot be assigned, cannot be borrowed, and has no address or object identity. The first profile permits `long` and `boolean`. Later immutable values require an explicit extension because compile-time availability does not define a storage model.

Public constants should use `UPPER_SNAKE_CASE`. Naming is a tooling convention, not an alternate resolver.

### Enums

An enum declares one or more payload-free cases:

```java
public enum Opcode {
  case Halt;
  case Return;
  case Call;
  case Uncall;
}
```

This elaborates exactly to the existing sum-type shape:

```java
public variant Opcode {
  case Halt();
  case Return();
  case Call();
  case Uncall();
}
```

The two spellings cannot declare distinguishable runtime types. The compiler, bytecode verifier, VM, match checker, debugger, documentation generator, and proof kernel share one case/type authority. An enum cannot add payload to one case. Changing it to `variant` requires an explicit source migration.

Cases use ordinary nominal values:

```java
Opcode operation = new Opcode.Call();

match (operation) {
  case Opcode.Halt() { }
  case Opcode.Return() { }
  case Opcode.Call() { }
  case Opcode.Uncall() { }
}
```

The first canonical value and match spelling is exact variant parity: `new Opcode.Call()` constructs a value and `case Opcode.Call()` selects it. `enum` removes payload punctuation from declarations, not from the value model. A later terse value spelling would require a separate syntax decision and must elaborate to the same case. The bootstrap does not need another parser path only to save five characters.

### Protocol encodings

Enum declarations carry no wire values. A codec states the mapping in ordinary checked Wheeler:

```java
public const long OPCODE_HALT = 0x0001;
public const long OPCODE_RETURN = 0x0002;

public long encodeOpcode(Opcode opcode) {
  match (opcode) {
    case Opcode.Halt() { return OPCODE_HALT; }
    case Opcode.Return() { return OPCODE_RETURN; }
  }
}

public OpcodeDecode decodeOpcode(long raw) {
  if (raw == OPCODE_HALT) {
    return new OpcodeDecode.Value(new Opcode.Halt());
  }

  if (raw == OPCODE_RETURN) {
    return new OpcodeDecode.Value(new Opcode.Return());
  }

  return new OpcodeDecode.Unknown(raw);
}
```

`OpcodeDecode` is an ordinary explicit variant. There is no unchecked `Opcode(raw)` constructor. The type checker can recognize total enum encoders and duplicate constant values for diagnostics and future proof generation, but the source mapping remains inspectable code instead of a hidden derived instance.

A future declaration-level codec shorthand may elaborate to this pattern only after its generated API, diagnostics, proofs, and deletion behavior are specified. WIP-0017 can remove unlabeled numeric IDs without that shorthand.

### Qualification

Within the declaring module, constants and enums use local names. Direct imports expose public declarations unqualified only when exactly one candidate exists. Canonical qualification uses Wheeler's existing module separator:

```java
long call = examples.bytecode.opcodes::OPCODE_CALL;
examples.bytecode.opcodes::Opcode opcode =
  new examples.bytecode.opcodes::Opcode.Call();
```

Private names do not enter imports. Transitive imports do not re-export names absent an explicit future re-export rule.

## Constant expression model

A **constant expression** is side-effect-free syntax over:

- signed `long` and Boolean literals.
- same-module or imported public constants.
- parentheses.
- checked unary negation.
- checked `+`, `-`, `*`, `/`, and `%`.
- bitwise `^` and `&`.
- `==` and `<`, yielding Boolean.
- a small closed set of specified pure integer intrinsics, beginning with `rotateRight32` only when a checked-in declaration needs it.

Constant expressions cannot read state, locals, parameters, host input, aggregate stores, regions, buffers, package discovery, clocks, randomness, function bodies, quantum state, measurement results, or provider state.

The compiler builds one dependency graph for constants in the closed source set. Resolution and evaluation use canonical qualified-name order, not map iteration or parser arrival order. Forward references are valid. Cycles report a bounded complete cycle and produce no artifact.

Evaluation uses Wheeler runtime arithmetic rules: signed overflow traps. Division and remainder by zero fail. `Long.MIN_VALUE / -1` fails. Rotation ranges are checked. A `long` result remains signed 64-bit. The evaluator allows no host-language narrowing, unlimited intermediate integer, or approximate literal.

## Semantic model

A constant declaration disappears after type checking and substitution. Debug metadata may retain its source name for diagnostics, but execution cannot observe whether a literal came from a constant.

An enum is a finite nominal type with cardinality equal to its case count. Case names, owning type identity, and membership are semantic. Declaration order is documentation order only. Canonical metadata orders cases by their stable qualified case names so source reordering alone does not alter execution artifacts.

Renaming, adding, or removing a case changes the enum type identity. A protocol codec may preserve old wire values deliberately, but no compiler-assigned ordinal survives the type change because none exists.

Enum equality is permitted only within one enum type. Cross-enum equality and enum/integer operations fail statically. Pattern matching is exhaustive using the same rules as variants. Empty enums are rejected. Bottom types need a separate design instead of an accidental empty brace.

## Compiler and artifact boundaries

The source parser owns declarations and exact spans. The resolver owns visibility, qualification, ambiguity, dependency graphs, and duplicate names. The type checker owns expression types, enum nominality, match exhaustiveness, and constant-use legality. The constant evaluator owns bounded checked evaluation.

Lowering receives resolved values. Scalar constants become literal operands or IR constants at use sites. They do not add globals, functions, sections, or startup code.

Enums reuse payload-free variant metadata and values. The canonical writer may use a compact immediate representation for payload-free cases, but that is an encoding optimization under the variant type identity. It cannot create different source behavior or a second decoder. Canonical `.wbc` remains format `1.0`.

Artifact decoders reject unknown enum/variant type IDs, unknown case IDs, payload on enum cases, duplicate metadata, noncanonical case ordering, and type-incompatible locals. Source-order positions are not persisted wire values.

## Reversibility

Finite type does not mean reversible operation. A function from `Opcode` to `boolean` loses information. A function mapping every opcode to `Halt` is not rescued by a small domain.

A reversible enum transformation must be a permutation of the complete case set. For a finite pattern-defined function, the compiler can construct its table and require:

- every input case is covered exactly once.
- every output case appears exactly once.
- no branch performs irreversible effects.
- the generated inverse table maps each output back to its unique input.

For example, swapping two states and leaving all others fixed is reversible:

```java
rev Opcode swapCallDirection(Opcode opcode) {
  match (opcode) {
    case Opcode.Call() { return new Opcode.Uncall(); }
    case Opcode.Uncall() { return new Opcode.Call(); }
    case Opcode.Halt() { return new Opcode.Halt(); }
    case Opcode.Return() { return new Opcode.Return(); }
  }
}
```

The current source profile does not yet accept this parameter/result form for `rev`. The example states the required semantics, not implemented syntax. Until typed reversible calls exist, enum values follow ordinary immutable local and variant rules.

Destructive enum assignment is logged or ordinary according to its context. Reversible mutation uses a checked permutation, swap, or retained prior value. VM rewind restores the exact nominal value from ordinary frame history. Language inversion and rewind remain different mechanisms.

Encoding an enum to a `long` is injective only if the explicit codec values are distinct. Decoding is partial over all `long` values. Ordinary package/bytecode decoders should remain ordinary checked functions. Labeling partial input validation `rev` would not improve its inverse.

## Coherent and quantum semantics

A finite enum is a useful candidate for a quantum basis, but no wire encoding defines that basis. Wheeler derives coherent basis identity from canonical enum case identity, never from protocol integers.

The first coherent enum profile permits only cardinalities that are exact powers of two. An enum with `2^n` cases maps to `n` qubits in canonical qualified-case-name order. This avoids unused computational-basis states. Non-power-of-two enums remain valid classical types but cannot cross a coherent boundary until a later proposal defines subspace validity, leakage behavior, and uncomputation obligations.

A coherent enum transformation must be a permutation of all cases and therefore induces a unitary permutation matrix. The compiler may synthesize a circuit and inverse from a checked finite permutation. The artifact records enum type identity, canonical case-to-basis mapping, and permutation identity. A target cannot reorder cases according to a vendor enum or calibration table.

Classical matching on a coherent enum would observe the basis and is forbidden inside a coherent region. Coherent control uses permutation/control lowering without measurement. Measurement consumes the coherent value under WIP-0002 rules and returns an ordinary classical enum result. It is not an assignment that can be uncalled.

Wire encoding functions are classical. `OPCODE_CALL = 0x0200` does not place `Call` at basis state 512, allocate 10 qubits, or make a bytecode decoder unitary. This distinction is the main reason enums are not backed integers.

Dynamic target-resident control, reset, and correction remain WIP-0010/WIP-0002 work. WIP-0017 reserves no syntax for them.

## Proof implications

Enums provide finite domains for future quantified propositions. The proof kernel can derive cardinality and case identity from canonical type metadata and can check a claimed permutation by exhaustive finite enumeration.

Useful future certificate rules include:

- enum match exhaustiveness.
- finite permutation bijectivity.
- generated inverse equality.
- codec injectivity over enum inputs.
- decoder/encoder round-trip for declared cases.

Search is not proof. The kernel checks each finite table, type identity, case set, and output uniqueness. A theorem over an enum does not quantify over its codec's unknown raw integers unless the proposition says so.

Constants used in proof bounds are resolved to typed values before certificate construction. Changing a public constant changes the proposition/artifact identity when the value is semantically embedded.

## Ownership and module boundaries

Constants and enum values are immutable and freely copyable unless contained in an affine owner. They own no regions or buffers and require no drop.

Public constant and enum declarations participate in direct module export. Import ambiguity fails closed. The package manifest still defines the closed source set and source order. Constants cannot be overridden by package features, environment variables, command-line `-D` flags, editor settings, or target selection.

The bootstrap should introduce domain modules instead of one junk drawer:

```text
compiler/ir/Opcodes.w
compiler/SectionKinds.w
compiler/ir/TypeCodes.w
compiler/ir/ProofRules.w
packages/RecordKinds.w
lexer/TokenKinds.w
```

Each module owns related constants, enums, and codecs. A thousand-line `Constants.w` turns into an index of unrelated values.

## Diagnostics

The first stable family is:

```text
WCON001 duplicate constant name
WCON002 constant dependency cycle
WCON003 nonconstant initializer
WCON004 constant arithmetic trap
WCON005 inaccessible or ambiguous constant
WCON006 invalid constant type
WENU001 enum requires at least one case
WENU002 duplicate enum case
WENU003 enum/variant name collision
WENU004 enum/integer operation requires an explicit codec
WENU005 nonexhaustive enum match
WENU006 coherent enum cardinality is not a power of two
WENU007 reversible enum mapping is not a permutation
```

Diagnostics include primary spans and canonical related declarations. Runtime unknown wire values are explicit codec results or traps chosen by source, not compiler diagnostics.

## Determinism, safety, and limits

Compilers bound constants per module/source set, enum cases, expression nodes, dependency edges, evaluation depth, diagnostics, metadata bytes, and finite permutation checks. All allocation and size arithmetic is checked.

Constant evaluation terminates because it executes no loops, recursion, allocation, user functions, or effects. Dependency cycles fail before evaluation. Enum matching is finite. Case count, qubit count, circuit operations, and target-independent compiler limits bound coherent synthesis.

Determinism fixes qualified-name resolution, graph traversal, cycle reporting, arithmetic, canonical enum case order, metadata IDs, diagnostics, and artifact padding. Independent constants may evaluate concurrently only if output and diagnostics equal canonical serial evaluation byte-for-byte.

Naming a protocol integer does not validate it. Decoders still check framing, value membership, operands, authority, and digests in that order. `OPCODE_HALT` makes a comparison readable. It does not make an attacker polite.

## Formatter, Tree-sitter, and documentation

WIP-0016 formats one constant per line. Enum cases remain one per line even when compact form fits. This keeps case additions local in diffs. The formatter never sorts cases or rewrites codecs.

Mandatory file/function documentation applies normally. Public constants and enum declarations require adjacent documentation before WIP-0016 acceptance. Case-level prose is encouraged for protocol domains but not initially mandatory.

Tree-sitter exposes named `constant_declaration`, `constant_expression`, `enum_declaration`, and `enum_case` nodes. Because enum elaborates to a nullary variant, semantic tools may expose a shared sum-type interface while retaining exact source node kind for formatting/refactoring.

Compiler and Tree-sitter corpora cover compact, multiline, commented, malformed, imported, qualified, reversible, and coherent-rejection forms.

## Migration and deletion

1. Add `const`/`enum` tokens, model records, parser productions, Tree-sitter nodes, and diagnostics.
2. Implement typed scalar constant resolution, dependency evaluation, substitution, and module visibility.
3. Elaborate enums to payload-free variants and share existing match/type/metadata paths.
4. Add enum-specific exhaustive diagnostics and canonical no-payload metadata checks.
5. Implement finite permutation analysis before typed `rev` enum functions are accepted.
6. Implement power-of-two coherent basis identity and permutation lowering before coherent enum source is checked in.
7. Create focused Wheeler identity modules for opcodes, sections, types, proofs, tokens, diagnostics, and package records.
8. Replace raw bootstrap protocol literals in domain-sized commits, with stage-0/Wheeler differential artifacts after each move.
9. Add repository checks for unexplained protocol literals in migrated modules while allowing arithmetic, offsets, and malformed golden fixtures.
10. Delete duplicate Java/Wheeler tables, aliases, migration shims, and raw-literal branches when each authority moves.

Promotion follows WIP-0007. The identity modules start with executable compiler slices, then move into the compiler's production package. The migration removes the original copies.

## Progress

- [x] Typed scalar `const long` and `const boolean` syntax and models exist. The compiler substitutes ordinary local constants and creates no globals or initializer.
- [x] The Wheeler recovery compiler evaluates one contiguous block of up to 256
  scalar constants around optional signed state. Forward references, checked
  arithmetic, Boolean expressions, rotates, and typed scalar uses match stage 0.
  Evaluation allows at most 4,096 steps per lookup, sixty-four dependency levels,
  and thirty-two parenthesis levels. Split blocks, cycles, unknown names, type
  mismatches, arithmetic traps, and excess declarations publish nothing.
- [x] WIP-0043 replaces topology-specific execution with complete bounded graph
  plans. Public constants resolve through direct imports in canonical dependency
  order. Private declarations do not leak, and duplicate exports fail. The
  [compiler catalog](catalog/compiler.md) records graph and callable extensions.
  Full physical compiler integration remains under WIP-0007 and WIP-0044.
- [x] Constant evaluation is checked, bounded, deterministic, declaration-order-independent, and cycle-safe. Scalar arithmetic, Boolean expressions, forward same-module declarations, direct imported public declarations, canonical qualification, and `rotateRight32` execute. Cycles report their canonical path before artifact emission.
- [x] Direct public import and canonical `module::NAME` qualification are enforced. Private and ambiguous use fails closed.
- [x] `enum` elaborates to the payload-free variant authority, and canonical case-name sorting makes source reordering artifact-stable.
- [x] Exhaustive classical enum construction, matching, and no-payload artifact execution use the variant path. Equivalent `enum` and nullary `variant` declarations emit identical bytes. Fixtures execute every member and reject missing cases, integer comparison, and cross-enum comparison. An ordinal still has no chair at this table.
- [x] The Wheeler-written verifier validates finite-variant metadata and typed construction/tag/payload operands. The Wheeler-written interpreter differentially executes `FiniteEnums.w` and payload-carrying `Variants.w`, structurally interns values, and rejects a forged tag before execution.
- [x] `FiniteEnumPermutation` checks one complete semantic case-name map over the canonical payload-free variant authority. It rejects missing, unknown, duplicate, payload-bearing, and noncanonical case products, derives the exact inverse, and gives type and mapping separate content identities. The conformance corpus accepts all twenty-four four-case permutations. `wheeler.core.finite_permutations` independently validates and applies counted permutation rows, publishes inverses atomically, and rejects malformed rows without changing output. Typed `rev` enum source signatures remain with WIP-0031.
- [x] The same checked product admits coherent use only for an exact power-of-two cardinality. Canonical case-name order fixes basis position and qubit width. Forward amplitude permutation matches an independent oracle, and the generated adjoint restores exact real and imaginary amplitudes. The Wheeler implementation reproduces forward, inverse, exact split-amplitude, adjoint, width, and basis-measurement products without Java state.
- [x] Tree-sitter nodes, highlighting, corpus fixtures, and the fixed formatter contract cover both declarations.
- [x] `compiler/ir/Opcodes.w`, `compiler/ir/StorageOpcodes.w`, `compiler/ir/TypeCodes.w`, and `compiler/ir/ProofRules.w` own opcode, type, and proof identities. They also own interpreter limits. `compiler/ir/OpcodeKinds.w` owns membership checks. The bounded Wheeler verifier and interpreter no longer dispatch on raw numeric literals.
- [ ] Duplicate stage-0 tables and migration shims are deleted at compiler promotion/cutover.

## Native name lookup

`ClassConstants.w::classConstantNameExists` checks the complete bounded prefix,
then compares exact names. It no longer evaluates an initializer to consume only
its `found` bit or retries the same search for a different expected type. Lookup
allocates no private buffers and adds no cache, source table, or arena.

Presence is not admission. A lexically present name stays present when its
initializer is invalid or a duplicate prevents class admission. A malformed or
257-declaration prefix reports absence even when its first name matches.
`classMemberStart` still checks declarations, duplicates, and initializer values.
Typed resolution retains the evaluation, dependency, and expression-depth limits.

`NativeCompilerClassConstantNamesExampleTest` compares explicit presence results
with typed resolution. It covers both scalar types, visibility, keyword-spelled
names, forward references, cycles, wrong-type values, duplicates, optional state,
and malformed complete prefixes. Source columns stay unchanged. Small runs and
the 257-byte name-comparison rejection restore their complete snapshots.

Every probe supplies the full 4,096-row token columns required by constant lookup.
Assertions bind that capacity to `MAX_COMPILER_TOKENS`. Short scanner fixtures
cannot stand in for this implicit full-window API, even when their source fits.

The count boundary checks first, last, and absent names at 256 declarations and
rejects declaration 257. A separate history-free fixture bounds sixteen queries
through a 64-constant forward dependency chain by four million VM transitions.
All lookup-only fixtures retain seven buffers: the source and six scanner/test
columns. Restoring initializer evaluation breaks both allocation and transition
ceilings. Removing the complete-prefix scan admits the first excess declaration.
These checks do not establish complete native package execution or compiler
fixed-point evidence.

## Native declaration admission

`classMemberStart` keeps prior name-token coordinates while admitting constant
headers. Duplicate checks compare those coordinates instead of reparsing each
preceding declaration. A header enters the private index only after its shape,
extent, and name checks pass. The subsequent value-validation pass retains its
evaluation order and all existing budgets.

An empty prefix allocates nothing. A nonempty prefix uses one private 256-word
buffer in a 2,048-byte region. Successful and rejected admission returns drop
that scratch storage. Header traversal releases it before value validation.
No cache outlives the call. This index belongs to complete declaration admission,
not the allocation-free name-presence query above.

`NativeCompilerConstantAdmissionExampleTest` checks distinct, case-sensitive,
keyword-spelled, and maximum-length names. Duplicates across scalar types,
visibility, and distant rows reject without publishing a member coordinate or
changing caller columns. Small accepted and rejected runs fully rewind. The
large fixture admits 256 declarations, rejects declaration 257 and late
duplicates, and bounds admission by 140 million history-free VM transitions.
Restoring prefix rescans exceeds that ceiling. Ignoring a duplicate publishes
an invalid member coordinate and fails the rejection check.

The isolated helper-value-kind runner diagnostic still executes only one
selected case. Its compilation/report work fell from 791,268,567 to 520,711,360
VM transitions with the same complete 70,214-byte input. This is not complete
package-shard acceptance or a change to execution deadlines. Classifier scratch
reuse still covers all 512 mixed source leases with 524 buffers.

## Native literal decoding

`Scanner.w::parseSignedNumber` accumulates a negative value under the supplied
source sign. Both signed endpoints fit without first constructing the positive
magnitude of the minimum. `NumberValue` separates validity from all 64 value bits.
The nonnegative `parseNumber` projection shares that decoder and retains minus
one as its out-of-domain result for the declaration-parser example.

Decimal, hexadecimal, binary, and separator syntax keep the existing 64-iteration
bound. Radix prefixes and the separate minus token do not consume digit steps.
Invalid extents reject before source access. Scanner-owned token columns retain
their coordinate authority. Validation checks both columns and the magnitude
extent before decoding, and unchecked invalid decoding traps rather than emitting
a sentinel as a literal. Numeric decoding allocates no private buffers.

`NativeIntegerDecodingExampleTest` covers both endpoints, first excess values,
malformed digits, UTF-8 coordinates, signed-extreme windows, short columns, and
the shared digit/separator limit. Accepted and rejected queries preserve caller
columns and fully rewind. The first excess loop iteration traps without caller
publication. Body token staging calls `parseBodyMagnitude` before it knows
which tokens form a phase. This probe leaves longer tokens for the phase parser
and counts all 64 integer slots after a radix prefix.

`NativeCompilerSignedLiteralExampleTest` compares complete artifacts with stage 0
for state initializers, local declarations, scalar helper results and arguments,
constant expressions, and imported constants. Both unqualified and qualified
imports initialize state. Small successful and rejected compiler runs restore
the complete snapshot. Every emitted program executes and fully rewinds. The
former `Overflow` negative fixture now has an exact positive artifact and rewind
check. Its negative counterpart rejects the first value below the minimum,
not the minimum itself.

Constant subtraction now executes only its selected arithmetic operation.
`MAX - MAX` and `MIN - MIN` produce zero without an unused addition overflowing
first. Resolved local-name operands no longer enter numeric decoding. Constant
lookup order, step charging, dependency depth, and checked arithmetic stay with
the existing evaluator. Direct global calls with literal arguments remain a
separate call-lowering boundary, not part of this numeric receipt. Global ordering
assertions also remain outside this receipt. They reject even with an initializer
of minus one. The signed state fixtures use admitted equality assertions.

Restoring the positive-only ceiling, the unused addition, or the resolved-opcode
name fallback breaks the corresponding complete-artifact regression. These
checks do not establish full physical compiler compilation or a fixed point.

## Native expression ranges

`ConstantExpressions.w::evaluateScalarExpressionWithProducts` evaluates one
complete scanner-owned token window. An empty local declaration window selects
counted constant products only. Names, types, values, resolution flags, and module
qualifiers cross that boundary, not dependency source. A valid prefix followed by
another token is not a valid result.

Declarations and range callers now share one precedence loop. The six repeated
binary parsers are removed. Named levels preserve left associativity and the
existing multiplication, addition, bitwise, comparison, and equality order.
Boolean negation, signed literals, parentheses, dependency lookup, and
`rotateRight32` keep their existing owners. The evaluator falls from 986 to 788 lines without a second
expression representation or parser.

Equality requires two adjacent `=` bytes. Restoring the old gap admission makes
`1 = = 1` and `1 = /* gap */ = 1` pass natively even though stage 0 rejects both.
The restored guard rejects both forms. This is lexical adjacency, not whitespace
normalization after parsing.

`NativeConstantExpressionRangesExampleTest` compares typed results with independent
stage-0 declarations. Cases cover every precedence level, left associativity,
qualified products, signed endpoints, invalid suffixes and types, and arithmetic
traps. Every source, token, name, and product cell survives evaluation unchanged.
Accepted, rejected, and trapped executions rewind and replay. The caller lends
one scratch word for the step counter. The evaluator checks all coordinates
before touching it and clears it on return. An arithmetic trap may leave a
partial count. Each expression still gets 4,096 steps and 64 dependency levels.

WIP-0045 now detaches both scalar names and module qualifiers into one counted
view. WIP-0049 carries that complete packet through source proof binding and
artifact publication. Literal, local-constant, and qualified imported step bounds
use this evaluator without another resolver or dependency source. Final code and
manifest verification can still reject a well-typed bound. The intact
mixed-member runner remains integration work under WIP-0498.

## Testing and acceptance

- [x] Signed literals and arithmetic, Boolean comparison and negation, forward references, imported unqualified constants, and qualified constants evaluate exactly in compiler and execution fixtures.
- [x] Scalar assembly preserves the signed minimum in decimal, hexadecimal, and
  binary literals, including decimal separators. `SourceIntegerLiteralTest`
  executes each spelling, restores the full VM snapshot on rewind, and rejects
  the first magnitude beyond each signed endpoint. The assembler parses the
  signed text directly rather than requiring its positive magnitude to fit.
- [x] Constant overflow, division by zero, depth exhaustion, dependency cycles, imported ambiguity, private qualification, and duplicate names produce stable compiler diagnostics before artifact publication. Invalid rotate remains a runtime arithmetic trap in the current nonconstant intrinsic profile.
- [x] Constant use folds before bytecode publication. The fixture declares four constants but emits only its one authored state global, executes with no initializer function or runtime symbol lookup, and rewinds only ordinary instructions.
- [x] Reordering independent forward-referenced constant declarations leaves canonical `.wbc` byte-identical.
- [x] Enum and equivalent nullary-variant fixtures share one semantic type path and runtime behavior.
- [x] Reordering enum source cases leaves canonical case IDs and semantic `.wbc` byte-identical.
- [x] Enum/integer and cross-enum operations fail statically absent explicit codec code.
- [x] Enum matches execute every case and reject an omitted case after type growth.
- [x] Exhaustive four-case evidence accepts every finite permutation and rejects duplicate, missing, unknown, payload-bearing, and noncanonical products before publishing an identity.
- [x] Power-of-two coherent enum permutations agree with an independent amplitude oracle, and generated adjoints restore every amplitude exactly. The Wheeler implementation differentially reproduces the complete forward, inverse, split-amplitude, adjoint, qubit-width, and exact basis-measurement products.
- [x] Non-power-of-two coherent use fails before output-state allocation or mutation.
- [x] Exact basis measurement returns a distinct nominal `MeasuredCase`. It is not a `CoherentState`, its constructor is private, and its API has no inverse or `uncall` operation.
- [x] Payload-free enums lower through canonical variant metadata, round-trip as `.wbc`, and match the equivalent empty-payload variant bytes. The verifier rejects unknown variant descriptors, case tags, payload counts, and payload field references through the ordinary nominal checks.
- [x] Stage-0 compiler corpus tests and `treeSitterTest` parse every checked-in `.w` source after the constant and enum migration. The root syntax gate admits no second source spelling.
- [x] Stage 0 and the bounded Wheeler compiler agree byte for byte on local and imported scalar constant substitution across the admitted module graphs and source orders. Stage 0 owns the wider malformed constant and finite-enum diagnostics until native parsing reaches that corpus.
- [x] The Wheeler verifier and interpreter dispatch through focused opcode, storage-opcode, type, proof, and instruction-form authorities. `registry/instructions.wreg` now generates the complete identity, ordered-role, and reversibility view. Repository readability checks compare native identities and forms against executable Java metadata and reject raw emitter arities. Remaining numeric literals are format widths, offsets, bounds, arithmetic, or malformed fixtures rather than parallel protocol tables.
- [x] The root `sourceLengthTest` rejects every authored Java, Wheeler, JavaScript, CSS, Gradle, query, shell, or Python file above 1,000 lines. Generated Tree-sitter products are excluded and remain reproducible from their grammar source.

## Alternatives

### Keep raw integers with comments

Rejected. Comments drift and cannot prevent cross-domain mistakes. `513 // UNCALL` still leaves a raw opcode in source.

### Use backed integer enums

Rejected. Backing conflates semantic membership, protocol representation, and quantum basis position. It invites implicit casts, persisted ordinals, and unsafe decoding. Wheeler keeps enum, codec, and coherent basis as separate checked boundaries.

### Use only constants

Insufficient. Constants name values but do not provide a finite nominal type, exhaustiveness, permutation analysis, or coherent finite-domain semantics.

### Use only payload-free variants with no `enum` spelling

Semantically sufficient and a viable implementation baseline. The `enum` spelling documents intent, permits enum-specific diagnostics, and avoids empty `()` noise while elaborating to exactly the same variant authority. If parser/tooling cost outweighs that value, WIP acceptance may choose canonical nullary `variant` syntax and reserve no `enum` keyword. It may not create two sum-type systems.

### Give cases declaration-order ordinals

Rejected. Reordering source must not rewrite protocols or quantum basis identity. Canonical case names own semantic ordering. Explicit codec constants own wire values.

### Generate codecs invisibly

Rejected for the initial design. Generated encode/decode APIs obscure partiality and trust boundaries. Ordinary exhaustive Wheeler functions are testable and proof-friendly. Later codec sugar must elaborate to visible specified semantics.

### Evaluate arbitrary pure Wheeler functions at compile time

Deferred. It requires termination, effect, cache-identity, and resource models far beyond named constants. The first evaluator remains deliberately dull.

### Store constants as immutable globals

Rejected. That adds state, startup order, bytecode, and history for values already known to the compiler. These values need no runtime initialization.

### Permit coherent encoding for any enum cardinality

Deferred. Non-power-of-two domains leave invalid computational-basis states and require a subspace/leakage contract. Refusing them at first keeps the rule correct.

## Open questions

- What certificate rule should connect an explicit codec's exhaustive encoder and partial decoder to a checked round-trip theorem (owner: proof maintainers. Decision point: before codec proof claims)?

## References

- [WIP-0001](WIP-0001-reversible-bytecode-and-machine-state.md)
- [WIP-0002](WIP-0002-unified-classical-quantum-semantics.md)
- [WIP-0005](WIP-0005-wheeler-source-language.md)
- [WIP-0006](WIP-0006-concrete-syntax-tooling-and-teaching.md)
- [WIP-0007](WIP-0007-self-hosting-compiler-and-bootstrap.md)
- [WIP-0011](WIP-0011-integrated-proofs-and-certificates.md)
- [WIP-0013](WIP-0013-typed-frames-control-flow-and-storage.md)
- [WIP-0016](WIP-0016-nonconfigurable-source-formatter.md)
- [WIP-0029](WIP-0029-parametric-polymorphism-and-bounded-specialization.md)
- [WIP-0030](WIP-0030-coherent-type-classes-and-associated-types.md)
- [WIP-0031](WIP-0031-reversible-quantum-and-effect-polymorphism.md)
- [Bytecode reference](../../public/reference/bytecode.md)
- [Language profile](../../public/reference/language-profile.md)
