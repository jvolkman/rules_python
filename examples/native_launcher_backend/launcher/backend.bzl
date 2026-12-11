"""Example PyExecutableBackendInfo toolchain for a native C launcher."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(
    "@rules_python//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load(
    "@rules_python//python/api:executable_backends.bzl",
    "executable_backends",
)

def _resolve_exec_python(executable_ctx):
    if executable_ctx.exec_tools == None:
        exec_runtime = None
    else:
        exec_runtime = executable_ctx.exec_tools.exec_runtime
    if exec_runtime == None:
        fail(
            "native launcher backend requires a rules_python exec_tools " +
            "toolchain with exec_runtime",
        )
    if exec_runtime.interpreter != None:
        return (
            exec_runtime.interpreter,
            depset(
                [exec_runtime.interpreter],
                transitive = [exec_runtime.files],
            ),
        )
    if exec_runtime.interpreter_path:
        return exec_runtime.interpreter_path, depset()
    fail(
        "native launcher backend exec_runtime has neither interpreter nor " +
        "interpreter_path",
    )

def _create_executable(*, ctx, backend, executable_ctx):
    if (
        not backend.data.enabled or
        executable_ctx.is_windows or
        executable_ctx.build_zip_enabled or
        executable_ctx.is_legacy_runtime or
        executable_ctx.is_tool_config
    ):
        return executable_backends.create_default_executable(executable_ctx)

    venv = executable_backends.create_default_venv(executable_ctx)
    if venv == None:
        fail("create_default_venv() unexpectedly returned None")

    if venv.interpreter != None:
        python_binary = executable_backends.runfiles_root_path(
            executable_ctx,
            venv.interpreter.short_path,
        )
    else:
        python_binary = ""
    supports_build_venv = getattr(
        executable_ctx.runtime,
        "supports_build_time_venv",
        False,
    )
    resolve_at_runtime = "0" if supports_build_venv else "1"
    config = {
        "INTERPRETER_ARGS": list(executable_ctx.interpreter_args),
        "INTERPRETER_IS_RUNFILE": (
            "1" if executable_ctx.interpreter_is_runfile else "0"
        ),
        "PYTHON_BINARY": python_binary,
        "PYTHON_BINARY_ACTUAL": executable_ctx.interpreter_path,
        "RECREATE_VENV_AT_RUNTIME": "1" if venv.recreate_at_runtime else "0",
        "RESOLVE_PYTHON_BINARY_AT_RUNTIME": resolve_at_runtime,
        "STAGE2_BOOTSTRAP": executable_backends.runfiles_root_path(
            executable_ctx,
            venv.stage2_bootstrap.short_path,
        ),
        "VENV_REL_SITE_PACKAGES": venv.site_packages_rel,
        "VENV_ROOT": venv.root,
    }

    config_file = ctx.actions.declare_file(
        "_{}_launcher_config.json".format(executable_ctx.base_executable_name),
        sibling = executable_ctx.executable,
    )
    ctx.actions.write(
        output = config_file,
        content = json.encode(config),
    )

    exec_python, exec_python_tools = _resolve_exec_python(executable_ctx)
    args = ctx.actions.args()
    args.add("-I")
    args.add(backend.data.append_config_script)
    args.add(backend.data.launcher_bin)
    args.add(config_file)
    args.add(executable_ctx.executable)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = [
            backend.data.append_config_script,
            backend.data.launcher_bin,
            config_file,
        ],
        outputs = [executable_ctx.executable],
        tools = exec_python_tools,
        mnemonic = "PyNativeLauncher",
        progress_message = "Creating native Python launcher for %{label}",
        toolchain = executable_ctx.exec_tools_toolchain_type,
    )

    return PyExecutableBackendResult(
        venv = venv,
        launcher = None,
    )

def _native_launcher_backend_toolchain_impl(ctx):
    mode = ctx.attr._mode[BuildSettingInfo].value
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(
                    append_config_script = ctx.file._append_config_script,
                    enabled = mode == "native",
                    launcher_bin = ctx.executable._launcher_bin,
                ),
            ),
        ),
    ]

native_launcher_backend_toolchain = rule(
    implementation = _native_launcher_backend_toolchain_impl,
    attrs = {
        "_append_config_script": attr.label(
            default = "//launcher:append_config.py",
            allow_single_file = True,
        ),
        "_launcher_bin": attr.label(
            default = "//launcher:native_launcher",
            executable = True,
            cfg = "target",
        ),
        "_mode": attr.label(
            default = "//launcher:mode",
            providers = [BuildSettingInfo],
        ),
    },
)
