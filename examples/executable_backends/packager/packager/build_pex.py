"""Builds a reproducible offline PEX archive from an assembled site tree."""

import os
import subprocess
import sys
import tempfile


def main() -> None:
    if len(sys.argv) != 6:
        raise SystemExit(
            f"usage: {sys.argv[0]} <pex_tool> <site_dir> <entry_mode> "
            "<entry_target> <out_pex>"
        )

    pex_tool, site_dir, entry_mode, entry_target, out_pex = sys.argv[1:6]

    cmd = [
        os.path.realpath(sys.executable),
        pex_tool,
        "--no-pypi",
        "--no-compile",
        "--inherit-path=false",
        "--python-shebang",
        "/usr/bin/env python3",
        "-D",
        site_dir,
        "-o",
        out_pex,
    ]
    if entry_mode == "module":
        cmd.extend(["-m", entry_target])
    elif entry_mode == "script":
        cmd.extend(["--exe", os.path.join(site_dir, entry_target)])
    else:
        raise SystemExit(f"build_pex: unknown entry mode: {entry_mode!r}")

    with tempfile.TemporaryDirectory(prefix="bazel_pex_build_") as tmpdir:
        env = dict(os.environ)
        env["PEX_ROOT"] = os.path.join(tmpdir, "pex_root")
        env["SOURCE_DATE_EPOCH"] = "315532800"
        env["PYTHONHASHSEED"] = "0"
        subprocess.run(cmd, env=env, check=True)


if __name__ == "__main__":
    main()
