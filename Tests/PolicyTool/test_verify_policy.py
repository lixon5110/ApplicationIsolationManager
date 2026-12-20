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

    def test_misplaced_decisions_never_match(self):
        row = "'com.tencent.xinWeChat'='deny'"
        for input_text in ["computer_use=false\n[macos.bundle_ids]\n" + row,
                           "[computer_use]\nmacos=1\n[computer_use.bundle_ids]\n" + row,
                           "[computer_use.macos]\nbundle_ids=[]\n" + row]:
            self.check(ORDINARY, input_text, 1)

    def test_reject_malformed_computer_use_tables(self):
        for invalid in ["default_app_acess='deny'", "macos.bundle_id={}", "windows=true",
                        "macos.always_allowed_app_ids=[]", "windows.aumids.'Example!App'='bad'",
                        "windows.exes={}", "windows.exes=[false]", "windows.exe=[]",
                        "windows.exes=[{access='deny'}]",
                        "windows.exes=[{publisher_name='CN=X',product_name='A',access='allow',binary_name=9}]",
                        "windows.always_allowed_app_ids=['UNRELATED_TEST_SECRET', true]"]:
            self.check(ORDINARY, "computer_use." + invalid + "\n" + ORDINARY, 1)

    def test_shared_windows_rules_and_saved_approvals(self):
        windows = (
            "[computer_use.windows]\n"
            "always_allowed_app_ids=['UNRELATED_TEST_SECRET', 'Example_123456789abcd!App']\n"
            "aumids={'Example_123456789abcd!App'='allow'}\n"
            "[[computer_use.windows.exes]]\n"
            "publisher_name='CN=Example'\nproduct_name='Editor'\naccess='deny'\n"
        )
        self.check(ORDINARY, windows, 1)
        self.check(ORDINARY, windows + ORDINARY, 0)
        self.check(STRICT, STRICT + windows, 0)
        self.check(ORDINARY + windows, None, 1)

    def test_unexpected_strict_approvals(self):
        self.check(STRICT, STRICT + '"org.other.Test" = "allow"\n', 1)
        self.check(STRICT, STRICT.replace('default_app_access = "deny"', ""), 1)

    def test_corrupt_input_not_echoed(self):
        self.check(ORDINARY, 'key = "UNRELATED_TEST_SECRET\n', 2)
        self.check(ORDINARY, ORDINARY + ORDINARY, 2)
        for invalid in ["other = UNRELATED_TEST_SECRET", "other=[1, invalid]", "other=2024-02-31", r'other="\q"']:
            self.check(ORDINARY, invalid + "\n" + ORDINARY, 2)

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

    def test_nesting_limit_does_not_reject_quoted_text(self):
        self.check(ORDINARY, "note='" + "[" * 256 + "'\n" + ORDINARY, 0)
        self.check(ORDINARY, "x=" + "[" * 256 + "1" + "]" * 256 + "\n" + ORDINARY, 2)
        self.check(ORDINARY, ("x." * 256) + "x = 1\n" + ORDINARY, 2)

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
