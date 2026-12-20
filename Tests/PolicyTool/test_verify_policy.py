import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ORDINARY = (ROOT / "Examples/wechat.toml").read_text()
STRICT = (ROOT / "Examples/canaries.toml").read_text()


class PolicyFileTest(unittest.TestCase):
    def check(self, text, config, status):
        with tempfile.TemporaryDirectory() as tmp:
            fragment, candidate = Path(tmp) / "sample.toml", Path(tmp) / "config.toml"
            fragment.write_text(text)
            command = [sys.executable, ROOT / "Scripts/verify_policy.py", fragment]
            if config is not None:
                candidate.write_text(config)
                command += ["--config", candidate]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, status, result.stdout + result.stderr)
            self.assertNotIn("UNRELATED_TEST_SECRET", result.stdout + result.stderr)
            self.assertEqual(fragment.read_text(), text)
            if config is not None:
                self.assertEqual(candidate.read_text(), config)

    def test_valid_fragments(self):
        for sample in [ORDINARY, STRICT]:
            self.check(sample, None, 0)

    def test_unrelated_values_preserved(self):
        self.check(ORDINARY, 'other_key = "UNRELATED_TEST_SECRET"\n' + ORDINARY, 0)
        self.check(STRICT, STRICT + '"org.other.Test" = "deny"\n', 0)

    def test_no_implicit_blocking_in_ordinary_mode(self):
        self.check(ORDINARY, '[computer_use]\ndefault_app_access = "deny"\n' + ORDINARY, 1)

    def test_exact_deny_required(self):
        for config in ["", "[computer_use]", '[computer_use]\nmacos = false',
                       ORDINARY.replace("deny", "allow"), ORDINARY.lower(),
                       ORDINARY.replace('"com.tencent.xinWeChat"', 'com.tencent.xinWeChat')]:
            self.check(ORDINARY, config, 1)

    def test_case_duplicate_and_bad_value(self):
        self.check(ORDINARY, ORDINARY + '"COM.TENCENT.XINWECHAT" = "allow"\n', 1)
        self.check(ORDINARY, ORDINARY + '"com.foo" = true\n', 1)

    def test_unexpected_strict_approvals(self):
        self.check(STRICT, STRICT + '"org.other.Test" = "allow"\n', 1)
        self.check(STRICT, STRICT.replace('default_app_access = "deny"', ""), 1)

    def test_corrupt_input_not_echoed(self):
        self.check(ORDINARY, 'key = "UNRELATED_TEST_SECRET\n', 2)
        self.check(ORDINARY, ORDINARY + ORDINARY, 2)

    def test_no_unrelated_sections_in_fragment(self):
        for text in [ORDINARY + "[agents]\n", ORDINARY.replace("deny", "allow"),
                     STRICT.replace("allow", "deny")]:
            self.check(text, None, 1)

    def test_size_limits_and_invalid_encoding(self):
        large = ORDINARY + "#" + "x" * 1_048_576
        self.check(large, None, 2)
        self.check(ORDINARY, large, 2)
        size = len(ORDINARY.encode("utf-8"))
        self.check(ORDINARY, ORDINARY + " " * (1_048_576 - size), 0)

    def test_unsafe_paths_and_corrupt_input_never_leak(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            fragment = root / "sample.toml"
            fragment.write_text(ORDINARY)
            link = root / "linked.toml"
            link.symlink_to(fragment)
            pipe = root / "pipe.toml"
            os.mkfifo(pipe)
            invalid = root / "UNRELATED_TEST_SECRET.toml"
            invalid.write_bytes(b'\xffUNRELATED_TEST_SECRET')
            for candidate in [root, pipe, link, invalid]:
                command = [sys.executable, ROOT / "Scripts/verify_policy.py", fragment, "--config", candidate]
                result = subprocess.run(command, capture_output=True, text=True, check=False, timeout=5)
                self.assertEqual(result.returncode, 2)
                self.assertNotIn("UNRELATED_TEST_SECRET", result.stdout + result.stderr)
                self.assertNotIn(str(root), result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
