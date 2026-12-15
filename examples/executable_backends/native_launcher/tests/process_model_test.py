"""Tests for native binary format, runfiles discovery, process model, and signals."""

import json
import os
import signal
import subprocess
import sys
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


class ProcessModelTest(unittest.TestCase):
    def test_binary_format_native_vs_stock(self):
        native_path = _data_bin("BIN_DEMO_NATIVE")
        stock_path = _data_bin("BIN_DEMO_STOCK")

        native_bytes = native_path.read_bytes()
        stock_bytes = stock_path.read_bytes()

        if sys.platform.startswith("linux"):
            self.assertTrue(native_bytes.startswith(b"\x7fELF"))
        self.assertTrue(native_bytes.endswith(b"RPEXCFG1"))
        self.assertTrue(stock_bytes.startswith(b"#!"))

    def test_direct_execv_and_runfiles_without_env(self):
        native_path = _data_bin("BIN_DEMO_NATIVE")
        env = dict(os.environ)
        for key in (
            "RUNFILES_DIR",
            "RUNFILES_MANIFEST_FILE",
            "TEST_SRCDIR",
            "PYTHONSAFEPATH",
        ):
            env.pop(key, None)

        proc = subprocess.run(
            [str(native_path), "--hello", "world"],
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )
        data = json.loads(proc.stdout)
        self.assertEqual(data["argv"], ["--hello", "world"])
        self.assertEqual(data["greeter"]["dist_version"], "26.4")
        self.assertEqual(data["ppid"], os.getpid())
        self.assertEqual(data["python_safe_path"], "1")
        self.assertTrue(data["runfiles_dir"])
        if data["proc_exe"] is not None:
            self.assertIn("python", os.path.basename(data["proc_exe"]).lower())

    def test_ignores_invalid_leaked_runfiles_dir(self):
        native_path = _data_bin("BIN_DEMO_NATIVE")
        env = dict(os.environ)
        env["RUNFILES_DIR"] = "/nonexistent/leaked/runfiles"
        env.pop("RUNFILES_MANIFEST_FILE", None)
        env["RULES_PYTHON_TESTING_TELL_RUNFILES_ROOT"] = "1"

        proc = subprocess.run(
            [str(native_path)],
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )
        data = json.loads(proc.stdout)
        self.assertNotEqual(data["runfiles_dir"], "/nonexistent/leaked/runfiles")
        self.assertEqual(data["testing_runfiles_root"], data["runfiles_dir"])

    def test_preserves_empty_python_safe_path_opt_out(self):
        native_path = _data_bin("BIN_DEMO_NATIVE")
        env = dict(os.environ)
        env["PYTHONSAFEPATH"] = ""

        proc = subprocess.run(
            [str(native_path)],
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )
        data = json.loads(proc.stdout)
        self.assertEqual(data["python_safe_path"], "")

    def _assert_direct_sigterm(self, bin_path: Path):
        env = dict(os.environ)
        env.pop("RUNFILES_DIR", None)
        env.pop("RUNFILES_MANIFEST_FILE", None)

        proc = subprocess.Popen(
            [str(bin_path)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        try:
            assert proc.stdout is not None
            ready = proc.stdout.readline().strip()
            self.assertEqual(ready, "READY")

            if sys.platform.startswith("linux"):
                proc_exe = os.path.realpath(f"/proc/{proc.pid}/exe")
                self.assertIn(
                    "python",
                    os.path.basename(proc_exe).lower(),
                    f"expected Python exec'd directly, got {proc_exe}",
                )

            proc.send_signal(signal.SIGTERM)
            rest, stderr = proc.communicate(timeout=5)
            self.assertEqual(
                proc.returncode,
                42,
                f"expected signal handler exit 42, got {proc.returncode}; "
                f"stdout={rest!r} stderr={stderr!r}",
            )
            self.assertIn(f"CAUGHT_SIGNAL={int(signal.SIGTERM)}", rest)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()

    def test_sigterm_reaches_python_directly_build_time_venv(self):
        self._assert_direct_sigterm(_data_bin("BIN_SIGTERM_NATIVE"))

    def test_sigterm_reaches_python_directly_recreate_venv(self):
        self._assert_direct_sigterm(_data_bin("BIN_SIGTERM_RECREATE"))


if __name__ == "__main__":
    unittest.main()
