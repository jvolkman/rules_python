"""End-to-end execution test for fallback when no matching backend_data exists."""

import os
import unittest

from tests.executable_backend import mid_lib


class FallbackBackendE2eTest(unittest.TestCase):
    def test_stock_executable_ran(self):
        self.assertIsNone(os.environ.get("TEST_BACKEND_ACTIVE"))
        self.assertEqual(mid_lib.VALUE, "mid_lib")


if __name__ == "__main__":
    unittest.main()
