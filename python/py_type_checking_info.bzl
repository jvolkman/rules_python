"""Public entry point for PyTypeCheckingInfo."""

load(
    "//python/private:py_type_checking_info.bzl",
    _PyTypeCheckingDepsInfo = "PyTypeCheckingDepsInfo",
    _PyTypeCheckingInfo = "PyTypeCheckingInfo",
)

PyTypeCheckingDepsInfo = _PyTypeCheckingDepsInfo
PyTypeCheckingInfo = _PyTypeCheckingInfo
