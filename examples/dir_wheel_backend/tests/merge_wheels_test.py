"""Unit tests for backend/merge_wheels.py collision and reserved-name checks."""

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path


def _load_merge_module():
    rel = os.environ["MERGE_SCRIPT"]
    runfiles = os.environ.get("RUNFILES_DIR") or os.environ.get("TEST_SRCDIR")
    if runfiles:
        path = Path(runfiles) / "_main" / rel
    else:
        path = Path(rel).resolve()
    spec = importlib.util.spec_from_file_location("merge_wheels", path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _write_wheel(root: Path, name: str, files: dict[str, str]) -> str:
    wheel_dir = root / name
    site = wheel_dir / "site-packages"
    for rel, content in files.items():
        dst = site / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_text(content, encoding="utf-8")
    return str(wheel_dir)


class MergeWheelsTest(unittest.TestCase):
    def test_identical_files_deduplicate_cleanly(self):
        mod = _load_merge_module()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            w1 = _write_wheel(root, "w1", {"pkg/__init__.py": "", "pkg/a.py": "A=1\n"})
            w2 = _write_wheel(root, "w2", {"pkg/__init__.py": "", "pkg/b.py": "B=2\n"})
            out = root / "out"
            mod.merge_wheels(
                [
                    {"dir": w1, "package": "pkg-a", "version": "1.0"},
                    {"dir": w2, "package": "pkg-b", "version": "1.0"},
                ],
                str(out),
            )
            self.assertTrue((out / "pkg" / "a.py").exists())
            self.assertTrue((out / "pkg" / "b.py").exists())

    def test_conflicting_files_fail_loudly(self):
        mod = _load_merge_module()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            w1 = _write_wheel(root, "w1", {"pkg/mod.py": "X = 1\n"})
            w2 = _write_wheel(root, "w2", {"pkg/mod.py": "X = 2\n"})
            with self.assertRaisesRegex(ValueError, "file collision"):
                mod.merge_wheels(
                    [
                        {"dir": w1, "package": "pkg-a", "version": "1.0"},
                        {"dir": w2, "package": "pkg-b", "version": "1.0"},
                    ],
                    str(root / "out"),
                )

    def test_reserved_venv_files_rejected(self):
        mod = _load_merge_module()
        for reserved in ("bazel.pth", "_bazel_site_init.py", "pyvenv.cfg"):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                w1 = _write_wheel(root, "w1", {reserved: "bad\n"})
                with self.assertRaisesRegex(ValueError, "reserved venv file"):
                    mod.merge_wheels(
                        [{"dir": w1, "package": "bad-pkg", "version": "1.0"}],
                        str(root / "out"),
                    )

    def test_duplicate_package_versions_first_wins(self):
        mod = _load_merge_module()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            w1 = _write_wheel(root, "w1", {"demo/ver.py": "V = 1\n"})
            w2 = _write_wheel(root, "w2", {"demo/ver.py": "V = 2\n"})
            out = root / "out"
            mod.merge_wheels(
                [
                    {"dir": w1, "package": "My_Pkg", "version": "1.0"},
                    {"dir": w2, "package": "my-pkg", "version": "2.0"},
                ],
                str(out),
            )
            self.assertEqual(
                (out / "demo" / "ver.py").read_text(encoding="utf-8"),
                "V = 1\n",
            )


if __name__ == "__main__":
    unittest.main()
