"""Unit test verifying assemble_site.py fails loudly on file collisions."""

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


class AssembleSiteCollisionTest(unittest.TestCase):
    def test_collision_fails_loudly(self):
        script = _find_runfile(os.environ["ASSEMBLE_SCRIPT"])
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = pathlib.Path(tmpdir)
            f1 = tmp / "a" / "dup.py"
            f2 = tmp / "b" / "dup.py"
            f1.parent.mkdir()
            f2.parent.mkdir()
            f1.write_text("X = 1\n", encoding="utf-8")
            f2.write_text("X = 2\n", encoding="utf-8")

            manifest = {
                "import_roots": ["_main/a", "_main/b"],
                "import_runfiles": [
                    {
                        "exec_path": str(f1),
                        "is_dir": False,
                        "rf_path": "_main/a/dup.py",
                    },
                    {
                        "exec_path": str(f2),
                        "is_dir": False,
                        "rf_path": "_main/b/dup.py",
                    },
                ],
                "shiv_entry": None,
                "source_files": [],
                "venv_entries": [],
                "workspace_name": "_main",
            }
            manifest_path = tmp / "manifest.json"
            manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
            out_dir = tmp / "out"

            proc = subprocess.run(
                [sys.executable, str(script), str(manifest_path), str(out_dir)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("file collision at 'dup.py'", proc.stderr)


if __name__ == "__main__":
    unittest.main()
