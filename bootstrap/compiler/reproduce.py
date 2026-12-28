#!/usr/bin/env python3
"""Compile working tree edits, reproduce HEAD or recover a reviewed compiler."""

import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
ECJ = "3f3b20eb897228435ed74d7f15de7a2ca637af3156a46e1000a61230bde70562"
ENVIRONMENT = {"LC_ALL": "C", "TZ": "UTC"}
JAVA = ["-XX:ActiveProcessorCount=2", "-Xmx1450m"]
MAIN = "com.typeobject.wheeler.tools.Wheeler"
EXAMPLES = "com.typeobject.wheeler.tools.BootstrapExamples"
SHA = "[0-9a-f]{64}"
MODULES = ("core", "package", "runtime", "stage0", "tools")
HOST_TOOLS = ("BootstrapCompilerCommand", "BootstrapCompilerPolicy", "BootstrapHeaders",
              "BootstrapModuleSources", "PackageFiles", "PhysicalEvidenceFile", "TargetSourceSet")
RECOVERY = "com.typeobject.wheeler.tools.BootstrapCompilerCommand"


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def canonical(value):
    return (json.dumps(value, sort_keys=True, separators=(",", ":")) + "\n").encode()


def inventory(root, files, record):
    # Publish the hash preimage. A single digest cannot tell reviewers which
    # source, class or host file changed between workers.
    rows = {path.relative_to(root).as_posix(): digest(path) for path in files}
    if not rows:
        raise ValueError(f"empty input tree: {root}")
    record.write_bytes(canonical(rows))
    return digest(record)


def jdk(home, evidence):
    # The VM, modules and shared libraries all run code during the derivation.
    # Record the host distribution as an opaque input, including its release file.
    files = sorted(path for path in home.rglob("*") if path.is_file())
    release = evidence / "release"
    shutil.copyfile(home / "release", release)
    return {"opaque": True, "tree": inventory(home, files, evidence / "jdk.json"),
            "bytes": sum(path.stat().st_size for path in files), "release": digest(release)}


def export(revision, target):
    target.mkdir()
    archive = subprocess.check_output(["git", "archive", revision], cwd=ROOT)
    subprocess.run(["tar", "-xf", "-"], input=archive, cwd=target, check=True)
    if digest(target / "bootstrap/compiler/reproduce.py") != digest(Path(__file__)):
        raise ValueError("the running bootstrap script differs from HEAD")


def recovery_files(source):
    tools = source / "bootstrap/tools/src/main/java/com/typeobject/wheeler/tools"
    files = [tools / (name + ".java") for name in HOST_TOOLS]
    for module in ("core", "package"):
        files.extend((source / "bootstrap" / module / "src/main/java").rglob("*.java"))
    return sorted(files)


def verify_host(classes):
    # Check what the Java compiler actually wrote. A new source dependency
    # must not silently put stage 0 or the full tools CLI back on the path.
    base = classes / "com/typeobject/wheeler"
    required = {"tools/BootstrapCompilerCommand", "core/vm/VirtualMachine", "packageformat/PackageArchive"}
    for file in classes.rglob("*.class"):
        name = file.relative_to(base).with_suffix("").as_posix()
        if not name.startswith(("core/", "packageformat/")):
            if not name.startswith("tools/") or name[6:].split("$")[0] not in HOST_TOOLS:
                raise ValueError(f"unexpected recovery class: {name}")
        required.discard(name)
    if required:
        raise ValueError(f"missing recovery classes: {sorted(required)}")


def compile_java(source, home, ecj, classes, files):
    classes.mkdir()
    target = os.path.relpath(classes, source)
    arguments = ["--release", "26", "-proc:none", "-encoding", "UTF-8", "-d", target,
                 "-classpath", target, "-sourcepath", target]
    if ecj is None:
        command = [home / "bin/javac", "-J-XX:ActiveProcessorCount=2"]
    else:
        command = [home / "bin/java", *JAVA, "-jar", ecj, "-nowarn"]

    # The empty output directory hides ambient classes and source trees.
    # Keep the exact argument order without embedding runner-specific paths.
    argv = [*command, *arguments, *(path.relative_to(source) for path in files)]
    subprocess.run(argv, cwd=source, env=ENVIRONMENT, check=True)
    return ["$ECJ" if arg == ecj else str(arg).replace(str(home), "$JDK") for arg in argv]


