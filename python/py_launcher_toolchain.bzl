"""Public entry point for py_launcher_toolchain."""

load(
    "//python/private:py_launcher_toolchain.bzl",
    _PyLauncherInfo = "PyLauncherInfo",
    _py_launcher_toolchain = "py_launcher_toolchain",
)

PyLauncherInfo = _PyLauncherInfo
py_launcher_toolchain = _py_launcher_toolchain
