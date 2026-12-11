"""Direct py_test verifying venv and wheel imports under native and stock launchers."""

import importlib.metadata
import os
import sys
import unittest

from app import greeter


class DirectLauncherTest(unittest.TestCase):
    def test_wheel_import_and_metadata(self):
        info = greeter.package_info()
        self.assertEqual(info["dist_version"], "26.4")
        self.assertEqual(info["major_minor"], "26.4")
        self.assertEqual(importlib.metadata.version("packaging"), "26.4")

    def test_running_in_venv(self):
        self.assertNotEqual(sys.prefix, sys.base_prefix)
        self.assertTrue(
            os.path.exists(os.path.join(sys.prefix, "pyvenv.cfg")),
            f"pyvenv.cfg missing under sys.prefix={sys.prefix}",
        )

    def test_runfiles_and_safe_path(self):
        self.assertTrue(os.environ.get("RUNFILES_DIR"))
        self.assertEqual(os.environ.get("PYTHONSAFEPATH"), "1")

    def test_proc_self_exe_is_python(self):
        if not os.path.exists("/proc/self/exe"):
            self.skipTest("/proc/self/exe unavailable")
        real_exe = os.path.realpath("/proc/self/exe")
        self.assertIn("python", os.path.basename(real_exe).lower())


if __name__ == "__main__":
    unittest.main()
