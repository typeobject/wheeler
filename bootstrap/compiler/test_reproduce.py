"""Exercise failure ordering without running a multi-billion-step compiler per case."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from reproduce import check, digest, inventory, reproduce, validate_report


class ReproductionTest(unittest.TestCase):
    def run_stages(self, change=None, field=0):
        self.calls = []

        def run(builder, name, seed=None):
            self.calls.append((builder, name, seed))
            result = [b"artifact", b"input", b""]
            if name == change:
                result[field] += b"!"
            return tuple(result)

        reproduce(run)

    def test_rebuilds_with_each_successive_seed(self):
        self.run_stages()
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

    def test_rejects_an_ordinary_mismatch_before_recovery(self):
        with self.assertRaises(ValueError):
            self.run_stages("stage2")
        self.assertEqual(self.calls[-1][1], "stage2")

        with self.assertRaises(ValueError):
            self.run_stages("stage3")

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
                  f"seed {seed} comparison=identical",
                  f"input {seed} layout=packed options={seed} limits={seed}",
                  f"compiler {artifact} bytes=32 functions=1 archive={seed} lock={seed}"]
        validate_report(report, seed, artifact, 32)
        validate_report(report[-2:], None, artifact, 32)

        for index, bad in [(0, "transitions=0"), (0, report[0].replace("17", "4000000001")),
                           (0, report[0].replace("4194304", "32")), (1, report[1].replace(seed, artifact)),
                           (1, report[1].replace("identical", "different")), (2, "input "),
                           (3, report[3].replace("bytes=32", "bytes=31"))]:
            changed = report.copy()
            changed[index] = bad
            with self.subTest(line=bad), self.assertRaises(ValueError):
                validate_report(changed, seed, artifact, 32)

    def test_checks_the_host_compiler_before_creating_outputs(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            jar = root / "ecj.jar"
            jar.write_bytes(b"not the pinned ECJ")
            with self.assertRaisesRegex(ValueError, "checksum"):
                check(root / "output", jar, root, root)
            self.assertFalse((root / "output").exists())


if __name__ == "__main__":
    unittest.main()
