"""Direct py_test exercised across packager x mode config_settings transitions."""

import os
import unittest

from app.greeter import describe_runtime


class DirectPackagerTest(unittest.TestCase):
    def test_runtime_and_packaging_metadata(self):
        expected_packager = os.environ["EXPECT_PACKAGER"]
        expected_mode = os.environ["EXPECT_MODE"]

        info = describe_runtime("direct_test", ["bazel"])
        self.assertEqual(info["greeting"], "hello, bazel!")
        self.assertEqual(info["packaging_version"], "26.4")
        self.assertTrue(info["version_gt"])
        self.assertEqual(info["python_version"], [3, 12])
        self.assertNotIn(
            info["executable"],
            ("/usr/bin/python", "/usr/bin/python3", "/usr/bin/python3.12"),
        )

        if expected_mode == "replace" and expected_packager == "pex":
            self.assertTrue(
                info["in_pex"],
                f"Expected PEX execution, got: {info}",
            )
            self.assertFalse(info["in_shiv"])
        elif expected_mode == "replace" and expected_packager == "shiv":
            self.assertTrue(
                info["in_shiv"],
                f"Expected shiv execution, got: {info}",
            )
            self.assertFalse(info["in_pex"])
        else:
            self.assertFalse(
                info["in_pex"],
                f"Expected stock execution, got: {info}",
            )
            self.assertFalse(
                info["in_shiv"],
                f"Expected stock execution, got: {info}",
            )


if __name__ == "__main__":
    unittest.main()
