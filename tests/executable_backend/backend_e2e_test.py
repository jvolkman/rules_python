"""End-to-end execution test for a registered PyExecutableBackendInfo toolchain."""

import importlib
import json
import os
import sys
import unittest

from tests.executable_backend import top_lib


class ExecutableBackendE2eTest(unittest.TestCase):
    def test_backend_callback_ran(self):
        self.assertEqual(os.environ.get("TEST_BACKEND_ACTIVE"), "1")
        plan_path = os.environ.get("TEST_BACKEND_PLAN")
        self.assertTrue(
            plan_path and os.path.exists(plan_path),
            f"Missing plan: {plan_path}",
        )

        with open(plan_path, encoding="utf-8") as fp:
            plan = json.load(fp)
        self.assertEqual(plan["packages"], ["fake_pkg"])
        self.assertTrue(plan["venv_root"].endswith(".venv"))
        self.assertIn("site-packages", plan["venv_site_packages"])
        self.assertEqual(len(plan["dropped_imports"]), 1)
        self.assertTrue(
            plan["dropped_imports"][0].endswith("/fake_pkg_site_packages"),
            f"Unexpected dropped_imports: {plan['dropped_imports']}",
        )

    def test_claimed_import_stripped_unclaimed_preserved(self):
        for entry in sys.path:
            self.assertNotIn("fake_pkg_site_packages", entry)
        self.assertEqual(top_lib.VALUE, "top_lib:mid_lib")
        unclaimed_mod = importlib.import_module("unclaimed_mod")
        self.assertEqual(unclaimed_mod.VALUE, "unclaimed_mod")


if __name__ == "__main__":
    unittest.main()
