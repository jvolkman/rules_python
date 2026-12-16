"""Public entry point for PyPrecompileInfo."""

load(
    "//python/private:py_precompile_info.bzl",
    _PyPrecompileInfo = "PyPrecompileInfo",
)

PyPrecompileInfo = _PyPrecompileInfo
