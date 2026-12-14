"""Tests for the direct wheel_install executable backend."""

import pathlib
import sys
import unittest

from app import greeter


class WheelInstallTest(unittest.TestCase):
    def test_downloaded_and_action_built_wheels_installed(self):
        info = greeter.summary()
        self.assertEqual(info["packaging_version"], "26.4")
        self.assertEqual(info["packaging_major_minor"], "26.4")
        self.assertEqual(info["hello_pkg_version"], "0.1.0")
        self.assertEqual(info["greeting"], "hello from action-built wheel")

        # Both wheels were extracted into the same site-packages directory.
        pkg_parent = pathlib.Path(info["packaging_dir"]).parent
        hello_parent = pathlib.Path(info["hello_pkg_dir"]).parent
        self.assertEqual(pkg_parent, hello_parent)
        self.assertTrue(pkg_parent.name.endswith("_site_packages"))
        self.assertIn(str(pkg_parent), sys.path)


if __name__ == "__main__":
    unittest.main()
