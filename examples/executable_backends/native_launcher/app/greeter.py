"""Sample library importing a PyPI wheel dependency."""

import importlib.metadata

from packaging.version import Version


def package_info() -> dict[str, str]:
    """Return metadata for the packaging distribution."""
    dist_version = importlib.metadata.version("packaging")
    parsed = Version(dist_version)
    return {
        "dist_version": dist_version,
        "major_minor": f"{parsed.major}.{parsed.minor}",
    }
