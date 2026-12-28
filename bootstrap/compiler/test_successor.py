"""Check development and recovery without a copy of the new compiler."""

import hashlib
import json
from pathlib import Path
from subprocess import CompletedProcess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import reproduce as build
import test_reproduce


def sha(data):
    return hashlib.sha256(data).hexdigest()


def generation(revision, artifact, frame, archive, script, sources):
    compiler = sha(artifact)
    lock = sha(b"lock")
    common = [f"input {frame} layout=packed options={sha(b'options')} limits={sha(b'limits')}",
              f"compiler {compiler} bytes={len(artifact)} functions=1 archive={archive} lock={lock}"]
    execution = ["transitions=17 limit=4000000000 output-capacity=4194304",
                 "headers tool=25 core=12 output-capacity=14848",
                 f"seed {compiler} comparison=identical"]
    runs = []
    for builder, name, seed in [("ecj", "trusted", None), ("javac", "stage1", None),
                                ("ecj", "diverse", "trusted"), ("javac", "stage2", "stage1"),
                                ("javac", "stage3", "stage2")]:
        output = f"../../results/{name}.wbc"
        arguments = ["../classes", build.MAIN, "bootstrap-compiler", ".", "--output", output]
        if seed:
            arguments = ["../recovery", build.RECOVERY, ".", output, f"../../results/{seed}.wbc",
                         "../../results/stage1.wbc", compiler, frame, lock]

        runs.append({"name": name, "builder": builder, "seed": seed, "parent": compiler if seed else None,
                     "command": ["$JDK/bin/java", *build.JAVA, "-cp", *arguments], "cwd": builder + "/source",
                     "sha256": compiler, "bytes": len(artifact), "diagnostics": "",
                     "report": execution + common if seed else common})
    return {"schema": 1, "script": script, "revision": revision, "runs": runs,
            "builder": {name: {"recovery-source": sources} for name in ("ecj", "javac")},
            "environment": build.ENVIRONMENT}


