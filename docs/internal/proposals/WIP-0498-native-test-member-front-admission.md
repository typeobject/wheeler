# WIP-0498: Native test member-front admission

| Field | Value |
| --- | --- |
| Status | Draft |
| Owners | Wheeler compiler and testing maintainers |
| Created | 2026-09-05 |
| Updated | 2026-12-25 |
| Area | Native source admission, test discovery |
| Depends on | WIP-0051, WIP-0497 |
| Supersedes | None |
| Superseded by | None |

## Boundary

Replacing `test` with `tetU` or `void` with `vojE` in two tagged declarations
used to produce a successful 39-byte report with zero selected tests.
[WIP-0497](WIP-0497-exact-source-word-admission.md) fixed the scanner's word
comparison. Discovery still skipped the malformed declarations because it
looked for a test keyword anywhere in the class.

## Change

`TestSourceTests.w` walks the class one declaration at a time. The compiler
finds the end of each member. The runner checks result, parameter, and field
types before filtering by tag. A local type can refer to itself or to a later
declaration. A bare name picks the local type first, then a unique public type
from a direct import. A public signature can only use public types.

The runner stages the names, row values, kinds, and step limits together. It
copies them to the caller once all selected cases match. An invalid declaration
stops the run before the empty-suite fallback can select a program entry.

`TestEntryProjection.w` finds the selected header and the ranges of its peers.
The runner uses the same ranges to measure and write the entry. Only the
selected header changes size. Each byte of a peer or old entry becomes a space.

## Stage-0 admission

`compilePackageTests` links the parsed module set before selecting tests. An
empty suite no longer bypasses result, parameter, or nominal-field binding.
Test roots permit zero or one entry. Executable, library, and dependency entry
rules remain distinct.

Modular nominal references reach the linker without a capitalization gate.
Lowercase forward, recursive, and imported names remain legal. Public API
checks recognize qualified local private types. The linker also admits the
existing `Done` primitive. Bare `void` is result-only, while a qualified name can
refer to a declared variant named `void`.

`SourceModuleAdmissionTest` covers empty suites, unbound names, void value
positions, lowercase references, and qualified private API exposure.
`SourcePresenceTest` checks linked completion values through execution and
rewind. These are stage-0 gates, not native compiler parity.

## Type lookup

The compiler and test runner need the same answer when a record and a variant
share a name. `SourceNominalNames.w` scans the rows the caller can see and
counts exact matches. Only one match gives the caller a usable row. The compiler
then counts earlier declarations of the same kind to get the bytecode type ID.

`Headers.w` lets a caller reuse the tokens from a single header scan to check
each direct import. This keeps the cost of scanning a file independent of the
number of names it refers to.

`SourceCallableTypeProducts.w` checks the source range before reading a primitive
or looking up a name. It checks the first parameter index before subtracting it
from the count. This lets the compiler reject the smallest signed index without
an arithmetic trap. Sharing result and parameter lookup cuts the main function
from 288 locals to 217. The native compiler allows 256.

## Evidence

- Reproduce both malformed tagged declarations against independent stage 0 and
  the native automatic-discovery transport.
- Reject malformed first and later fronts with zero selected tags, no matching
  tags, explicit descriptors, and automatic descriptors.
- Preserve valid empty discovery, ordinary helpers, entries, constants, nominal
  declarations, metadata, and parameter rows. A legitimate non-test member must
  not become a test or an error merely because of its name.
- Check complete caller publication and rewind. Keep the 255-case and complete
  physical-source boundaries in the confirming suite.

## Acceptance

- [x] Stage-0 type binding and void value rejection precede empty test selection.
- [x] The runner checks member syntax and types before tag selection.
- [x] Discovery uses the compiler's member parser.
- [x] Generate the selected entry from the same member ranges.
- [x] Both misspellings stop the run before the caller receives a report.
- [x] Invalid first and later members leave the descriptor tables untouched.
- [x] Run the selected mixed-member test with all its declarations intact.
- [x] Check all caller cells on rejection, rewind, and run all 255 cases.
- [x] Docs, examples, package identities, and locks agree.

## Selected entry execution

`TestSourceCompilation.w` passes the selected entry and each dependency to
`compileSourceSet` in separate windows. The typed compiler keeps the record,
variant, enum, helper named `entry`, global, constant and `steps(entry, 8)`
claim. The old minimal parser rejected the variant before code generation.

`NativeTestEntryProjectionExampleTest` selects `fast` from two tests. It checks
all emitted bytes against stage 0, runs the native artifact, rewinds and replays
it. The selected case constructs a variant and stores 7 in `observed`. Its
complete report matches independent execution and coverage. A false step
claim leaves the output untouched.
