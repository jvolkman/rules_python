"""Public entry point for PyVenvSymlinksInfo."""

load(
    "//python/private:py_venv_symlinks_info.bzl",
    _PyVenvSymlinksInfo = "PyVenvSymlinksInfo",
    _VenvSymlinkEntry = "VenvSymlinkEntry",
    _VenvSymlinkKind = "VenvSymlinkKind",
)

PyVenvSymlinksInfo = _PyVenvSymlinksInfo

# buildifier: disable=name-conventions
VenvSymlinkEntry = _VenvSymlinkEntry

# buildifier: disable=name-conventions
VenvSymlinkKind = _VenvSymlinkKind
