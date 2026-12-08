"""End-to-end tests for custom venv planner and launcher toolchains."""

import importlib
import os
import sys
import unittest


class VenvBackendE2ETest(unittest.TestCase):

    def test_expected_launcher_and_imports(self):
        expect_mode = os.environ["EXPECT_MODE"]
        if expect_mode == "stage1_symlink":
            self.assertEqual(os.environ.get("MOCK_STAGE1_RAN"), "1")
            self.assertIsNone(os.environ.get("MOCK_LAUNCHER_MAKER_USED"))
            # Verify interpreter_args = ["-O"] was forwarded by stage1 launcher.
            self.assertFalse(__debug__)
        elif expect_mode == "stage1_maker":
            self.assertEqual(os.environ.get("MOCK_STAGE1_RAN"), "1")
            self.assertEqual(os.environ.get("MOCK_LAUNCHER_MAKER_USED"), "1")
        elif expect_mode == "stage1_no_manifest":
            self.assertEqual(os.environ.get("MOCK_STAGE1_RAN"), "1")
        elif expect_mode in ("pre_exec_script", "pre_exec_system_python"):
            self.assertEqual(os.environ.get("MOCK_PRE_EXEC_RAN"), "1")
            self.assertTrue(os.environ.get("MOCK_PRE_EXEC_PLAN", ""))
        elif expect_mode == "pre_exec_always_run":
            self.assertEqual(os.environ.get("MOCK_PRE_EXEC_RAN"), "1")
            self.assertEqual(os.environ.get("MOCK_PRE_EXEC_PLAN"), "")
        else:
            self.fail(f"Unknown EXPECT_MODE: {expect_mode}")

        if os.environ.get("EXPECT_MANIFEST_IMPORT") == "1":
            mod = importlib.import_module("demo_pkg.greeting")
            self.assertEqual(mod.MESSAGE, "hello from manifest tree")
            self.assertEqual(mod.VERSION, "1.0.0")
            # Confirm we are running inside a materialized venv.
            self.assertNotEqual(sys.prefix, sys.base_prefix)


if __name__ == "__main__":
    unittest.main()
