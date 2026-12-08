"""Verifies the lazy python_venv_symlinks_tar output group."""

import os
import unittest


class VenvTarOutputGroupTest(unittest.TestCase):

    def test_tar_output_group_contents(self):
        tar_path = os.environ["TAR_PATH"]
        with open(tar_path, encoding="utf-8") as fh:
            content = fh.read()
        self.assertIn("venv_runfiles_root=", content)
        self.assertIn("demo_pkg/greeting.py|", content)


if __name__ == "__main__":
    unittest.main()
