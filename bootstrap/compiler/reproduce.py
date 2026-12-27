#!/usr/bin/env python3
"""Rebuild the locked Wheeler compiler from HEAD without Gradle or a prior WBC."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
ECJ = "3f3b20eb897228435ed74d7f15de7a2ca637af3156a46e1000a61230bde70562"
ENVIRONMENT = {"LC_ALL": "C", "TZ": "UTC"}
JAVA = ["-XX:ActiveProcessorCount=2", "-Xmx1450m"]
MAIN = "com.typeobject.wheeler.tools.Wheeler"
MODULES = ("core", "package", "runtime", "stage0", "tools")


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


def build(work, revision, home, ecj, evidence):
    source = work / "source"
    classes = work / "classes"
    work.mkdir()
    evidence.mkdir()
    export(revision, source)
    classes.mkdir()

    files = sorted(path for module in MODULES
                   for path in (source / "bootstrap" / module / "src/main/java").rglob("*.java"))
    arguments = ["--release", "26", "-proc:none", "-encoding", "UTF-8", "-d", "../classes"]
    if ecj is None:
        command = [home / "bin/javac", "-J-XX:ActiveProcessorCount=2"]
    else:
        command = [home / "bin/java", *JAVA, "-jar", ecj, "-nowarn"]

    # Keep the exact argument order without embedding runner-specific paths.
    argv = [*command, *arguments, *(path.relative_to(source) for path in files)]
    recipe = ["$ECJ" if arg == ecj else str(arg).replace(str(home), "$JDK") for arg in argv]
    host = jdk(home, evidence)
    sources = inventory(source, files, evidence / "java-source.json")
    packages = (path for name in ("wheeler-compiler", "wheeler-core", "bootstrap/compiler")
                for path in (source / name).rglob("*") if path.is_file())
    inputs = inventory(source, packages, evidence / "source.json")
    subprocess.run(argv, cwd=source, env=ENVIRONMENT, check=True)

    def classes_for(name, directory):
        return inventory(classes, (classes / directory).rglob("*.class"), evidence / (name + ".json"))

    return {"java-source": sources, "source": inputs, "jdk": host,
            "command": recipe, "cwd": work.name + "/source",
            "classes": classes_for("classes", "."),
            "compiler": classes_for("compiler", "com/typeobject/wheeler/compiler"),
            "verifier": classes_for("verifier", "com/typeobject/wheeler/core/bytecode"),
            "vm": classes_for("vm", "com/typeobject/wheeler/core/vm")}


def same(left, right, description):
    if left != right:
        raise ValueError(f"different {description}")


def validate_report(report, seed, artifact, length):
    # A repeated malformed report must fail even when all stages agree.
    sha = "[0-9a-f]{64}"
    if len(report) != (4 if seed else 2):
        raise ValueError("wrong compiler report length")
    if not re.fullmatch(f"input {sha} layout=packed options={sha} limits={sha}", report[-2]):
        raise ValueError("invalid compiler input report")
    expected = f"compiler {artifact} bytes={length} functions=[1-9][0-9]* archive={sha} lock={sha}"
    if not re.fullmatch(expected, report[-1]):
        raise ValueError("invalid compiler output report")
    if seed:
        steps = re.fullmatch(r"transitions=([1-9][0-9]*) limit=4000000000 output-capacity=4194304",
                             report[0])
        if not steps or int(steps[1]) > 4_000_000_000:
            raise ValueError("invalid compiler execution report")
        same(report[1], f"seed {seed} comparison=identical", "seed report")


def reproduce(run):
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
        for key in ("source", "java-source"):
            same(builders["ecj"][key], builders["javac"][key], key + " inputs")
        for key in ("jdk", "compiler", "verifier", "vm"):
            if builders["ecj"][key] == builders["javac"][key]:
                raise ValueError(f"identical ordinary and diverse {key}")

        runs = []

        def run(builder, name, seed=None):
            artifact = results / (name + ".wbc")
            arguments = [*JAVA, "-cp", "../classes", MAIN, "bootstrap-compiler", ".",
                         "--output", "../../results/" + artifact.name]
            parent = None
            if seed:
                parent = next(stage["sha256"] for stage in runs if stage["name"] == seed)
                same(digest(results / (seed + ".wbc")), parent, "seed before execution")
                arguments.extend(["--seed", f"../../results/{seed}.wbc",
                                  "--compare", "../../results/stage1.wbc"])

            print(f"{builder}: {name}", flush=True)
            result = subprocess.run([homes[builder] / "bin/java", *arguments],
                                    cwd=work / builder / "source", env=ENVIRONMENT,
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            if result.returncode:
                raise ValueError(result.stderr.decode(errors="replace"))

            # Both host compilers must report the same input frame, lock and
            # policy. Compare the original files independently of those reports.
            report = result.stdout.decode().splitlines()
            data = artifact.read_bytes()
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

        reproduce(run)
        for stage in runs:
            same(digest(results / (stage["name"] + ".wbc")), stage["sha256"], "published compiler")

        record = {"schema": 1, "revision": revision, "builder": builders, "environment": ENVIRONMENT,
                  "script": digest(Path(__file__)), "runs": runs,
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
    parser.add_argument("--ecj", required=True, type=Path)
    parser.add_argument("--alternate-jdk", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    check(args.output.absolute(), args.ecj.resolve(strict=True),
          Path(os.environ["JAVA_HOME"]).resolve(strict=True), args.alternate_jdk.resolve(strict=True))


if __name__ == "__main__":
    main()
