"""End-to-end execution test for a full-replacement backend (no default venv)."""

import os
import unittest

from tests.executable_backend import top_lib


class FullReplacementBackendE2eTest(unittest.TestCase):
    def test_full_replacement_ran_without_default_venv(self):
        self.assertEqual(os.environ.get("TEST_FULL_REPLACEMENT"), "1")
        self.assertEqual(top_lib.VALUE, "top_lib:mid_lib")


if __name__ == "__main__":
    unittest.main()
