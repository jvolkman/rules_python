"""Tests verifying targets without directory-wheel deps take the stock path."""

import sys
import unittest

from app import stock_helper


class FallbackTest(unittest.TestCase):
    def test_stock_only_target_skips_merge(self):
        self.assertEqual(stock_helper.label(), "stock_helper_ok")
        self.assertEqual([p for p in sys.path if "_merged_site" in p], [])


if __name__ == "__main__":
    unittest.main()