def build(work, revision, home, ecj, evidence):
    source = work / "source"
    classes = work / "classes"
    work.mkdir()
    evidence.mkdir()
    export(revision, source)

    files = sorted(path for module in MODULES
                   for path in (source / "bootstrap" / module / "src/main/java").rglob("*.java"))
    host = jdk(home, evidence)
    sources = inventory(source, files, evidence / "java-source.json")
    packages = (path for name in ("wheeler-compiler", "wheeler-core", "wheeler-examples", "bootstrap/compiler")
                for path in (source / name).rglob("*") if path.is_file())
    inputs = inventory(source, packages, evidence / "source.json")

    # Compile the stand-alone host before any stage-0 classes exist.
    recovery = work / "recovery"
    selected = recovery_files(source)
    minimal = compile_java(source, home, ecj, recovery, selected)
    verify_host(recovery)
    recipe = compile_java(source, home, ecj, classes, files)

    def classes_for(name, directory):
        return inventory(classes, (classes / directory).rglob("*.class"), evidence / (name + ".json"))

    return {"java-source": sources, "source": inputs, "jdk": host,
            "command": recipe, "cwd": work.name + "/source",
            "recovery-command": minimal,
            "recovery-source": inventory(source, selected, evidence / "recovery-source.json"),
            "recovery": inventory(recovery, recovery.rglob("*.class"), evidence / "recovery.json"),
            "classes": classes_for("classes", "."),
            "compiler": classes_for("compiler", "com/typeobject/wheeler/compiler"),
            "verifier": classes_for("verifier", "com/typeobject/wheeler/core/bytecode"),
            "vm": classes_for("vm", "com/typeobject/wheeler/core/vm")}


def same(left, right, description):
    if left != right:
        raise ValueError(f"different {description}")


def validate_report(report, seed, artifact, length, *, comparison="identical"):
    # A repeated malformed report must fail even when all stages agree.
    if len(report) != (5 if seed else 2):
        raise ValueError("wrong compiler report length")
    if not re.fullmatch(f"input {SHA} layout=packed options={SHA} limits={SHA}", report[-2]):
        raise ValueError("invalid compiler input report")
    expected = f"compiler {artifact} bytes={length} functions=([1-9][0-9]*) archive={SHA} lock={SHA}"
    output = re.fullmatch(expected, report[-1])
    if not output or int(output[1]) > 4096 or not 1 <= length <= 4_194_304:
        raise ValueError("invalid compiler output report")
    if seed:
        steps = re.fullmatch(r"transitions=([1-9][0-9]*) limit=4000000000 output-capacity=4194304",
                             report[0])
        if not steps or int(steps[1]) > 4_000_000_000:
            raise ValueError("invalid compiler execution report")
        headers = re.fullmatch(r"headers tool=([1-9][0-9]*) core=([1-9][0-9]*) output-capacity=14848",
                               report[1])
        if not headers or any(int(count) > 4_000_000_000 for count in headers.groups()):
            raise ValueError("invalid header execution report")
        same(report[2], f"seed {seed} comparison={comparison}", "seed report")


def physical(path, length=None):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"expected a physical file: {path}")
    with path.open("rb") as stream:
        if length is None:
            return stream.read()
        data = stream.read(length + 1)
        same(len(data), length, "physical file length")
        return data


