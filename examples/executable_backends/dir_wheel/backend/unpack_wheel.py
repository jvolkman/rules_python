"""Unpack a Python .whl archive into a directory output (<out>/site-packages)."""

import os
import posixpath
import sys
import zipfile


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(f"usage: {argv[0]} <wheel_path> <out_dir>", file=sys.stderr)
        return 2

    wheel_path, out_dir = argv[1], argv[2]
    site_packages = os.path.join(out_dir, "site-packages")
    os.makedirs(site_packages, exist_ok=True)

    with zipfile.ZipFile(wheel_path, "r") as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            rel = posixpath.normpath(info.filename.replace("\\", "/"))
            if rel.startswith("/") or rel == ".." or rel.startswith("../"):
                raise ValueError(f"unsafe wheel path: {info.filename!r}")
            dest = os.path.join(site_packages, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with zf.open(info, "r") as src, open(dest, "wb") as dst:
                dst.write(src.read())
            mode = (info.external_attr >> 16) & 0o777
            os.chmod(dest, 0o755 if (mode & 0o111) else 0o644)

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
