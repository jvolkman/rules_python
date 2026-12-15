"""Merge unpacked directory-wheel outputs into a single site-packages tree."""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import sys

_RESERVED_SITE_PACKAGES_FILES = frozenset(
    (
        "bazel.pth",
        "_bazel_site_init.py",
        "pyvenv.cfg",
    )
)

# Fixed DOS epoch timestamp (1980-01-01 00:00:00 UTC) for reproducibility.
_DETERMINISTIC_MTIME = 315532800


def _normalize_pkg(name: str) -> str:
    return re.sub(r"[-_.]+", "-", name).lower()


def _file_sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fp:
        for chunk in iter(lambda: fp.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def merge_wheels(wheels: list[dict[str, str]], out_dir: str) -> None:
    """Merge wheel site-packages directories into out_dir deterministically.

    Deduplicates multiple versions of the same normalized package (first seen
    wins), rejects reserved venv filenames, and fails on conflicting file
    contents at the same relative path.
    """
    os.makedirs(out_dir, exist_ok=True)

    version_by_pkg: dict[str, str] = {}
    seen_dirs: set[str] = set()
    claimed_files: dict[str, tuple[str, str]] = {}

    for entry in wheels:
        pkg = entry.get("package", "")
        ver = entry.get("version", "")
        wheel_dir = entry["dir"]

        if pkg:
            norm = _normalize_pkg(pkg)
            prev = version_by_pkg.get(norm)
            if prev is None:
                version_by_pkg[norm] = ver
            elif prev != ver:
                continue

        if wheel_dir in seen_dirs:
            continue
        seen_dirs.add(wheel_dir)

        site_dir = os.path.join(wheel_dir, "site-packages")
        if not os.path.isdir(site_dir):
            raise FileNotFoundError(
                f"wheel {pkg!r} missing site-packages directory: {site_dir}"
            )

        for root, dirs, files in os.walk(site_dir):
            dirs.sort()
            dirs[:] = [d for d in dirs if d != "__pycache__"]
            files.sort()
            for fname in files:
                if fname.endswith((".pyc", ".pyo")):
                    continue
                src_path = os.path.join(root, fname)
                rel = os.path.relpath(src_path, site_dir).replace(os.sep, "/")

                if rel in _RESERVED_SITE_PACKAGES_FILES:
                    raise ValueError(
                        f"wheel {pkg!r} attempts to write reserved venv file {rel!r}"
                    )

                digest = _file_sha256(src_path)
                prev_owner = claimed_files.get(rel)
                if prev_owner is not None:
                    prev_pkg, prev_digest = prev_owner
                    if prev_digest == digest:
                        continue
                    raise ValueError(
                        f"file collision at {rel!r}: {prev_pkg!r} vs {pkg!r}"
                    )

                claimed_files[rel] = (pkg or wheel_dir, digest)
                dst_path = os.path.join(out_dir, rel)
                os.makedirs(os.path.dirname(dst_path), exist_ok=True)
                shutil.copyfile(src_path, dst_path)
                src_mode = os.stat(src_path).st_mode
                os.chmod(dst_path, 0o755 if (src_mode & 0o111) else 0o644)
                os.utime(dst_path, (_DETERMINISTIC_MTIME, _DETERMINISTIC_MTIME))


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(f"usage: {argv[0]} <manifest_json> <out_dir>", file=sys.stderr)
        return 2
    manifest_path, out_dir = argv[1], argv[2]
    with open(manifest_path, encoding="utf-8") as fp:
        manifest = json.load(fp)
    merge_wheels(manifest["wheels"], out_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