def execution(name, fields):
    match = re.fullmatch(r"([1-9][0-9]*) ([1-9][0-9]*) (none|binary|utf8) (\S+) (\S+)", fields)
    if not match:
        raise ValueError(f"invalid execution report for {name}")
    steps, rewound = int(match[1]), int(match[2])
    if steps > 4_000_000 or (name == "calibrationcompiler" and steps == 1):
        raise ValueError(f"invalid step count for {name}")
    same(rewound, 1 if name == "calibrationcompiler" else steps, name + " rewind boundary")

    mode, source, output = match.groups()[2:]
    if mode == "none":
        same((source, output), ("-", "-"), name + " absent host effects")
        source = output = ""
    elif not all(re.fullmatch("(?:[0-9a-f]{2})+", data) for data in (source, output)):
        raise ValueError(f"invalid host bytes for {name}")
    return {"steps": steps, "rewound": rewound, "mode": mode, "input-hex": source,
            "output-hex": output, "output-capacity": len(output) // 2}


def artifact_sections(data, kind):
    # BytecodeReader checks the program. Read the directory independently so
    # a wrong program kind or execution count cannot pass by repetition.
    if len(data) < 40 or data[:8] != b"WHEELBC\0":
        raise ValueError("missing artifact header")
    size, count, stride, offset = struct.unpack_from("<QIIQ", data, 16)
    same((size, stride, offset), (len(data), 32, 40), "artifact header")
    if not 6 <= count <= 64 or offset + count * stride > size:
        raise ValueError("invalid artifact directory")

    sections = {}
    for code, _, start, length, _, _ in struct.iter_unpack("<IIQQII", data[offset:offset + stride * count]):
        if code in sections or length < 4 or start + length > size:
            raise ValueError("invalid artifact section")
        sections[code] = data[start:start + length]
    if len(sections.get(1, b"")) != 24:
        raise ValueError("missing artifact manifest")
    same(struct.unpack_from("<IIQ", sections[1], 8),
         (4_000_000, ("CLASSICAL", "QUANTUM", "HYBRID").index(kind), 4_000_000), "artifact policy")
    same({7, 8} & sections.keys(), set() if kind == "CLASSICAL" else {7, 8}, "workflow sections")
    return sections


def workflow(name, fields, sections):
    # A workflow can discard observations or commit them. It cannot rewind
    # a physical measurement. Each example resumes the job at every suspension.
    row = re.fullmatch(r"([1-9][0-9]*) 0 (\S+) (\S+) (\S+) (\S+) (\S+)", fields)
    if not row:
        raise ValueError(f"invalid workflow report for {name}")
    steps, adapter, boundary, samples, state, identities = row.groups()
    dynamic = name in ("adaptivephaseestimation", "dynamicteleportation")
    same(adapter, "wheeler-dynamic-state-vector" if dynamic else "wheeler-state-vector",
         name + " workflow adapter")
    edges, quantum = sections[7], sections[8]
    count = struct.unpack_from("<I", edges)[0]
    registers = struct.unpack_from("<I", quantum)[0]
    if not 0 < count <= 4_000_000 or len(edges) != 4 + 32 * count or len(quantum) < 8 + 12 * registers:
        raise ValueError(f"invalid workflow extent for {name}")
    same(int(steps), count, name + " workflow steps")

    # Each MEASURE resumes exactly one job. The register it reads determines
    # the range of that observation, even if a later job overwrites its global.
    widths = []
    committed = False
    for opcode, first, _, _ in struct.iter_unpack("<QQQQ", edges[4:]):
        if opcode == 3:
            if first >= registers:
                raise ValueError(f"unknown measured register for {name}")
            width = struct.unpack_from("<I", quantum, 12 + 12 * first)[0]
            if not 1 <= width <= 62:
                raise ValueError(f"invalid measured width for {name}")
            widths.append(width)
        elif opcode == 7:
            committed = True
    same(boundary, "committed" if committed else "discarded", name + " transaction")
    jobs = len(widths)

    measurements = samples.split(",")
    submissions = identities.split(",")
    if len(measurements) != jobs or len(submissions) != jobs or len(set(submissions)) != jobs:
        raise ValueError(f"invalid number of submissions for {name}")
    if not all(re.fullmatch(SHA, item) for item in submissions):
        raise ValueError(f"invalid submission identity for {name}")
    if not all(re.fullmatch(r"0|[1-9][0-9]*", value) and int(value) < 1 << width
               for value, width in zip(measurements, widths)):
        raise ValueError(f"invalid measurement for {name}")

    values = {}
    for field in state.split(","):
        item = re.fullmatch(r"([a-zA-Z_][a-zA-Z_0-9]*)=(0|-?[1-9][0-9]*)", field)
        if not item or item[1] in values or not -(1 << 63) <= int(item[2]) < 1 << 63:
            raise ValueError(f"invalid workflow global for {name}")
        values[item[1]] = int(item[2])
    same(list(values), sorted(values), name + " workflow global order")
    return {"steps": int(steps), "rewound": 0, "adapter": adapter, "transaction": boundary,
            "measurements": list(map(int, measurements)), "globals": values, "submissions": submissions,
            "replay": "target-free", "output-hex": ""}


def example_frame(data, originals):
    # Check the exact byte windows against the export. A digest of the
    # frame alone would also bless a rewritten or flattened source set.
    if len(data) < 6:
        raise ValueError("missing source frame")
    selector, count, root = struct.unpack_from("<iBB", data)
    cursor = 6 + count * 4
    if selector != -2 or not 1 <= count <= 8 or root >= count or cursor > len(data):
        raise ValueError("invalid source frame header")
    files = []
    for length in struct.unpack_from(f"<{count}I", data, 6):
        if not 1 <= length <= 32_768 or length > len(data) - cursor:
            raise ValueError("invalid source extent")
        identity = hashlib.sha256(data[cursor:cursor + length]).hexdigest()
        if identity not in originals:
            raise ValueError("source absent from the export")
        files.append(identity)
        cursor += length
    same(cursor, len(data), "source frame length")
    return {"root": root, "sources": files, "sha256": hashlib.sha256(data).hexdigest()}


def verify_example_set(output, artifacts, summary):
    index = output / "wheeler.artifact-set.json"
    same(set(output.iterdir()), {index} | {output / a["path"] for a in artifacts}, "example files")
    artifacts.sort(key=lambda a: a["path"])
    profile = "wheeler.artifact-set/1"
    fields = [profile]
    for item in artifacts:
        fields.extend((item["path"], item["sha256"], str(item["bytes"])))
    identity = hashlib.sha256()
    for field in fields:
        data = field.encode()
        identity.update(struct.pack("<I", len(data)))
        identity.update(data)
    value = identity.hexdigest()
    same(summary, f"manifested {len(artifacts)} artifacts ({value})", "example set identity")
    same(physical(index), canonical({"profile": profile, "identity": value, "artifacts": artifacts}),
         "example artifact manifest")
    return {"identity": value, "manifest": digest(index)}


def validate_examples(output, report, diagnostics, seed, sources):
    same(diagnostics, b"", "example diagnostics")
    if len(report) < 3:
        raise ValueError("missing example report")
    header = re.fullmatch(f"examples ({SHA}) ({SHA}) ({SHA}) ([1-9][0-9]*) ({SHA}|-) 4000000000 4194304",
                          report[0])
    if not header:
        raise ValueError("invalid example header")
    archive, lock, manifest, count, compiler = header.groups()
    same(compiler, seed or "-", "example compiler")
    same(lock, sources["wheeler-examples/wheeler.package.lock.yaml"], "example lock")
    same(manifest, sources["wheeler-examples/wheeler.package.yaml"], "example manifest")
    same(len(report) - 2, int(count), "example target count")

    targets, transitions, artifacts = {}, {}, []
    inputs = output.parent / "inputs"
    originals = {sha for path, sha in sources.items() if path.endswith(".w")}
    for line in report[1:-1]:
        row = re.fullmatch(f"([a-z][a-z0-9.-]*) (CLASSICAL|QUANTUM|HYBRID) ({SHA}) ({SHA}) "
                           r"(0|[1-9][0-9]*) (.+)", line)
        if not row:
            raise ValueError("invalid example target record")
        name, kind, frame, identity, steps, details = row.groups()
        if name in targets:
            raise ValueError(f"duplicate example {name}")

        # Check each published file against the original reference bytes.
        # Equal report hashes alone cannot establish a complete output set.
        filename = name + ".wbc"
        reference = physical(output.parent / "stage0" / filename)
        same(hashlib.sha256(reference).hexdigest(), identity, name + " reference")
        source = example_frame(physical(inputs / (name + ".frame")), originals)
        same(source["sha256"], frame, name + " input")
        same(physical(output / filename), reference, name + " artifact bytes")
        artifacts.append({"path": filename, "bytes": len(reference), "sha256": identity})
        if seed:
            if not 0 < int(steps) <= 4_000_000_000:
                raise ValueError(f"invalid compiler transitions for {name}")
            transitions[name] = int(steps)
        else:
            same(steps, "0", name + " unexpected compiler transitions")

        sections = artifact_sections(reference, kind)
        result = execution(name, details) if kind == "CLASSICAL" else workflow(name, details, sections)
        targets[name] = {"kind": kind, "input": source, "reference": identity, "execution": result}

    same(list(targets), sorted(targets), "example order")
    same(Counter(t["kind"] for t in targets.values()),
         {"CLASSICAL": 35, "QUANTUM": 14, "HYBRID": 3}, "example coverage")
    same(set(inputs.iterdir()), {inputs / (n + ".frame") for n in targets}, "example input files")
    common = {"archive": archive, "lock": lock, "manifest": manifest, "targets": targets}
    return common, {"transitions": transitions, **verify_example_set(output, artifacts, report[-1])}


def examples(work, homes, runs):
    results = work / "results"
    directory = results / "examples"
    directory.mkdir()
    seeds = {stage["name"]: stage["sha256"] for stage in runs}
    records = []
    for name in ("stage0", "diverse", "stage1", "stage2", "stage3"):
        builder = "ecj" if name == "diverse" else "javac"
        source = work / builder / "source"
        arguments = [*JAVA, "-cp", "../classes", EXAMPLES, "../../results/examples/" + name]
        seed = None
        if name != "stage0":
            seed = seeds[name]
            arguments.extend([f"../../results/{name}.wbc", seed])

        print(f"{builder}: {name} examples", flush=True)
        result = subprocess.run([homes[builder] / "bin/java", *arguments], cwd=source,
                                env=ENVIRONMENT, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if result.returncode:
            raise ValueError(result.stderr.decode(errors="replace"))
        sources = json.loads((results / builder / "source.json").read_bytes())
        report = result.stdout.decode().splitlines()
        common, evidence = validate_examples(directory / name, report, result.stderr, seed, sources)
        if name == "stage0":
            reference = common
        else:
            same(common, reference, name + " example sources, artifacts or execution")
            if name == "diverse":
                diverse = evidence
            else:
                same(evidence, diverse, name + " example compiler execution")

        records.append({"name": name, "builder": builder, "seed": seed, "diagnostics": "",
                        "command": ["$JDK/bin/java", *arguments], "cwd": builder + "/source", **evidence})
        print(report[-1], flush=True)

    return {**reference, "runs": records, "layout": "source-order", "steps": 4_000_000,
            "history": 4_000_000, "output-capacity": 4_194_304, "transition-limit": 4_000_000_000}


def reproduce(run, accept):
    # Only the separately built seed may run before the diverse comparison.
    # Its output must match even when the ordinary stage would reproduce a bug.
    trusted = run("ecj", "trusted")
    candidate = run("javac", "stage1")
    same(trusted, candidate, "stage-0 outputs or input records")
    diverse = run("ecj", "diverse", "trusted")
    same(diverse, candidate, "diverse compiler bytes, input records or diagnostics")

    stage2 = run("javac", "stage2", "stage1")
    same(stage2, diverse, "ordinary and diverse rebuilds")
    stage3 = run("javac", "stage3", "stage2")
    same(stage3, stage2, "recovery rebuild")
    return accept()


def pins(seed, report):
    return seed, report[-2].split()[1], report[-1].split(" lock=")[1]


def fixed_point(evidence, expected):
    # The reviewer chooses the digest through a separate trusted channel.
    # A seed next to an unpinned report could authorize its own execution.
    data = physical(evidence)
    same(hashlib.sha256(data).hexdigest(), expected, "fixed-point evidence identity")
    record = json.loads(data)
    same(canonical(record), data, "fixed-point evidence encoding")
    if type(record["schema"]) is not int or record["schema"] != 1:
        raise ValueError("invalid fixed-point schema")
    if not isinstance(record["script"], str) or not re.fullmatch(SHA, record["script"]):
        raise ValueError("invalid bootstrap script identity")
    same(record["environment"], ENVIRONMENT, "compiler environment")
    source = record["builder"]["javac"]["recovery-source"]
    if not isinstance(source, str) or not re.fullmatch(SHA, source):
        raise ValueError("invalid recovery source inventory")
    same(source, record["builder"]["ecj"]["recovery-source"], "recovery source inventories")

    runs = record["runs"]
    stages = [("ecj", "trusted", None), ("javac", "stage1", None), ("ecj", "diverse", "trusted"),
              ("javac", "stage2", "stage1"), ("javac", "stage3", "stage2")]
    same(len(runs), len(stages), "compiler stage count")
    seed, size = runs[0]["sha256"], runs[0]["bytes"]
    if (not isinstance(seed, str) or not re.fullmatch(SHA, seed)
            or type(size) is not int or not 1 <= size <= 4_194_304):
        raise ValueError("invalid recovery seed identity or length")

    for run, stage in zip(runs, stages):
        same((run["builder"], run["name"], run["seed"]), stage, "compiler ancestry")
        if type(run["bytes"]) is not int:
            raise ValueError("invalid compiler length")
        parent = seed if stage[2] else None
        same((run["sha256"], run["bytes"], run["parent"], run["diagnostics"]),
             (seed, size, parent, ""), "compiler result")
        validate_report(run["report"], parent, seed, size)
        same(run["report"][-2:], runs[0]["report"], "compiler inputs and output")
        if parent:
            same(run["report"], runs[2]["report"], "VM execution records")

        # Check the command as well as the parent label. A diverse run
        # that actually loaded stage 1 cannot establish independence.
        arguments = stage_arguments(stage[1], stage[2], pins(seed, run["report"]))
        same((run.get("cwd"), run.get("command")), (stage[0] + "/source", ["$JDK/bin/java", *arguments]),
             "compiler invocation")
    return record


def current_host(record):
    # Only the new script and host run during recovery. An older build may
    # have used different sources for both.
    same(record["script"], digest(Path(__file__)), "recovery script")
    return record["builder"]["javac"]["recovery-source"]


def recovery_record(evidence, expected):
    record = fixed_point(evidence, expected)
    final = record["runs"][-1]
    return pins(final["sha256"], final["report"]), final["report"], current_host(record)


def stage_host(root, work, expected):
    # Compile the copies we hashed. An edit in the checkout after the
    # inventory check cannot change what javac reads.
    source = work / "source"
    files = []
    for original in recovery_files(root):
        copy = source / original.relative_to(root)
        copy.parent.mkdir(parents=True, exist_ok=True)
        copy.write_bytes(physical(original))
        files.append(copy)

    same(inventory(source, files, work / "sources.json"), expected, "recovery source inventory")
    return files


def recovery_arguments(output, seed, reference, identities, workspace="."):
    return [*JAVA, "-cp", "../recovery", RECOVERY, str(workspace), str(output), str(seed),
            str(reference), *identities]


def stage_arguments(name, seed, identities):
    destination = f"../../results/{name}.wbc"
    if seed:
        return recovery_arguments(destination, f"../../results/{seed}.wbc",
                                  "../../results/stage1.wbc", identities)
    return [*JAVA, "-cp", "../classes", MAIN, "bootstrap-compiler", ".", "--output", destination]


def recovery_host(work, home, source_hash):
    files = stage_host(ROOT, work, source_hash)
    classes = work / "recovery"
    recipe = compile_java(work / "source", home, None, classes, files)
    verify_host(classes)
    return recipe


def invoke_recovery(work, home, arguments):
    result = subprocess.run([home / "bin/java", *arguments], cwd=work / "source", env=ENVIRONMENT,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode:
        raise ValueError(result.stderr.decode(errors="replace"))
    same(result.stderr, b"", "recovery diagnostics")
    return result.stdout.decode().splitlines()


def recover(output, home, seed, evidence, expected):
    identities, original, source_hash = recovery_record(evidence, expected)
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)

    # No Git, ECJ, Gradle or Java source compiler for Wheeler is needed here.
    # Keep the result private until the independent file and report checks pass.
    with tempfile.TemporaryDirectory(dir=output.parent) as directory:
        work = Path(directory).resolve()
        artifact = work / "recovered.wbc"
        recovery_host(work, home, source_hash)
        arguments = recovery_arguments(artifact, seed, seed, identities, ROOT)
        report = invoke_recovery(work, home, arguments)
        data = physical(artifact)
        same(hashlib.sha256(data).hexdigest(), identities[0], "recovered compiler")
        validate_report(report, identities[0], identities[0], len(data))
        same(report, original, "recovered compiler execution record")
        os.link(artifact, output)
        print(*report, sep="\n")


def checked_seed(seed, run):
    data = physical(seed, run["bytes"])
    same(hashlib.sha256(data).hexdigest(), run["sha256"], "parent compiler")
    return data


def develop(output, home, seed, evidence, expected):
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)
    record = fixed_point(evidence, expected)
    source_hash = current_host(record)
    original = record["runs"][-1]
    data = checked_seed(seed, original)
    identity, _, lock = pins(original["sha256"], original["report"])

    # The developer has no trusted digest for a fresh edit. Compile it once
    # with the installed seed. Never run the resulting compiler here.
    with tempfile.TemporaryDirectory(dir=output.parent) as directory:
        work = Path(directory).resolve()
        (work / "seed.wbc").write_bytes(data)
        recovery_host(work, home, source_hash)
        arguments = [*JAVA, "-cp", "../recovery", RECOVERY, "--develop", str(ROOT),
                     "../candidate.wbc", "../seed.wbc", identity, lock]
        report = invoke_recovery(work, home, arguments)
        artifact = work / "candidate.wbc"
        candidate = physical(artifact)
        result = hashlib.sha256(candidate).hexdigest()
        validate_report(report, identity, result, len(candidate), comparison="none")

        # Only the source and the result can change. Check the reported
        # policy against the installed build and the count against the WBC.
        same(report[-2].split()[2:], original["report"][-2].split()[2:], "compiler policy")
        same(pins(identity, report)[2], lock, "compiler lock")
        sections = artifact_sections(candidate, "CLASSICAL")
        if 5 not in sections:
            raise ValueError("missing compiler functions")
        functions = struct.unpack_from("<I", sections[5])[0]
        same(report[-1].split()[3], f"functions={functions}", "compiler function count")
        os.link(artifact, output)
        print(*report, sep="\n")


def successor(output, home, seed, parent_evidence, parent_pin, evidence, expected):
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)
    parent = fixed_point(parent_evidence, parent_pin)
    current = fixed_point(evidence, expected)
    source_hash = current_host(current)

    # A second run of the same compiler would only test --recover. Require
    # a change to both the compiler package and the executable it produces.
    old, new = (record["runs"][-1] for record in (parent, current))
    before, after = old["report"], new["report"]
    prior = old["sha256"]
    identity, frame, lock = pins(new["sha256"], after)
    revisions = [record["revision"] for record in (parent, current)]
    if not all(isinstance(r, str) and re.fullmatch("[0-9a-f]{40}", r) for r in revisions):
        raise ValueError("invalid compiler revision")
    archives = [report[-1].split(" archive=")[1].split()[0] for report in (before, after)]
    if (revisions[0] == revisions[1] or prior == identity or pins(prior, before)[1] == frame
            or archives[0] == archives[1]):
        raise ValueError("expected a changed compiler and source archive")

    data = checked_seed(seed, old)
    with tempfile.TemporaryDirectory(dir=output.parent) as directory:
        work = Path(directory).resolve()
        (work / "parent.wbc").write_bytes(data)
        results = work / "results"
        results.mkdir()
        recipe = recovery_host(work, home, source_hash)
        classes = work / "recovery"
        builder = {"command": recipe, "cwd": "source", "recovery-source": source_hash,
                   "recovery": inventory(classes, classes.rglob("*.class"), results / "recovery.json"),
                   "jdk": jdk(home, results)}
        (work / "sources.json").rename(results / "recovery-source.json")
        runs = []

        def run(name, arguments, parent_id, comparison):
            report = invoke_recovery(work, home, arguments)
            artifact = physical(results / (name + ".wbc"), new["bytes"])
            same(hashlib.sha256(artifact).hexdigest(), identity, name + " compiler")
            validate_report(report, parent_id, identity, len(artifact), comparison=comparison)
            same(report[-2:], after[-2:], name + " input, policy and output")
            command = ["$JDK/bin/java", *("$WORKSPACE" if arg == str(ROOT) else arg for arg in arguments)]
            runs.append({"name": name, "sha256": identity, "bytes": len(artifact), "parent": parent_id,
                         "command": command, "cwd": "source", "report": report, "diagnostics": ""})
            print(*report, sep="\n", flush=True)
            return artifact

        # The first VM can take a different number of steps. It has only
        # the old compiler and the new source. Check its result against the
        # reviewed diverse build before using that result as a compiler.
        first = "../results/successor.wbc"
        arguments = [*JAVA, "-cp", "../recovery", RECOVERY, "--successor", str(ROOT), first,
                     "../parent.wbc", prior, frame, lock, identity]
        candidate = run("successor", arguments, prior, "sha256")
        rebuild = recovery_arguments("../results/rebuilt.wbc", first, first, (identity, frame, lock), ROOT)
        same(run("rebuilt", rebuild, identity, "identical"), candidate, "successor bytes")
        same(runs[-1]["report"], after, "successor execution record")
        same(physical(results / "successor.wbc"), candidate, "published successor")

        record = {"schema": 1, "parent-evidence": parent_pin, "evidence": expected,
                  "parent-revision": revisions[0], "revision": revisions[1], "script": current["script"],
                  "environment": ENVIRONMENT, "builder": builder, "runs": runs}
        (results / "successor.json").write_bytes(canonical(record))
        output.mkdir()
        results.replace(output)


