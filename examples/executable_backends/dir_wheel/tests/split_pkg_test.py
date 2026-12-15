"""Tests verifying split packages with shared __init__.py work when merged."""

import importlib.metadata
import os
import unittest
from pathlib import Path


class SplitPackageTest(unittest.TestCase):
    def test_split_package_behavior(self):
        mode = os.environ["EXPECT_MODE"]
        from split_pkg import part_a

        self.assertEqual(part_a.PART, "a")

        if mode == "merge":
            from split_pkg import part_b

            self.assertEqual(part_b.PART, "b")
            self.assertEqual(
                Path(part_a.__file__).parent,
                Path(part_b.__file__).parent,
            )
            self.assertEqual(importlib.metadata.version("split-a"), "1.0.0")
            self.assertEqual(importlib.metadata.version("split-b"), "1.0.0")
        else:
            # Under separate per-wheel sys.path roots, split_a's __init__.py
            # shadows split_b's submodule.
            with self.assertRaises(ImportError):
                from split_pkg import part_b  # noqa: F401


if __name__ == "__main__":
    unittest.main()
