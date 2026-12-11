"""Tests standalone OutputGroupInfo['packaged_app'] artifacts and reproducibility."""

import hashlib
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest


def _find_runfile(rloc: str) -> pathlib.Path:
    for env_key in ("RUNFILES_DIR", "TEST_SRCDIR"):
        base = os.environ.get(env_key)
        if base:
            p = pathlib.Path(base) / "_main" / rloc
            if p.exists():
                return p
    raise AssertionError(f"Could not locate runfile: {rloc}")


def _sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class StandaloneAddonTest(unittest.TestCase):
    def _run_standalone(self, artifact: pathlib.Path, packager: str, arg: str) -> dict:
        # Resolve past this test's own .venv symlink so the standalone artifact
        # runs with the raw hermetic runtime interpreter and cannot inherit
        # this test's venv site-packages.
        hermetic_python = os.path.realpath(sys.executable)
        with tempfile.TemporaryDirectory(prefix="standalone_pkg_") as tmpdir:
            # Leave PEX_ROOT and SHIV_ROOT unset, as a user running the
            # archive directly would. HOME keeps their default caches
            # (~/.cache/pex and ~/.shiv) inside the temp dir.
            env = {
                "HOME": tmpdir,
                "PATH": "/usr/bin:/bin",
                "TMPDIR": tmpdir,
                "PEX_PYTHON": hermetic_python,
            }
            proc = subprocess.run(
                [hermetic_python, "-I", str(artifact.resolve()), arg],
                cwd=tmpdir,
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(
                proc.returncode,
                0,
                f"Standalone {packager} ({artifact}) failed "
                f"(rc={proc.returncode}):\n"
                f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
            )
            return json.loads(proc.stdout.strip())

    def test_addon_artifacts_run_standalone(self):
        cases = [
            ("PKG_PEX_ADDON_MAIN", "pex", "main", ".pex"),
            ("PKG_SHIV_ADDON_MAIN", "shiv", "main", ".pyz"),
            ("PKG_PEX_ADDON_MODULE", "pex", "main_module", ".pex"),
            ("PKG_SHIV_ADDON_MODULE", "shiv", "main_module", ".pyz"),
        ]
        for env_var, packager, entry, suffix in cases:
            with self.subTest(case=env_var):
                artifact = _find_runfile(os.environ[env_var])
                self.assertEqual(artifact.suffix, suffix)
                info = self._run_standalone(artifact, packager, f"solo-{packager}")
                self.assertEqual(info["entry"], entry)
                self.assertEqual(info["greeting"], f"hello, solo-{packager}!")
                self.assertEqual(info["packaging_version"], "26.4")
                self.assertTrue(info["version_gt"])
                self.assertEqual(info["python_version"], [3, 12])
                if packager == "pex":
                    self.assertTrue(info["in_pex"], f"Expected PEX: {info}")
                else:
                    self.assertTrue(info["in_shiv"], f"Expected shiv: {info}")

    def test_reproducibility_between_addon_and_replace(self):
        pairs = [
            ("PKG_PEX_ADDON_MAIN", "PKG_PEX_REPLACE_MAIN"),
            ("PKG_SHIV_ADDON_MAIN", "PKG_SHIV_REPLACE_MAIN"),
            ("PKG_PEX_ADDON_MODULE", "PKG_PEX_REPLACE_MODULE"),
            ("PKG_SHIV_ADDON_MODULE", "PKG_SHIV_REPLACE_MODULE"),
        ]
        for addon_var, replace_var in pairs:
            with self.subTest(pair=(addon_var, replace_var)):
                p_addon = _find_runfile(os.environ[addon_var])
                p_replace = _find_runfile(os.environ[replace_var])
                self.assertEqual(_sha256(p_addon), _sha256(p_replace))


if __name__ == "__main__":
    unittest.main()
