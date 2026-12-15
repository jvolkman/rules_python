"""Intermediate py_library depending on dir_wheel_library targets."""

import importlib.metadata
from pathlib import Path

from ns_demo import alpha, beta
from packaging.version import Version

from app import stock_helper


def summary() -> dict[str, object]:
    dist_ver = importlib.metadata.version("packaging")
    parsed = Version(dist_ver)
    return {
        "alpha": alpha.NAME,
        "alpha_dir": str(Path(alpha.__file__).parent),
        "beta": beta.NAME,
        "beta_dir": str(Path(beta.__file__).parent),
        "packaging_major_minor": f"{parsed.major}.{parsed.minor}",
        "packaging_version": dist_ver,
        "stock_helper": stock_helper.label(),
    }
