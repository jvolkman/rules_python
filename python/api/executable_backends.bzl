"""
{#python-apis-executable-backends-bzl}
Analysis-phase helpers for executable backend toolchains.

:::{include} /_includes/experimental_api.md
:::

:::{versionadded} VERSION_NEXT_FEATURE
:::
"""

load(
    "//python/private:py_executable.bzl",
    _create_default_executable = "create_default_executable",
    _create_default_launcher = "create_default_launcher",
    _create_default_venv = "create_default_venv",
    _runfiles_root_path = "executable_backend_runfiles_root_path",
)

def _executable_backends_typedef():
    """Namespace of helper functions for executable backend callbacks."""

executable_backends = struct(
    TYPEDEF = _executable_backends_typedef,
    create_default_executable = _create_default_executable,
    create_default_launcher = _create_default_launcher,
    create_default_venv = _create_default_venv,
    runfiles_root_path = _runfiles_root_path,
)
