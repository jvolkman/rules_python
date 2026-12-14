"""Tests for target interpreter_args and RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS."""

import json
import os
import subprocess
import unittest
from pathlib import Path


def _data_bin(env_var: str) -> Path:
    rel = os.environ[env_var]
    runfiles = os.environ.get("RUNFILES_DIR") or os.environ.get("TEST_SRCDIR")
    if runfiles:
        candidate = Path(runfiles) / "_main" / rel
        if candidate.exists():
            return candidate
    return Path(rel).resolve()


class InterpreterArgsTest(unittest.TestCase):
    def test_target_interpreter_args_applied(self):
        proc = subprocess.run(
            [str(_data_bin("BIN_DEMO_OPT"))],
            check=True,
            capture_output=True,
            text=True,
        )
        data = json.loads(proc.stdout)
        self.assertFalse(data["debug"])
        self.assertEqual(data["greeter"]["dist_version"], "26.4")

    def test_additional_interpreter_args_env_split_and_unset(self):
        env = dict(os.environ)
        env["RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS"] = " -O\t-B "
        proc = subprocess.run(
            [str(_data_bin("BIN_DEMO_NATIVE"))],
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )
        data = json.loads(proc.stdout)
        self.assertFalse(data["debug"])
        self.assertTrue(data["dont_write_bytecode"])
        self.assertIsNone(data["additional_args_env"])


if __name__ == "__main__":
    unittest.main()