class DevelopmentTest(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "candidate.wbc"
        self.seed = self.root / "seed.wbc"
        self.seed.write_bytes(b"installed")
        self.evidence = self.root / "fixed-point.json"
        self.original = generation("a" * 40, b"installed", sha(b"base"), sha(b"archive"),
                                   build.digest(Path(build.__file__)), sha(b"host"))
        self.evidence.write_bytes(build.canonical(self.original))
        self.pin = build.digest(self.evidence)

        self.data = test_reproduce.ExampleReportTest.artifact("CLASSICAL")
        self.report = ["transitions=13 limit=4000000000 output-capacity=4194304",
                       "headers tool=20 core=12 output-capacity=14848",
                       f"seed {sha(b'installed')} comparison=none",
                       f"input {sha(b'edit')} layout=packed options={sha(b'options')} limits={sha(b'limits')}",
                       f"compiler {sha(self.data)} bytes={len(self.data)} functions=1 "
                       f"archive={sha(b'edited archive')} lock={sha(b'lock')}"]
        self.calls = 0

    def run_build(self, race=False):
        def java(work, home, args):
            self.calls += 1
            self.assertFalse(self.output.exists())
            self.assertEqual(args, [*build.JAVA, "-cp", "../recovery", build.RECOVERY, "--develop",
                                    str(build.ROOT), "../candidate.wbc", "../seed.wbc",
                                    sha(b"installed"), sha(b"lock")])
            self.assertEqual((work / "seed.wbc").read_bytes(), b"installed")
            (work / "candidate.wbc").write_bytes(self.data)
            if race:
                self.output.write_bytes(b"other")
            return self.report

        with patch.object(build, "recovery_host") as host, patch.object(build, "invoke_recovery", java):
            build.develop(self.output, self.root, self.seed, self.evidence, self.pin)
            self.assertEqual(host.call_args.args[2], sha(b"host"))

    def test_builds_the_edit_once_without_running_the_result(self):
        self.run_build()
        self.assertEqual(self.output.read_bytes(), self.data)
        with self.assertRaises(FileExistsError):
            self.run_build()
        self.assertEqual(self.calls, 1)

    def test_never_replaces_a_dangling_link_or_a_racing_publisher(self):
        self.output.symlink_to(self.root / "missing")
        with self.assertRaises(FileExistsError):
            self.run_build()
        self.assertTrue(self.output.is_symlink())
        self.assertEqual(self.calls, 0)

        self.output.unlink()
        with self.assertRaises(FileExistsError):
            self.run_build(race=True)
        self.assertEqual(self.output.read_bytes(), b"other")
        self.assertEqual(self.calls, 1)

    def test_checks_the_reviewed_seed_and_host_before_compilation(self):
        with patch.object(self, "pin", sha(b"other")), self.assertRaises(ValueError):
            self.run_build()
        with patch.object(build, "digest", return_value=sha(b"edited script")), self.assertRaisesRegex(
                ValueError, "recovery script"):
            self.run_build()

        self.seed.write_bytes(b"different")
        with self.assertRaises(ValueError):
            self.run_build()
        self.seed.unlink()
        self.seed.symlink_to(self.evidence)
        with self.assertRaises(ValueError):
            self.run_build()
        self.assertEqual(self.calls, 0)
        self.assertFalse(self.output.exists())

    def test_rejects_drift_without_publishing_an_uncompared_compiler(self):
        for index, field, replacement in [
                (0, "13", "4000000001"), (2, "none", "identical"), (2, sha(b"installed"), sha(b"other")),
                (3, sha(b"options"), sha(b"other")), (3, sha(b"limits"), sha(b"other")),
                (4, sha(b"lock"), sha(b"other")), (4, sha(self.data), sha(b"other")),
                (4, "functions=1", "functions=2")]:
            with self.subTest(field=field), patch.object(self, "report", self.report.copy()):
                self.report[index] = self.report[index].replace(field, replacement)
                with self.assertRaises(ValueError):
                    self.run_build()
                self.assertFalse(self.output.exists())
                self.assertEqual({p.name for p in self.root.iterdir()}, {"seed.wbc", "fixed-point.json"})


class SuccessorTest(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.home = self.root / "jdk"
        self.home.mkdir()
        (self.home / "release").write_bytes(b"test JDK")
        self.seed = self.root / "seed.wbc"
        self.seed.write_bytes(b"parent")
        self.output = self.root / "out"
        self.parent = self.root / "old.json"
        self.current = self.root / "new.json"
        self.prior = generation("a" * 40, b"parent", sha(b"old frame"), sha(b"old archive"),
                                sha(b"older script"), sha(b"older host"))
        self.next = generation("b" * 40, b"successor", sha(b"new frame"), sha(b"new archive"),
                               build.digest(Path(build.__file__)), sha(b"host"))
        self.calls = []
        self.change = None
        self.diagnostics = b""

    def java(self, argv, **kwargs):
        self.assertFalse(self.output.exists())
        self.assertEqual(kwargs["env"], build.ENVIRONMENT)
        self.assertEqual(argv[1:6], [*build.JAVA, "-cp", "../recovery", build.RECOVERY])
        first = not self.calls
        self.calls.append(argv)
        cwd = kwargs["cwd"]
        target = cwd / argv[8 if first else 7]
        parent = cwd / argv[9 if first else 8]
        self.assertFalse(target.exists())
        report = self.next["runs"][-1]["report"].copy()
        if first:
            self.assertEqual(argv[6], "--successor")
            self.assertEqual(parent.read_bytes(), b"parent")
            self.assertEqual(list(cwd.parent.rglob("*.wbc")), [cwd.parent / "parent.wbc"])
            self.assertEqual(argv[10:], [sha(b"parent"), sha(b"new frame"), sha(b"lock"), sha(b"successor")])
            report[0] = report[0].replace("17", "30")
            report[1] = report[1].replace("25", "18")
            report[2] = f"seed {sha(b'parent')} comparison=sha256"
        else:
            self.assertEqual(argv[8], argv[9])
            self.assertEqual(parent.read_bytes(), b"successor")
            self.assertEqual(argv[10:], [sha(b"successor"), sha(b"new frame"), sha(b"lock")])
        target.write_bytes(b"successor")
        if self.change:
            self.change(len(self.calls), target, report)
        return CompletedProcess(argv, 0, ("\n".join(report) + "\n").encode(), self.diagnostics)

    def run_build(self, bad_pin=None):
        self.parent.write_bytes(build.canonical(self.prior))
        self.current.write_bytes(build.canonical(self.next))
        old = build.digest(self.parent)
        new = build.digest(self.current)

        def host(work, home, expected):
            self.assertEqual((home, expected), (self.home, sha(b"host")))
            (work / "source").mkdir()
            (work / "sources.json").write_bytes(b"host")
            classes = work / "recovery"
            classes.mkdir()
            (classes / "Host.class").write_bytes(b"test")
            return ["$JDK/bin/javac"]

        with patch.object(build, "recovery_host", host), patch.object(build.subprocess, "run", self.java):
            build.successor(self.output, self.home, self.seed, self.parent,
                            new if bad_pin == "parent" else old, self.current,
                            old if bad_pin == "current" else new)

    def test_rebuilds_the_first_successor_and_records_both_executions(self):
        self.run_build()
        self.assertEqual(len(self.calls), 2)
        for name in ("successor.wbc", "rebuilt.wbc"):
            self.assertEqual((self.output / name).read_bytes(), b"successor")
        data = (self.output / "successor.json").read_bytes()
        record = json.loads(data)
        self.assertEqual(data, build.canonical(record))
        self.assertNotIn(str(self.root).encode(), data)
        self.assertEqual(record["parent-evidence"], build.digest(self.parent))
        self.assertEqual(record["evidence"], build.digest(self.current))
        self.assertEqual([r["parent"] for r in record["runs"]], [sha(b"parent"), sha(b"successor")])
        self.assertEqual(record["runs"][1]["report"], self.next["runs"][-1]["report"])
        with self.assertRaises(FileExistsError):
            self.run_build()
        self.assertEqual(len(self.calls), 2)

    def test_rejects_changes_before_running_the_parent(self):
        for pin in ("parent", "current"):
            with self.assertRaises(ValueError):
                self.run_build(pin)
        for field, value in [("script", ""), ("revision", self.next["revision"]),
                             ("runs", self.next["runs"]), ("runs", self.prior["runs"][:-1])]:
            with patch.dict(self.prior, {field: value}), self.assertRaises(ValueError):
                self.run_build()
        with patch.dict(self.next, {"script": self.prior["script"]}), self.assertRaises(ValueError):
            self.run_build()
        self.seed.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            self.run_build()
        self.seed.unlink()
        self.seed.symlink_to(self.parent)
        with self.assertRaises(ValueError):
            self.run_build()
        self.assertEqual(self.calls, [])
        self.assertFalse(self.output.exists())

    def test_rejects_a_different_command_even_when_the_reports_agree(self):
        for record in (self.prior, self.next):
            run = record["runs"][2]
            for field, value in [("command", record["runs"][3]["command"]), ("cwd", "javac/source")]:
                with patch.dict(run, {field: value}), self.assertRaisesRegex(ValueError, "invocation"):
                    self.run_build()
        self.assertEqual(self.calls, [])

    def test_requires_a_changed_frame_and_source_archive(self):
        for frame, archive in [(b"new frame", b"old archive"), (b"old frame", b"new archive")]:
            self.prior = generation("a" * 40, b"parent", sha(frame), sha(archive),
                                    sha(b"older script"), sha(b"older host"))
            with self.assertRaisesRegex(ValueError, "changed compiler"):
                self.run_build()
        self.assertEqual(self.calls, [])

    def test_checks_diagnostics_and_exact_successor_counts(self):
        self.diagnostics = b"warning"
        with self.assertRaisesRegex(ValueError, "diagnostics"):
            self.run_build()
        self.assertEqual(len(self.calls), 1)
        self.assertFalse(self.output.exists())

        def drift(index, target, report):
            if index == 2:
                report[1] = report[1].replace("25", "26")

        self.calls.clear()
        self.diagnostics = b""
        self.change = drift
        with self.assertRaisesRegex(ValueError, "execution record"):
            self.run_build()
        self.assertEqual(len(self.calls), 2)
        self.assertFalse(self.output.exists())

    def test_never_replaces_an_output_link_or_a_racing_publisher(self):
        self.output.symlink_to(self.root / "missing")
        with self.assertRaises(FileExistsError):
            self.run_build()
        self.assertTrue(self.output.is_symlink())
        self.assertEqual(self.calls, [])
        self.output.unlink()

        def publish(index, target, report):
            if index == 2:
                self.output.mkdir()
                (self.output / "other").write_bytes(b"other")

        self.change = publish
        with self.assertRaises(FileExistsError):
            self.run_build()
        self.assertEqual(list(self.output.iterdir()), [self.output / "other"])
        self.assertEqual((self.output / "other").read_bytes(), b"other")

    def test_stops_at_the_first_bad_result_before_publication(self):
        for stage in (1, 2):
            for field in ("bytes", "input", "seed", "count", "output"):
                self.calls.clear()

                def change(index, target, report):
                    if index == stage:
                        if field == "bytes":
                            target.write_bytes(b"corrupted")
                        elif field == "input":
                            report[3] = report[3].replace(sha(b"new frame"), sha(b"other"))
                        elif field == "seed":
                            report[2] = f"seed {sha(b'other')} comparison=identical"
                        elif field == "count":
                            report[0] = "transitions=4000000001 limit=4000000000 output-capacity=4194304"
                        else:
                            report[4] = report[4].replace("functions=1", "functions=2")

                self.change = change
                with self.subTest(stage=stage, field=field), self.assertRaises(ValueError):
                    self.run_build()
                self.assertEqual(len(self.calls), stage)
                self.assertFalse(self.output.exists())
                self.assertEqual({p.name for p in self.root.iterdir()}, {"jdk", "seed.wbc", "old.json", "new.json"})
