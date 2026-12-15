"""Ordinary py_library depending on wheel_dep targets."""

import importlib.metadata
import pathlib

import hello_pkg
from packaging.version import Version


def summary() -> dict[str, str]:
    ver = Version(importlib.metadata.version("packaging"))
    return {
        "greeting": hello_pkg.greet("from action-built wheel"),
        "hello_pkg_dir": str(pathlib.Path(hello_pkg.__file__).parent),
        "hello_pkg_version": importlib.metadata.version("hello-pkg"),
        "packaging_dir": str(
            pathlib.Path(importlib.import_module("packaging").__file__).parent
        ),
        "packaging_major_minor": f"{ver.major}.{ver.minor}",
        "packaging_version": str(ver),
    }
