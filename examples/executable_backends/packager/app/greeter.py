"""First-party library used by the packager backend demo binaries."""

import importlib.metadata
import os
import sys

from packaging.version import Version


def describe_runtime(entry_kind: str, argv: list[str]) -> dict:
    name = argv[0] if argv else "world"
    file_path = os.path.abspath(__file__)
    # A shiv zipapp's __main__ runs `import _bootstrap; _bootstrap.bootstrap()`,
    # so that module is loaded whenever the app runs from a shiv archive.
    in_shiv = hasattr(sys.modules.get("_bootstrap"), "bootstrap")
    # The PEX runtime sets PEX to the path of the running archive.
    in_pex = bool(os.environ.get("PEX"))
    return {
        "argv": list(argv),
        "entry": entry_kind,
        "executable": sys.executable,
        "greeter_file": file_path,
        "greeting": f"hello, {name}!",
        "in_pex": in_pex,
        "in_shiv": in_shiv,
        "packaging_version": importlib.metadata.version("packaging"),
        "python_version": list(sys.version_info[:2]),
        "version_gt": Version("2.0.0") > Version("1.9.0"),
    }
