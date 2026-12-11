"""Executable backend merging opaque directory-wheel outputs into one tree."""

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
load(":dir_wheel.bzl", "BACKEND_DATA_KIND")

def _resolve_exec_python(executable_ctx):
    if executable_ctx.exec_tools == None:
        exec_runtime = None
    else:
        exec_runtime = executable_ctx.exec_tools.exec_runtime
    if exec_runtime == None:
        fail(
            "dir_wheel backend requires a rules_python exec_tools toolchain " +
            "with exec_runtime",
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
        "dir_wheel backend exec_runtime has neither interpreter nor " +
        "interpreter_path",
    )

def _create_executable(*, ctx, backend, executable_ctx):
    if (
        not backend.data.enabled or
        executable_ctx.build_zip_enabled or
        executable_ctx.is_legacy_runtime
    ):
        return executable_backends.create_default_executable(executable_ctx)

    claimed = [
        entry
        for entry in executable_ctx.backend_data.to_list()
        if entry.kind == BACKEND_DATA_KIND
    ]
    if not claimed:
        return executable_backends.create_default_executable(executable_ctx)

    drop_imports = {entry.data.import_root: True for entry in claimed}
    kept_imports = [
        imp
        for imp in executable_ctx.imports.to_list()
        if imp not in drop_imports
    ]

    base = executable_ctx.base_executable_name
    merged_site = ctx.actions.declare_directory(
        "_{}_merged_site".format(base),
        sibling = executable_ctx.executable,
    )
    manifest_file = ctx.actions.declare_file(
        "_{}_merged_wheels.json".format(base),
        sibling = executable_ctx.executable,
    )

    merged_import_root = executable_backends.runfiles_root_path(
        executable_ctx,
        merged_site.short_path,
    )
    final_imports = depset(kept_imports + [merged_import_root])

    venv = executable_backends.create_default_venv(
        executable_ctx,
        imports = final_imports,
        extra_venv_runfiles = ctx.runfiles([merged_site]),
    )

    manifest = {
        "wheels": [
            {
                "dir": entry.data.dir.path,
                "package": entry.data.package,
                "version": entry.data.version,
            }
            for entry in claimed
        ],
    }
    ctx.actions.write(
        output = manifest_file,
        content = json.encode(manifest),
    )

    exec_python, exec_python_tools = _resolve_exec_python(executable_ctx)
    args = ctx.actions.args()
    args.add("-I")
    args.add(backend.data.merge_script)
    args.add(manifest_file)
    args.add(merged_site.path)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = depset(
            direct = [backend.data.merge_script, manifest_file],
            transitive = [entry.files for entry in claimed],
        ),
        outputs = [merged_site],
        tools = exec_python_tools,
        mnemonic = "PyMergeDirWheels",
        progress_message = "Merging directory wheels for %{label}",
        toolchain = executable_ctx.exec_tools_toolchain_type,
    )

    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = final_imports,
    )
    return PyExecutableBackendResult(
        venv = venv,
        launcher = launcher,
        output_groups = {"merged_site_packages": depset([merged_site])},
    )

def _dir_wheel_backend_toolchain_impl(ctx):
    mode = ctx.attr._mode[BuildSettingInfo].value
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(
                    enabled = mode == "merge",
                    merge_script = ctx.file._merge_script,
                ),
            ),
        ),
    ]

dir_wheel_backend_toolchain = rule(
    implementation = _dir_wheel_backend_toolchain_impl,
    attrs = {
        "_merge_script": attr.label(
            default = "//backend:merge_wheels.py",
            allow_single_file = True,
        ),
        "_mode": attr.label(
            default = "//backend:mode",
            providers = [BuildSettingInfo],
        ),
    },
)
