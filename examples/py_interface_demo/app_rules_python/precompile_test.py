"""Verifies real .pyc precompilation reaches the py_interface-only dep."""

import os
import pathlib
import unittest

import greeter
import pb_runtime


class PrecompileTest(unittest.TestCase):
    def test_pb_runtime_imports_and_runs(self) -> None:
        self.assertEqual(greeter.greet("bazel"), "hello (proto:bazel)")

    def test_pyc_presence_matches_flag(self) -> None:
        expect_pyc = os.environ["EXPECT_PYC"] == "1"
        cached = pathlib.Path(pb_runtime.__cached__)
        if expect_pyc:
            self.assertTrue(
                cached.is_file(),
                f"Expected precompiled bytecode at {cached} for {pb_runtime.__file__}",
            )
        else:
            self.assertFalse(
                cached.is_file(),
                f"Did not expect precompiled bytecode at {cached}",
            )


if __name__ == "__main__":
    unittest.main()