def check(output, ecj, ordinary, alternate):
    same(digest(ecj), ECJ, "ECJ 3.47.0 checksum")
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)

    # No intermediate compiler lives in a public output directory. Keep
    # both exports and the exact files compared as seeds private until success.
    with tempfile.TemporaryDirectory(dir=output.parent) as directory:
        work = Path(directory).resolve()
        results = work / "results"
        results.mkdir()
        homes = {"ecj": alternate, "javac": ordinary}
        builders = {name: build(work / name, revision, home, ecj if name == "ecj" else None,
                                results / name) for name, home in homes.items()}
        for key in ("source", "java-source", "recovery-source"):
            same(builders["ecj"][key], builders["javac"][key], key + " inputs")
        for key in ("jdk", "compiler", "verifier", "vm", "recovery"):
            if builders["ecj"][key] == builders["javac"][key]:
                raise ValueError(f"identical ordinary and diverse {key}")

        runs = []

        def run(builder, name, seed=None):
            artifact = results / (name + ".wbc")
            parent = None
            identities = None
            if seed:
                parent = next(stage["sha256"] for stage in runs if stage["name"] == seed)
                same(digest(results / (seed + ".wbc")), parent, "seed before execution")
                identities = pins(parent, runs[0]["report"])

            arguments = stage_arguments(name, seed, identities)

            print(f"{builder}: {name}", flush=True)
            result = subprocess.run([homes[builder] / "bin/java", *arguments],
                                    cwd=work / builder / "source", env=ENVIRONMENT,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            if result.returncode:
                raise ValueError(result.stderr.decode(errors="replace"))

            # Both host compilers must report the same input frame, lock and
            # policy. Compare the original files independently of those reports.
            report = result.stdout.decode().splitlines()
            same(result.stderr, b"", name + " compiler diagnostics")
            data = physical(artifact)
            identity = hashlib.sha256(data).hexdigest()
            validate_report(report, parent, identity, len(data))
            if seed and name != "diverse":
                same(report, runs[2]["report"], "VM execution records")

            print(*report, sep="\n", flush=True)
            runs.append({"builder": builder, "name": name, "seed": seed, "parent": parent,
                         "sha256": identity, "bytes": len(data), "report": report,
                         "command": ["$JDK/bin/java", *arguments], "cwd": builder + "/source",
                         "diagnostics": result.stderr.decode()})

            # Only the three VM runs have transition and seed reports. The
            # final two lines identify the common inputs and output for all five.
            return data, report[-2:], result.stderr

        acceptance = reproduce(run, lambda: examples(work, homes, runs))
        for stage in runs:
            same(digest(results / (stage["name"] + ".wbc")), stage["sha256"], "published compiler")

        record = {"schema": 1, "revision": revision, "builder": builders, "environment": ENVIRONMENT,
                  "script": digest(Path(__file__)), "runs": runs, "examples": acceptance,
                  "ecj": {"opaque": True, "sha256": ECJ, "bytes": ecj.stat().st_size,
                          "origin": "org.eclipse.jdt:ecj:3.47.0"}}
        path = results / "fixed-point.json"
        path.write_bytes(canonical(record))

        # Reserve the destination without replacing a racing publisher.
        # The parent is on the same volume, so rename commits the whole tree.
        output.mkdir()
        results.replace(output)
        print("fixed-point.json", digest(output / path.name))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--ecj", type=Path)
    mode.add_argument("--develop", type=Path, metavar="SEED",
                      help="compile working tree edits once without running the result")
    mode.add_argument("--recover", type=Path, metavar="SEED")
    mode.add_argument("--successor", type=Path, metavar="PRIOR_SEED")
    parser.add_argument("--parent-evidence", type=Path)
    parser.add_argument("--parent-evidence-sha256")
    parser.add_argument("--alternate-jdk", type=Path)
    parser.add_argument("--evidence", type=Path)
    parser.add_argument("--evidence-sha256")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    home = Path(os.environ["JAVA_HOME"]).resolve(strict=True)
    if not args.successor and (args.parent_evidence or args.parent_evidence_sha256 is not None):
        parser.error("parent evidence requires --successor")
    if args.develop or args.recover or args.successor:
        if args.alternate_jdk or not args.evidence or not args.evidence_sha256:
            parser.error("seeded builds need --evidence and --evidence-sha256 and only one JDK")
        if args.develop:
            develop(args.output.absolute(), home, args.develop, args.evidence, args.evidence_sha256)
        elif args.successor:
            if not args.parent_evidence or not args.parent_evidence_sha256:
                parser.error("--successor needs --parent-evidence and --parent-evidence-sha256")
            successor(args.output.absolute(), home, args.successor, args.parent_evidence,
                      args.parent_evidence_sha256, args.evidence, args.evidence_sha256)
        else:
            recover(args.output.absolute(), home, args.recover.absolute(), args.evidence, args.evidence_sha256)
    else:
        if not args.alternate_jdk or args.evidence or args.evidence_sha256 is not None:
            parser.error("the cold build needs --alternate-jdk and no prior evidence")
        check(args.output.absolute(), args.ecj.resolve(strict=True), home, args.alternate_jdk.resolve(strict=True))


if __name__ == "__main__":
    main()
