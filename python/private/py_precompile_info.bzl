"""Provider and helpers for precompiled Python bytecode files."""

PyPrecompileInfo = provider(
    doc = "Precompiled .pyc outputs emitted and propagated by precompile.",
    fields = {
        "direct_implicit_pyc_files": (
            "depset[File]: automatically generated .pyc files from this target."
        ),
        "direct_py_to_pyc": (
            "dict[File, File]: mapping from direct .py sources to .pyc files."
        ),
        "direct_pyc_files": (
            "depset[File]: required .pyc files directly provided by this target."
        ),
        "transitive_implicit_pyc_files": (
            "depset[File]: transitive automatically generated .pyc files."
        ),
        "transitive_implicit_pyc_source_files": (
            "depset[File]: .py sources corresponding to " +
            "transitive_implicit_pyc_files."
        ),
        "transitive_pyc_files": (
            "depset[File]: transitive required .pyc files."
        ),
    },
)

def precompile_runfiles_files(info, pyc_collection_enabled):
    """Returns depsets of files a binary includes from a PyPrecompileInfo."""
    if pyc_collection_enabled:
        return [info.transitive_pyc_files, info.transitive_implicit_pyc_files]
    return [info.transitive_pyc_files, info.transitive_implicit_pyc_source_files]

def find_precompile_info(providers):
    """Finds the PyPrecompileInfo instance returned by a feature, if any.

    Args:
        providers: list of provider instances returned by library features.

    Returns:
        `PyPrecompileInfo | None`.
    """
    for info in providers:
        if (hasattr(info, "direct_py_to_pyc") and
            hasattr(info, "transitive_implicit_pyc_files")):
            return info
    return None
