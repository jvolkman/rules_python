"""Tests for runtime venv materialization (--venvs_use_declare_symlink=no)."""

import importlib.metadata
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from app import greeter


def _data_bin(env_var: str) -> Path:
    rel = os.environ[env_var]
    runfiles = os.environ.get("RUNFILES_DIR") or os.environ.get("TEST_SRCDIR")
    if runfiles:
        candidate = Path(runfiles) / "_main" / rel
        if candidate.exists():
            return candidate
    return Path(rel).resolve()


class RecreateVenvTest(unittest.TestCase):
    def test_self_running_in_recreated_venv(self):
        self.assertEqual(greeter.package_info()["dist_version"], "26.4")
        self.assertEqual(importlib.metadata.version("packaging"), "26.4")
        self.assertNotEqual(sys.prefix, sys.base_prefix)
        if sys.platform.startswith("linux"):
            self.assertTrue(
                sys.prefix.endswith(".venv"),
                f"expected Linux tmpfs mount at real .venv, got {sys.prefix}",
            )

    def test_tmpfs_mode_execs_directly_and_leaves_no_disk_artifacts(self):
        if not sys.platform.startswith("linux"):
            self.skipTest("private tmpfs mount is Linux-only")

        bin_path = _data_bin("BIN_DEMO_RECREATE")
        with tempfile.TemporaryDirectory() as isolated_tmp:
            env = dict(os.environ)
            env.pop("RUNFILES_DIR", None)
            env.pop("RUNFILES_MANIFEST_FILE", None)
            env["TEST_TMPDIR"] = isolated_tmp
            env["TMPDIR"] = isolated_tmp
            env["RULES_PYTHON_VENV_MOUNT"] = "always"

            proc = subprocess.run(
                [str(bin_path)],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            data = json.loads(proc.stdout)
            self.assertEqual(data["greeter"]["dist_version"], "26.4")
            self.assertEqual(data["ppid"], os.getpid())
            self.assertTrue(data["sys_prefix"].endswith(".venv"))
            self.assertEqual(os.listdir(isolated_tmp), [])

            # Because the tmpfs lives only inside the child's mount namespace,
            # the host `<venv_root>/bin/python*` symlink does not exist on disk
            # after the child exits.
            host_bin_dir = Path(data["sys_prefix"]) / "bin"
            self.assertFalse(
                host_bin_dir.exists() and any(host_bin_dir.iterdir()),
                f"unexpected host files under {host_bin_dir}",
            )

    def test_disk_fallback_cleans_up_temp_dir(self):
        bin_path = _data_bin("BIN_DEMO_RECREATE")
        with tempfile.TemporaryDirectory() as isolated_tmp:
            env = dict(os.environ)
            env.pop("RUNFILES_DIR", None)
            env.pop("RUNFILES_MANIFEST_FILE", None)
            env.pop("RULES_PYTHON_EXTRACT_ROOT", None)
            env["TEST_TMPDIR"] = isolated_tmp
            env["TMPDIR"] = isolated_tmp
            env["RULES_PYTHON_VENV_MOUNT"] = "never"

            proc = subprocess.run(
                [str(bin_path)],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            data = json.loads(proc.stdout)
            self.assertEqual(data["greeter"]["dist_version"], "26.4")
            self.assertTrue(data["sys_prefix"].startswith(isolated_tmp))
            # Parent launcher cleaned up its temporary venv directory on exit.
            self.assertEqual(os.listdir(isolated_tmp), [])

    def test_extract_root_reusable_and_idempotent(self):
        bin_path = _data_bin("BIN_DEMO_RECREATE")
        with tempfile.TemporaryDirectory() as tmp:
            extract_root = os.path.join(tmp, "reused_venv")
            env = dict(os.environ)
            env.pop("RUNFILES_DIR", None)
            env.pop("RUNFILES_MANIFEST_FILE", None)
            env.pop("RULES_PYTHON_VENV_MOUNT", None)
            env["RULES_PYTHON_EXTRACT_ROOT"] = extract_root

            for _ in range(2):
                proc = subprocess.run(
                    [str(bin_path)],
                    check=True,
                    capture_output=True,
                    text=True,
                    env=env,
                )
                data = json.loads(proc.stdout)
                self.assertEqual(data["greeter"]["dist_version"], "26.4")
                self.assertEqual(data["ppid"], os.getpid())
                self.assertEqual(
                    os.path.realpath(data["sys_prefix"]),
                    os.path.realpath(extract_root),
                )


if __name__ == "__main__":
    unittest.main()
