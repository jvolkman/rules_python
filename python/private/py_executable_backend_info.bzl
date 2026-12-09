"""Providers for extensible Python executable backends."""

load("@bazel_skylib//lib:types.bzl", "types")

_RESERVED_OUTPUT_GROUPS = {
    "compilation_outputs": True,
    "compilation_prerequisites_INTERNAL_": True,
}

def _required_fields_init(provider_name, fields):
    """Returns a provider `init` that requires every declared field.

    Args:
        provider_name: {type}`str` provider name used in error messages.
        fields: {type}`dict[str, str]` the provider's declared fields.

    Returns:
        {type}`callable` an `init` function accepting the fields as keyword
        arguments. Fields that are legitimately absent must be passed
        explicitly as `None`.
    """

    def _init(**kwargs):
        missing = [name for name in fields if name not in kwargs]
        if missing:
            fail("{} is missing required fields: {}".format(
                provider_name,
                ", ".join(sorted(missing)),
            ))
        return kwargs

    return _init

_EXECUTABLE_VENV_FIELDS = {
    "bin_dir": """
:type: str

Venv-relative binary directory (`Scripts` on Windows, `bin` on POSIX).
""",
    "imports": """
:type: depset[str]

Effective `imports` depset embedded in the virtual environment.
""",
    "include_dir": """
:type: str

Venv-relative include directory (`Include` on Windows, `include` on POSIX).
""",
    "interpreter": """
:type: File | None

Venv interpreter file, if created.
""",
    "lib_symlinks": """
:type: depset[ExplicitSymlink]

Explicit symlinks for platforms without symlink support (matching
`PyExecutableInfo.venv_app_symlinks`).
""",
    "recreate_at_runtime": """
:type: bool

`True` when the virtual environment must be materialized at runtime.
""",
    "root": """
:type: str

Runfiles-root-relative path to the virtual environment root.
""",
    "site_packages_rel": """
:type: str

Venv-relative path to `site-packages` (`Lib/site-packages` on Windows,
`lib/pythonX.Y/site-packages` on POSIX).
""",
    "stage2_bootstrap": """
:type: File

Generated stage-2 bootstrap script.
""",
    "venv_runfiles": """
:type: runfiles

Default virtual environment application runfiles, including any
`extra_venv_runfiles` and excluding the interpreter.
""",
    "_raw": """
:type: struct

Internal to `rules_python`. Don't use.
""",
}

# buildifier: disable=name-conventions
ExecutableVenv, _unused_raw_executable_venv_ctor = provider(
    doc = """
Handle returned by {obj}`executable_backends.create_default_venv`.

Only `rules_python` constructs this provider. Pass the handle to
{obj}`executable_backends.create_default_launcher` and
{obj}`PyExecutableBackendResult.venv`.

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
    init = _required_fields_init("ExecutableVenv", _EXECUTABLE_VENV_FIELDS),
    fields = _EXECUTABLE_VENV_FIELDS,
)

_EXECUTABLE_LAUNCHER_FIELDS = {
    "extra_default_outputs": "Internal to `rules_python`.",
    "output_groups": "Internal to `rules_python`.",
    "_is_launcher": "Internal to `rules_python`.",
    "_venv": "Internal to `rules_python`.",
}

# buildifier: disable=name-conventions
ExecutableLauncher, _unused_raw_executable_launcher_ctor = provider(
    doc = """
Opaque launcher handle for {obj}`PyExecutableBackendResult.launcher`.

Returned by {obj}`executable_backends.create_default_launcher`. Pass this
handle to {obj}`PyExecutableBackendResult.launcher` so `rules_python` merges
the launcher's default outputs and output groups into the target. Only
`rules_python` constructs this provider, and its fields are internal.

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
    init = _required_fields_init(
        "ExecutableLauncher",
        _EXECUTABLE_LAUNCHER_FIELDS,
    ),
    fields = _EXECUTABLE_LAUNCHER_FIELDS,
)

