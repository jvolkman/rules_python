"""Public entry point for executable backend providers."""

load(
    "//python/private:py_executable_backend_info.bzl",
    _PyExecutableBackendInfo = "PyExecutableBackendInfo",
    _PyExecutableBackendResult = "PyExecutableBackendResult",
)

PyExecutableBackendInfo = _PyExecutableBackendInfo

# buildifier: disable=name-conventions
PyExecutableBackendResult = _PyExecutableBackendResult
