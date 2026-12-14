"""Build a tiny deterministic local wheel in a build action."""

import sys
import zipfile


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        raise SystemExit("usage: build_local_wheel.py <out.whl>")
    files = {
        "hello_pkg/__init__.py": (
            'def greet(name: str) -> str:\n    return f"hello {name}"\n'
        ),
        "hello_pkg-0.1.0.dist-info/METADATA": (
            "Metadata-Version: 2.1\nName: hello-pkg\nVersion: 0.1.0\n"
        ),
        "hello_pkg-0.1.0.dist-info/WHEEL": (
            "Wheel-Version: 1.0\nGenerator: example\n"
            "Root-Is-Purelib: true\nTag: py3-none-any\n"
        ),
        "hello_pkg-0.1.0.dist-info/RECORD": "",
    }
    with zipfile.ZipFile(argv[1], "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for name, body in sorted(files.items()):
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            zf.writestr(info, body.encode("utf-8"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