_EXECUTABLE_CONTEXT_FIELDS = {
    "app_runfiles": """
:type: runfiles

Collected user-space runfiles (sources, `.pyc` files, deps, data, and
implicit deps, excluding the runtime and executable).
""",
    "base_executable_name": """
:type: str

`executable.basename` without the `.exe` suffix on Windows.
""",
    "build_zip_enabled": """
:type: bool

`True` when building a legacy zipapp via `--build_python_zip` (always
`False` on Windows).
""",
    "exec_tools": """
:type: PyExecToolsInfo | None

Resolved exec tools toolchain, if registered.
""",
    "exec_tools_toolchain_type": """
:type: Label

Pass as `toolchain = ...` to `ctx.actions.run` when running tools from
`exec_tools`.
""",
    "executable": """
:type: File

Declared output executable (`<name>` or `<name>.exe` on Windows).
""",
    "executable_backend_toolchain_type": """
:type: Label

Pass as `toolchain = ...` to `ctx.actions.run` when running `cfg = "exec"`
tools from `backend.data`.
""",
    "extensions": """
:type: dict[Any, depset]

Transitive provider-keyed extension depsets from `deps` and implicit deps
(merged from {obj}`PyInfo.extensions`). Look up your ruleset's entries with
`executable_ctx.extensions.get(MyProvider, depset())`.
""",
    "imports": """
:type: depset[str]

Transitive import paths from `deps` and implicit deps (such as coverage and
debugger).
""",
    "interpreter_args": """
:type: list[str]

`interpreter_args` attribute values.
""",
    "interpreter_is_runfile": """
:type: bool

`True` when `interpreter_path` points to an in-build interpreter in
runfiles (`runtime.interpreter != None`).
""",
    "interpreter_path": """
:type: str

Runfiles-root-relative path (when `interpreter_is_runfile` is `True`) or
absolute/`PATH` interpreter path.
""",
    "is_legacy_runtime": """
:type: bool

`True` when the runtime lacks `stage2_bootstrap_template`.
""",
    "is_tool_config": """
:type: bool

`True` when the target is configured in an exec/tool configuration.
""",
    "is_windows": """
:type: bool

`True` when targeting Windows.
""",
    "main_module": """
:type: str

`main_module` attribute value (empty if unset).
""",
    "main_py": """
:type: File | None

Effective main file (`None` when `main_module` is set; may be `.pyc` for
sourceless precompiled builds).
""",
    "runtime": """
:type: PyRuntimeInfo | None

Effective target Python runtime.
""",
    "venv_symlinks": """
:type: depset[VenvSymlinkEntry]

Transitive venv symlink entries from `deps` and implicit deps.
""",
    "_internal": """
:type: struct

Internal to `rules_python`. Don't use.
""",
}

