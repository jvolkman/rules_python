"""Builds a reproducible shiv zipapp from an assembled site tree."""

import os
import subprocess
import sys


def main() -> None:
    if len(sys.argv) != 5:
        raise SystemExit(
            f"usage: {sys.argv[0]} <shiv_whl> <click_whl> <site_dir> <out_pyz>"
        )

    shiv_whl, click_whl, site_dir, out_pyz = sys.argv[1:5]

    env = dict(os.environ)
    env["PYTHONPATH"] = os.pathsep.join([shiv_whl, click_whl])
    env["PYTHONHASHSEED"] = "0"
    cmd = [
        os.path.realpath(sys.executable),
        "-m",
        "shiv",
        "--site-packages",
        site_dir,
        "-o",
        out_pyz,
        "-e",
        "_bazel_shiv_entry:main",
        "--reproducible",
        "--python",
        "/usr/bin/env python3",
    ]
    subprocess.run(cmd, env=env, check=True)


if __name__ == "__main__":
    main()
