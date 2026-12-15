"""Runs transitioned py_binary targets across packager x mode x entry matrix."""

import json
import os
import pathlib
import subprocess
import unittest


def _find_runfile(rloc: str) -> pathlib.Path:
    for env_key in ("RUNFILES_DIR", "TEST_SRCDIR"):
        base = os.environ.get(env_key)
        if base:
            p = pathlib.Path(base) / "_main" / rloc
            if p.exists():
                return p
    raise AssertionError(f"Could not locate runfile: {rloc}")


class MatrixBinaryTest(unittest.TestCase):
    def _run_binary(self, env_var: str, arg: str) -> dict:
        exe = _find_runfile(os.environ[env_var])
        env = dict(os.environ)
        # Clear inherited RUNFILES_DIR/TEST_SRCDIR so each child binary finds
        # its own .runfiles tree (otherwise it would read matrix_test's tree).
        env.pop("RUNFILES_DIR", None)
        env.pop("TEST_SRCDIR", None)
        env.pop("PEX", None)
        env.pop("PEX_PYTHON", None)
        env.pop("PEX_ROOT", None)
        env.pop("SHIV_ROOT", None)
        proc = subprocess.run(
            [str(exe), arg],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(
            proc.returncode,
            0,
            f"{env_var} ({exe}) failed (rc={proc.returncode}):\n"
            f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
        )
        return json.loads(proc.stdout.strip())

    def test_matrix(self):
        cases = [
            ("BIN_NONE_ADDON_MAIN", "none", "addon", "main"),
            ("BIN_NONE_REPLACE_MAIN", "none", "replace", "main"),
            ("BIN_PEX_ADDON_MAIN", "pex", "addon", "main"),
            ("BIN_PEX_REPLACE_MAIN", "pex", "replace", "main"),
            ("BIN_SHIV_ADDON_MAIN", "shiv", "addon", "main"),
            ("BIN_SHIV_REPLACE_MAIN", "shiv", "replace", "main"),
            ("BIN_PEX_ADDON_MODULE", "pex", "addon", "main_module"),
            ("BIN_PEX_REPLACE_MODULE", "pex", "replace", "main_module"),
            ("BIN_SHIV_ADDON_MODULE", "shiv", "addon", "main_module"),
            ("BIN_SHIV_REPLACE_MODULE", "shiv", "replace", "main_module"),
        ]
        for env_var, packager, mode, entry in cases:
            with self.subTest(case=env_var):
                info = self._run_binary(env_var, f"{packager}-{mode}-{entry}")
                self.assertEqual(info["entry"], entry)
                self.assertEqual(
                    info["greeting"],
                    f"hello, {packager}-{mode}-{entry}!",
                )
                self.assertEqual(info["packaging_version"], "26.4")
                self.assertTrue(info["version_gt"])
                self.assertEqual(info["python_version"], [3, 12])
                self.assertNotIn(
                    info["executable"],
                    ("/usr/bin/python", "/usr/bin/python3", "/usr/bin/python3.12"),
                )
                if mode == "replace" and packager == "pex":
                    self.assertTrue(info["in_pex"], f"Expected PEX: {info}")
                    self.assertFalse(info["in_shiv"])
                elif mode == "replace" and packager == "shiv":
                    self.assertTrue(info["in_shiv"], f"Expected shiv: {info}")
                    self.assertFalse(info["in_pex"])
                else:
                    self.assertFalse(info["in_pex"], f"Expected stock: {info}")
                    self.assertFalse(info["in_shiv"], f"Expected stock: {info}")


if __name__ == "__main__":
    unittest.main()
