"""Verify targets without wheel_dep take the stock fallback path."""

import sys
import unittest


class FallbackTest(unittest.TestCase):
    def test_no_wheel_install_site_packages_on_sys_path(self):
        self.assertFalse(any("_site_packages" in entry for entry in sys.path))


if __name__ == "__main__":
    unittest.main()
