"""Exercise failure ordering without running a multi-billion-step compiler per case."""

import hashlib
import json
import struct
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from reproduce import (artifact_sections, canonical, check, digest, example_frame, inventory, stage_arguments,
                       recovery_files, recovery_record, reproduce, stage_host, validate_examples,
                       validate_report, verify_host, workflow)


class ReproductionTest(unittest.TestCase):
    def run_stages(self, change=None, field=0):
        self.calls = []

        def run(builder, name, seed=None):
            self.calls.append((builder, name, seed))
            result = [b"artifact", b"input", b""]
            if name == change:
                result[field] += b"!"
            return tuple(result)

        self.accepted = False

        def examples():
            self.accepted = True

        reproduce(run, examples)

    def test_rebuilds_with_each_successive_seed(self):
        self.run_stages()
        self.assertTrue(self.accepted)
        self.assertEqual(self.calls, [
            ("ecj", "trusted", None),
            ("javac", "stage1", None),
            ("ecj", "diverse", "trusted"),
            ("javac", "stage2", "stage1"),
            ("javac", "stage3", "stage2"),
        ])

    def test_checks_bytes_inputs_and_diagnostics_before_candidate_execution(self):
        for stage in ("trusted", "stage1", "diverse"):
            for field in range(3):
                with self.subTest(stage=stage, field=field), self.assertRaises(ValueError):
                    self.run_stages(stage, field)
                self.assertNotIn("stage1", [seed for _, _, seed in self.calls])
                self.assertFalse(self.accepted)

    def test_rejects_an_ordinary_mismatch_before_recovery(self):
        with self.assertRaises(ValueError):
            self.run_stages("stage2")
        self.assertEqual(self.calls[-1][1], "stage2")
        self.assertFalse(self.accepted)

        with self.assertRaises(ValueError):
            self.run_stages("stage3")
        self.assertFalse(self.accepted)

    def test_inventories_use_logical_names_and_do_not_depend_on_file_order(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            first = root / "a"
            second = root / "b"
            first.write_bytes(b"one")
            second.write_bytes(b"two")
            record = root / "files.json"
            identity = inventory(root, [second, first], record)
            self.assertEqual(identity, digest(record))
            self.assertEqual(json.loads(record.read_bytes()), {"a": digest(first), "b": digest(second)})
            self.assertEqual(identity, inventory(root, [first, second], record))
            second.write_bytes(b"three")
            self.assertNotEqual(identity, inventory(root, [first, second], record))
            with self.assertRaisesRegex(ValueError, "empty input"):
                inventory(root, [], record)

    def test_rejects_wrong_seed_and_host_execution_reports(self):
        seed = "1" * 64
        artifact = "2" * 64
        report = ["transitions=17 limit=4000000000 output-capacity=4194304",
                  "headers tool=25 core=12 output-capacity=14848",
                  f"seed {seed} comparison=identical",
                  f"input {seed} layout=packed options={seed} limits={seed}",
                  f"compiler {artifact} bytes=32 functions=1 archive={seed} lock={seed}"]
        validate_report(report, seed, artifact, 32)
        validate_report(report[-2:], None, artifact, 32)

        validate_report([report[3], report[4].replace("functions=1", "functions=4096")], None, artifact, 32)
        for size in (0, 4_194_304, 4_194_305):
            output = [report[3], report[4].replace("bytes=32", f"bytes={size}")]
            if size == 4_194_304:
                validate_report(output, None, artifact, size)
            else:
                with self.assertRaises(ValueError):
                    validate_report(output, None, artifact, size)

        for index, bad in [(4, report[4].replace("functions=1", "functions=4097")),
                           (0, "transitions=0"), (0, report[0].replace("17", "4000000001")),
                           (0, report[0].replace("4194304", "32")), (1, report[1].replace("25", "0")),
                           (1, report[1].replace("12", "4000000001")), (1, report[1].replace("14848", "1")),
                           (2, report[2].replace(seed, artifact)), (2, report[2].replace("identical", "different")),
                           (3, "input "), (4, report[4].replace("bytes=32", "bytes=31"))]:
            changed = report.copy()
            changed[index] = bad
            with self.subTest(line=bad), self.assertRaises(ValueError):
                validate_report(changed, seed, artifact, 32)

    def test_excludes_stage_zero_and_the_runtime_from_the_recovery_host(self):
        with TemporaryDirectory() as directory:
            source = Path(directory)
            for module in ("core", "package", "runtime", "stage0", "tools"):
                folder = source / "bootstrap" / module / "src/main/java"
                folder.mkdir(parents=True)
                (folder / (module + ".java")).touch()
            files = {path.name for path in recovery_files(source)}
            self.assertEqual(files, {"core.java", "package.java", "BootstrapCompilerCommand.java",
                                     "BootstrapCompilerPolicy.java", "BootstrapHeaders.java",
                                     "BootstrapModuleSources.java", "PackageFiles.java",
                                     "PhysicalEvidenceFile.java", "TargetSourceSet.java"})

            classes = source / "classes"
            base = classes / "com/typeobject/wheeler"
            for name in ("tools/BootstrapCompilerCommand", "tools/BootstrapCompilerCommand$Inputs",
                         "core/vm/VirtualMachine", "packageformat/PackageArchive"):
                path = base / (name + ".class")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            verify_host(classes)
            for name in ("compiler/WheelerCompiler", "tools/BootstrapStageZero", "runtime/Target"):
                path = base / (name + ".class")
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
                with self.assertRaises(ValueError):
                    verify_host(classes)
                path.unlink()

    def test_only_compiles_the_host_sources_that_matched_the_pinned_inventory(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            files = recovery_files(root)
            for path in files:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(path.name)
            expected = inventory(root, files, root / "inventory.json")
            work = root / "private"
            work.mkdir()
            staged = stage_host(root, work, expected)
            self.assertEqual([p.name for p in files], [p.name for p in staged])
            files[0].write_text("changed after staging")
            self.assertEqual(staged[0].read_text(), files[0].name)

            other = root / "retry"
            other.mkdir()
            with self.assertRaisesRegex(ValueError, "recovery source"):
                stage_host(root, other, expected)
            files[0].unlink()
            files[0].symlink_to(staged[0])
            with self.assertRaisesRegex(ValueError, "physical file"):
                stage_host(root, other, expected)

    def test_recovery_requires_an_independent_pin_and_a_complete_fixed_point(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "fixed-point.json"
            seed, frame, lock = [c * 64 for c in "123"]
            report = ["transitions=17 limit=4000000000 output-capacity=4194304",
                      "headers tool=25 core=12 output-capacity=14848",
                      f"seed {seed} comparison=identical",
                      f"input {frame} layout=packed options={seed} limits={seed}",
                      f"compiler {seed} bytes=32 functions=1 archive={seed} lock={lock}"]
            names = ("trusted", "stage1", "diverse", "stage2", "stage3")
            runs = [{"name": name, "sha256": seed, "bytes": 32, "diagnostics": "",
                     "seed": parent, "parent": seed if parent else None,
                     "builder": "ecj" if index in (0, 2) else "javac",
                     "report": report if parent else report[-2:]}
                    for index, (name, parent) in enumerate(zip(names, (None, None, *names[:2], "stage2")))]
            for run in runs:
                args = stage_arguments(run["name"], run["seed"], (seed, frame, lock))
                run.update(cwd=run["builder"] + "/source", command=["$JDK/bin/java", *args])

            builder = {name: {"recovery-source": lock} for name in ("ecj", "javac")}
            script = digest(Path(__file__).with_name("reproduce.py"))
            record = {"schema": 1, "runs": runs, "builder": builder, "script": script,
                      "environment": {"LC_ALL": "C", "TZ": "UTC"}}
            path.write_bytes(canonical(record))
            self.assertEqual(recovery_record(path, digest(path)), ((seed, frame, lock), report, lock))
            with self.assertRaises(ValueError):
                recovery_record(path, frame)
            for bad in ({"script": seed}, {"schema": True}, {"environment": {"TZ": "UTC"}},
                        {"builder": {name: {"recovery-source": ""} for name in builder}},
                        {"builder": {**builder, "javac": {"recovery-source": seed}}}):
                path.write_bytes(canonical({**record, **bad}))
                with self.assertRaises(ValueError):
                    recovery_record(path, digest(path))

            for field, value in [("name", "trusted"), ("seed", "stage1"), ("sha256", frame),
                                 ("diagnostics", "warning"), ("parent", lock), ("bytes", 31), ("bytes", 32.0),
                                 ("report", [report[0].replace("17", "18"), *report[1:]])]:
                bad = [*runs[:-1], {**runs[-1], field: value}]
                path.write_bytes(canonical({**record, "runs": bad}))
                with self.subTest(field=field), self.assertRaises(ValueError):
                    recovery_record(path, digest(path))

            for data in (canonical(record) + b"\n", canonical({**record, "runs": runs[:4]})):
                path.write_bytes(data)
                with self.assertRaises(ValueError):
                    recovery_record(path, digest(path))

    def test_checks_the_host_compiler_before_creating_outputs(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            jar = root / "ecj.jar"
            jar.write_bytes(b"not the pinned ECJ")
            with self.assertRaisesRegex(ValueError, "checksum"):
                check(root / "output", jar, root, root)
            self.assertFalse((root / "output").exists())


class ExampleReportTest(unittest.TestCase):
    @staticmethod
    def artifact(kind, edges=(0, 3, 8)):
        # Only the directory and execution facts enter the report check.
        # The Java tests exercise complete programs through the verifier.
        code = ("CLASSICAL", "QUANTUM", "HYBRID").index(kind)
        parts = [struct.pack("<IIIIQ", 0, 0, 4_000_000, code, 4_000_000)] + [bytes(8)] * 5
        parts[4] = struct.pack("<II", 1, 0)
        if code:
            parts.append(struct.pack("<I", len(edges)) + b"".join(
                struct.pack("<QQQQ", op, 0, 0, 0) for op in edges))
            parts.append(struct.pack("<IIIII", 1, 0, 0, 1, 0))

        start = 40 + 32 * len(parts)
        directory = bytearray()
        payload = bytearray()
        for index, part in enumerate(parts, 1):
            directory.extend(struct.pack("<IIQQII", index, 1, start + len(payload), len(part), 8, 0))
            payload.extend(part + bytes(-len(part) % 8))
        header = struct.pack("<8sIIQIIQ", b"WHEELBC\0", 1, 0, start + len(payload), len(parts), 32, 40)
        return header + directory + payload

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "stage2"
        self.output.mkdir()
        (self.root / "stage0").mkdir()
        (self.root / "inputs").mkdir()
        self.seed = "1" * 64
        self.sources = {"test.w": hashlib.sha256(b"text").hexdigest(),
                        "wheeler-examples/wheeler.package.lock.yaml": "2" * 64,
                        "wheeler-examples/wheeler.package.yaml": "3" * 64}
        self.report = [f"examples {'4' * 64} {'2' * 64} {'3' * 64} 52 {self.seed} 4000000000 4194304"]
        artifacts = []
        for index in range(52):
            name = f"test{index:02}"
            frame = self.root / "inputs" / (name + ".frame")
            frame.write_bytes(struct.pack("<iBBI", -2, 1, 0, 4) + b"text")
            reference = self.root / "stage0" / (name + ".wbc")
            kind = "CLASSICAL" if index < 35 else "QUANTUM" if index < 49 else "HYBRID"
            data = self.artifact(kind)
            reference.write_bytes(data)
            (self.output / reference.name).write_bytes(data)
            artifacts.append({"path": reference.name, "sha256": digest(reference), "bytes": len(data)})
            details = "100 2 2 none - -"
            if kind != "CLASSICAL":
                details = f"100 3 0 wheeler-state-vector discarded 1 a=-1,sample=1 {'5' * 64}"
            self.report.append(f"{name} {kind} {digest(frame)} {digest(reference)} {details}")

        fields = ["wheeler.artifact-set/1"]
        for item in artifacts:
            fields.extend((item["path"], item["sha256"], str(item["bytes"])))
        preimage = b"".join(len(f).to_bytes(4, "little") + f.encode() for f in fields)
        identity = hashlib.sha256(preimage).hexdigest()
        self.report.append(f"manifested 52 artifacts ({identity})")
        self.manifest = self.output / "wheeler.artifact-set.json"
        self.manifest.write_bytes(canonical({"profile": "wheeler.artifact-set/1",
                                             "identity": identity, "artifacts": artifacts}))

    def validate(self, report, diagnostics=b""):
        return validate_examples(self.output, report, diagnostics, self.seed, self.sources)

    def test_checks_targets_execution_and_diagnostics_even_when_all_stages_agree(self):
        common, stage = self.validate(self.report)
        self.assertEqual(len(stage["transitions"]), 52)
        workflow = common["targets"]["test35"]["execution"]
        self.assertEqual(workflow["globals"], {"a": -1, "sample": 1})
        self.assertEqual(workflow["measurements"], [1])
        self.assertEqual(workflow["submissions"], ["5" * 64])
        with self.assertRaises(ValueError):
            self.validate(self.report, b"diagnostic")
        with self.assertRaises(ValueError):
            self.validate(self.report[:-2] + self.report[-1:])
        for index, old, new in [(0, self.seed, "6" * 64), (0, " 52 ", " 51 "),
                                (0, "4194304", "4194305"), (1, "test00", "test01"),
                                (1, "100 2 2", "0 2 2"), (1, "100 2 2", "4000000001 2 2"),
                                (1, "100 2 2", "100 2 1"), (1, "CLASSICAL", "HYBRID"),
                                (1, "none - -", "binary - -"), (36, "100 3 0", "0 3 0"),
                                (36, "100 3 0", "100 3 1"), (36, "100 3 0", "100 4000001 0"),
                                (36, "100 3 0", "100 4 0"), (36, "discarded 1", "discarded 2"),
                                (36, "wheeler-state-vector", "wheeler-dynamic-state-vector"),
                                (36, "discarded", "committed"), (36, "discarded 1", "discarded -1"),
                                (36, "discarded 1", "discarded 1,1"), (36, "a=-1", "a=-0"),
                                (36, "a=-1", "sample=-1"), (36, "a=-1", "z=-1"),
                                (36, "a=-1", "a=9223372036854775808"), (36, "5" * 64, "5" * 63),
                                (36, self.report[36].split(" 100 ")[1], "deferred"), (-1, "52", "35")]:
            changed = self.report.copy()
            changed[index] = changed[index].replace(old, new, 1)
            with self.subTest(change=new), self.assertRaises(ValueError):
                self.validate(changed)

    def test_checks_the_second_job_and_transaction_outcome(self):
        first, second = "a" * 64, "b" * 64
        details = f"12 0 wheeler-state-vector committed 0,1 accepted=1,bestCost=1,sample=1 {first},{second}"
        data = self.artifact("HYBRID", (0, 3, 6, 0, 1, 3, 6, 4, 6, 6, 7, 8))
        sections = artifact_sections(data, "HYBRID")
        record = workflow("quantumoptimizer", details, sections)
        self.assertEqual(record["measurements"], [0, 1])
        self.assertEqual(record["submissions"], [first, second])
        for bad in (details.replace(second, first), details.replace("," + second, ""),
                    details.replace("committed", "discarded"), details.replace("0,1", "0,4611686018427387904")):
            with self.subTest(row=bad), self.assertRaises(ValueError):
                workflow("quantumoptimizer", bad, sections)

    def test_rejects_inconsistent_example_sections(self):
        data = self.artifact("QUANTUM")
        with self.assertRaises(ValueError):
            artifact_sections(data, "HYBRID")
        for bad in (data[:32], data[:-1], data[:72] + data[40:72] + data[104:]):
            with self.assertRaises(ValueError):
                artifact_sections(bad, "QUANTUM")

        sections = artifact_sections(data, "QUANTUM")
        row = f"3 0 wheeler-state-vector discarded 1 sample=1 {'5' * 64}"
        for key, offset, value in [(7, 0, 4), (7, 44, 1), (8, 0, 2), (8, 12, 0), (8, 12, 63)]:
            changed = bytearray(sections[key])
            struct.pack_into("<I", changed, offset, value)
            with self.subTest(key=key, offset=offset, value=value), self.assertRaises(ValueError):
                workflow("example", row, {**sections, key: changed})

    def test_checks_the_original_windows_before_accepting_a_matching_frame_hash(self):
        source = b" " * 32768
        frame = struct.pack("<iBB8I", -2, 8, 7, *([len(source)] * 8)) + source * 8
        originals = {hashlib.sha256(source).hexdigest()}
        self.assertEqual(example_frame(frame, originals)["root"], 7)
        for invalid in [b"", frame[:8], frame[1:], frame + b"!", frame[:-1], frame[:-1] + b"!",
                        frame[:5] + b"\x08" + frame[6:], frame[:6] + b"\x01" + frame[7:]]:
            with self.assertRaises(ValueError):
                example_frame(invalid, originals)

    def test_rehashes_original_frames_references_and_stage_outputs(self):
        for path in (self.root / "inputs/test00.frame", self.root / "stage0/test00.wbc",
                     self.output / "test00.wbc", self.output / "test35.wbc",
                     self.output / "test51.wbc", self.manifest):
            original = path.read_bytes()
            path.write_bytes(original + b"!")
            with self.subTest(path=path), self.assertRaises(ValueError):
                self.validate(self.report)
            path.write_bytes(original)

        (self.output / "unexpected.wbc").write_bytes(b"WBC")
        with self.assertRaises(ValueError):
            self.validate(self.report)


if __name__ == "__main__":
    unittest.main()
