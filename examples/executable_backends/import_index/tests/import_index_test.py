"""Tests for indexed vs stock import resolution."""

import importlib
import os
import sys
import unittest

import alpha_lib
import beta_lib
from ns_demo import part_a, part_b


class ImportIndexTest(unittest.TestCase):
    def test_imports_and_sys_path(self):
        self.assertEqual(alpha_lib.double(21), 42)
        self.assertEqual(beta_lib.LABEL, "beta_ok")
        self.assertEqual(part_a.PART, "part_a")
        self.assertEqual(part_b.PART, "part_b")

        with self.assertRaises(ModuleNotFoundError):
            importlib.import_module("definitely_nonexistent_module_xyz")

        finder = next(
            (f for f in sys.meta_path if type(f).__name__ == "IndexFinder"),
            None,
        )
        lib_roots = [p for p in sys.path if "/libs/" in p]

        expected_mode = os.environ["EXPECTED_MODE"]
        if expected_mode == "indexed":
            self.assertIsNotNone(finder)
            self.assertGreater(finder.hits, 0)
            self.assertEqual(lib_roots, [])
        else:
            self.assertIsNone(finder)
            self.assertEqual(len(lib_roots), 4)


if __name__ == "__main__":
    unittest.main()
