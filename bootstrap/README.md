# Disposable Java bootstrap

Everything Java or Gradle-owned in this repository lives below this directory. The directories one level above are Wheeler packages, language tooling, documentation, provider adapters, and repository metadata. None should acquire a stray `src/main/java` because a host helper wanted a shorter commute.

The modules here are temporary stage-0 infrastructure:

- `core` is the independent Java oracle for canonical bytecode and VM behavior.
- `stage0` is the bounded Java source compiler seed.
- `runtime`, `package`, and `tools` are host-side migration adapters.
- `examples` is the JUnit conformance harness, not an implementation package.

The `runtime/io` package is the executable stage-0 oracle for WIP-0032's bounded request, operation, completion, reap, positional-buffer, threaded-worker, batch, selection, dependency-graph, and receipt-monotonicity laws. It is deliberately synthetic: no successful test there is a durability receipt, and its Java spelling goes away with the rest of stage 0.

The canonical Wheeler compiler lives in [`../wheeler-compiler`](../wheeler-compiler). Stage 0 compiles that exact package into stage 1. Stage 1 compiles the same package and options into stage 2. Complete stage-1 and stage-2 artifacts must match byte for byte before the result can become a recovery-seed candidate.

## Rebuild the complete compiler

Run the [cold build](../docs/public/reference/bootstrap.md#reproduce-the-compiler-from-source)
from a Git checkout. It needs Python 3.11 or later, Git, `tar`, two JDKs and
the pinned ECJ jar. It reads the committed sources and uses no Gradle cache.

```bash
python3 bootstrap/compiler/reproduce.py --ecj "$ECJ" \
  --alternate-jdk "$ALTERNATE_JDK" --output fixed-point
```

The alternate compiler runs before the candidate. The script compares the
original bytes and diagnostics, then runs stage 1 and stage 2 in order.
After all five compilers agree, the diverse compiler and stages 1, 2 and 3
compile all 52 examples. The script checks the bytes against stage 0 before
execution. It tests rewind and replay for 35 classical programs. It recovers
pending jobs and checks target-free replay for 17 quantum and hybrid workflows.
`fixed-point/examples/` includes the source frames and per-stage artifact
sets. `fixed-point.json` records the compiler and program results.

The [offline recovery command](../docs/public/reference/bootstrap.md#recover-the-compiler-offline)
checks a separately pinned `fixed-point.json` and rebuilds the same revision
from `stage3.wbc`. It needs Python and one local JDK. The Wheeler seed reads
both package headers and compiles the locked sources. The VM class path has
no Java source compiler for Wheeler, Gradle or runtime package.

Use [`--develop`](../docs/public/reference/bootstrap.md#compile-working-tree-edits)
with the same seed and evidence to compile local edits without stage 0.
The command verifies the new compiler and stops before running it. Only a
separate cold build can compare it with the other derivations.

[Successor recovery](../docs/public/reference/bootstrap.md#rebuild-a-changed-compiler)
uses the prior compiler and separate pins for the old and new cold builds.
It builds the changed source, checks the new compiler against its reviewed
identity, then runs that compiler on the same source and compares every byte.

## Running the bootstrap gate

From the repository root:

```bash
./bootstrap/gradlew -p bootstrap clean check treeSitterTest
./bootstrap/gradlew -p bootstrap :tools:wheeler --args='check .'
```

Run the physical compiler checks after changing the catalog, products or linker:

```bash
./bootstrap/gradlew -p bootstrap :examples:closureEvidenceTest
```

The focused tests share two Wheeler passes over the archive and manifest.
One handles individual libraries. The other handles imported calls and groups.
Each VM stays within 65,535 lifetime buffer identities. Each selection starts a
fresh product archive, resets the counters and assigns ranks from zero. The
harness checks every owner and frame before sharing the results within that
test worker. JUnit runs up to two classes at once in that worker. Methods in
each class run in sequence. The graph, callable-free and linked closure tests
each run a separate VM. JUnit schedules these independent passes first so
that the final link can run alongside the batch tests. The linked closure
test compares the complete selected artifact prefix with stage 0 and checks
each relocated callable body. The ordinary tests own the coverage report.

## Trust boundary

A fixed point proves reproducibility, not innocence. A malicious seed can reproduce its payload while smiling politely. Thompson documented that trick before many projects documented their build flags. Recovery-seed promotion therefore also requires:

- reviewed, content-addressed Java stage-0 source and Wheeler compiler source.
- strict independent `.wbc` verification of every emitted stage.
- no network, credentials, clock, randomness, environment lookup, reflection, dynamic loading, or ambient source discovery in compiler semantics.
- deterministic source, symbol, diagnostic, section, and padding order.
- differential artifacts and diagnostics over the checked conformance corpus.
- builds under pinned, independently obtained JDK distributions.
- diverse double-compilation evidence before a recovery-seed update.
- a manifest binding seed, sources, options, limits, verifier, and complete outputs.

The diverse path must not execute the candidate seed before comparing its result. It may use an independently built prior Wheeler recovery compiler, another reviewed stage-0 implementation, or a separately sourced host toolchain capable of reproducing this seed. Agreement narrows the trust argument. It does not repeal the need to trust hardware, reviewers, and at least one derivation path.

`wheeler bootstrap-features` publishes the complete closed feature contract for a known recovery profile. `wheeler bootstrap-modules` derives the exact rooted compiler-tool graph from a canonical source archive and publishes its source identities atomically. `wheeler bootstrap-manifest` is the final stage-0 evidence gate. It compares canonical stage 1, stage 2, diverse output, and diagnostic bytes. It verifies the source package, schema-3 snapshot-bound lock, exact feature vocabulary, rooted module graph, and closed acceptance artifact set. It then writes `wheeler.bootstrap.yaml` atomically. It never executes the candidate and it rejects identical ordinary/diverse compiler or toolchain identities. The full option list and schema are in [`../docs/public/reference/bootstrap.md`](../docs/public/reference/bootstrap.md). The cold build records a comparison. Promotion also requires a closed acceptance set and reviewed provenance.

## Scope and deletion

Stage 0 grows only when canonical Wheeler compiler source cannot yet be compiled or independently checked without that slice. New package, test, documentation, coverage, optimizer, provider, or editor behavior belongs in Wheeler unless it is strictly required to cross the bootstrap boundary. Each promoted Wheeler authority deletes its Java counterpart.

Once the Wheeler compiler builds a fixed point, passes differential diagnostics and examples, and has an independently reproduced recovery seed, ordinary builds stop depending on this directory. WIP-0007 owns that cutover. WIP-0008 removes the remaining host runtime. A bootstrap ladder is useful. Carrying it around forever is performance art.
