"""Verify targets without extra imports roots skip index creation."""

import sys
import unittest


class FallbackTest(unittest.TestCase):
    def test_no_index_finder_without_extra_imports(self):
        self.assertFalse(any(type(f).__name__ == "IndexFinder" for f in sys.meta_path))


if __name__ == "__main__":
    unittest.main()