# buildifier: disable=name-conventions
ExecutableContext, _unused_raw_executable_context_ctor = provider(
    doc = """
Context passed to {obj}`PyExecutableBackendInfo.create_executable`.

Only `rules_python` constructs this provider. Pass it to helpers in
{obj}`executable_backends` (loaded from
`//python/api:executable_backends.bzl`). See {doc}`/howto/executable-backends`
for usage patterns and examples.

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
    init = _required_fields_init(
        "ExecutableContext",
        _EXECUTABLE_CONTEXT_FIELDS,
    ),
    fields = _EXECUTABLE_CONTEXT_FIELDS,
)

def _PyExecutableBackendResult_init(
        *,
        venv = None,
        launcher = None,
        extra_runfiles = None,
        extra_default_outputs = None,
        output_groups = None):
    # Provider instances report `type(x) == "struct"`, so the handles are
    # identified by their internal marker fields.
    if venv != None:
        if type(venv) != "struct" or not hasattr(venv, "_raw"):
            fail(
                "venv must be a handle returned by " +
                "executable_backends.create_default_venv() or None, got {}"
                    .format(type(venv)),
            )
    if launcher != None:
        if type(launcher) != "struct" or not hasattr(launcher, "_is_launcher"):
            fail(
                "launcher must be a handle returned by " +
                "executable_backends.create_default_launcher() or None, got {}"
                    .format(type(launcher)),
            )
    if extra_runfiles != None and type(extra_runfiles) != "runfiles":
        fail("extra_runfiles must be a runfiles or None, got {}".format(
            type(extra_runfiles),
        ))
    if (
        extra_default_outputs != None and
        not types.is_depset(extra_default_outputs)
    ):
        fail("extra_default_outputs must be a depset or None, got {}".format(
            type(extra_default_outputs),
        ))
    if output_groups != None:
        if not types.is_dict(output_groups):
            fail("output_groups must be a dict or None, got {}".format(
                type(output_groups),
            ))
        for k, v in output_groups.items():
            if not types.is_string(k):
                fail("output_groups keys must be strings, got {}".format(
                    type(k),
                ))
            if k in _RESERVED_OUTPUT_GROUPS:
                fail("output_groups cannot override reserved output group {}"
                    .format(repr(k)))
            if not types.is_depset(v):
                fail("output_groups[{}] must be a depset, got {}".format(
                    repr(k),
                    type(v),
                ))
    return {
        "extra_default_outputs": extra_default_outputs,
        "extra_runfiles": extra_runfiles,
        "launcher": launcher,
        "output_groups": output_groups,
        "venv": venv,
        "_is_backend_result": True,
    }

# buildifier: disable=name-conventions
PyExecutableBackendResult, _unused_raw_backend_result_ctor = provider(
    doc = """
Return value for {obj}`PyExecutableBackendInfo.create_executable`.

Call {obj}`executable_backends.create_default_executable` to fall back to
`rules_python`'s default executable creation. See
{doc}`/howto/executable-backends` for mode examples.

:::{include} /_includes/experimental_api.md
:::

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
    init = _PyExecutableBackendResult_init,
    fields = {
        "extra_default_outputs": """
:type: depset[File] | None

Additional files added to `DefaultInfo.files`, `default_runfiles`, and
`data_runfiles`.
""",
        "extra_runfiles": """
:type: runfiles | None

Launcher-specific runfiles merged into `default_runfiles` and `data_runfiles`,
excluding `PyExecutableInfo.venv_runfiles`, `PyExecutableInfo.app_runfiles`,
and legacy `.zip` outputs.
""",
        "launcher": """
:type: ExecutableLauncher | None

Launcher handle from {obj}`executable_backends.create_default_launcher`. Leave
`None` when the callback creates `executable_ctx.executable` directly.
""",
        "output_groups": """
:type: dict[str, depset[File]] | None

Additional output groups merged into `OutputGroupInfo`. Cannot override
`compilation_outputs` or `compilation_prerequisites_INTERNAL_`.
""",
        "venv": """
:type: ExecutableVenv | None

Venv handle from {obj}`executable_backends.create_default_venv`, or `None`
when replacing the default virtual environment.
""",
        "_is_backend_result": "Internal to `rules_python`.",
    },
)

def validate_backend_result(res):
    """Validates a `create_executable` return value.

    Args:
        res: Value returned by `PyExecutableBackendInfo.create_executable`.

    Returns:
        {type}`PyExecutableBackendResult` validated result.
    """
    if type(res) != "struct" or not hasattr(res, "_is_backend_result"):
        fail(
            "create_executable must return PyExecutableBackendResult(...), " +
            "got {}".format(type(res)),
        )
    return res

def _PyExecutableBackendInfo_init(
        *,
        create_executable = None,
        data = None):
    if create_executable != None and not types.is_function(create_executable):
        fail("create_executable must be a function or None, got {}".format(
            type(create_executable),
        ))
    return {
        "create_executable": create_executable,
        "data": data,
    }

PyExecutableBackendInfo, _unused_raw_backend_info_ctor = provider(
    doc = """
Starlark callback and backend-private data provided by a toolchain registered
for {obj}`//python:executable_backend_toolchain_type`.

Toolchains provide `platform_common.ToolchainInfo(executable_backend =
PyExecutableBackendInfo(...))` (or `executable_backend = None` to opt out).
See {doc}`/howto/executable-backends` for setup and guidance.

:::{include} /_includes/experimental_api.md
:::

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
    init = _PyExecutableBackendInfo_init,
    fields = {
        "create_executable": """
:type: callable | None

Optional Starlark callback
`(*, ctx, backend, executable_ctx) -> PyExecutableBackendResult` receiving an
{obj}`ExecutableContext` and returning a {obj}`PyExecutableBackendResult`. Call
{obj}`executable_backends.create_default_executable` to fall back to the
default executable. Set to `None` to opt out at the toolchain level.
""",
        "data": """
:type: Any

Opaque backend-private data (such as resolved tools and build settings) built
by the toolchain rule and forwarded via `backend.data`.
""",
    },
)
