"""Tests verifying merged site-packages vs stock fallback behavior."""

import importlib.metadata
import os
import sys
import unittest

from app import greeter


class DirWheelDirectTest(unittest.TestCase):
    def test_imports_and_metadata(self):
        info = greeter.summary()
        self.assertEqual(info["packaging_version"], "26.4")
        self.assertEqual(info["packaging_major_minor"], "26.4")
        self.assertEqual(info["alpha"], "alpha")
        self.assertEqual(info["beta"], "beta")
        self.assertEqual(info["stock_helper"], "stock_helper_ok")
        self.assertEqual(importlib.metadata.version("ns-demo-alpha"), "1.0.0")
        self.assertEqual(importlib.metadata.version("ns-demo-beta"), "1.0.0")

    def test_sys_path_and_colocation_match_mode(self):
        mode = os.environ["EXPECT_MODE"]
        info = greeter.summary()
        per_wheel_entries = [
            p for p in sys.path if p.endswith("_unpacked/site-packages")
        ]
        merged_entries = [p for p in sys.path if "_merged_site" in p]

        if mode == "merge":
            self.assertEqual(per_wheel_entries, [])
            self.assertEqual(len(merged_entries), 1)
            self.assertEqual(info["alpha_dir"], info["beta_dir"])
        else:
            self.assertEqual(len(per_wheel_entries), 3)
            self.assertEqual(merged_entries, [])
            self.assertNotEqual(info["alpha_dir"], info["beta_dir"])


if __name__ == "__main__":
    unittest.main()
