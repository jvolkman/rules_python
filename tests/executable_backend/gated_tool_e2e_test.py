"""End-to-end test for a target-config-gated backend with a py_binary tool."""

import os
import unittest
from pathlib import Path


class GatedPyBinaryToolE2eTest(unittest.TestCase):
    def test_gated_tool_output_available_in_runfiles(self):
        runfiles = os.environ.get("RUNFILES_DIR") or os.environ.get("TEST_SRCDIR")
        self.assertTrue(runfiles)
        marker = (
            Path(runfiles)
            / "_main"
            / "tests"
            / "executable_backend"
            / "gated_tool_e2e_test.gated_marker.txt"
        )
        self.assertTrue(marker.exists(), f"missing gated marker: {marker}")
        self.assertEqual(marker.read_text(encoding="utf-8").strip(), "gated_ok")


if __name__ == "__main__":
    unittest.main()
