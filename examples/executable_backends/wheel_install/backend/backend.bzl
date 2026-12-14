"""Executable backend installing claimed .whl files into the binary venv."""

load(
    "@rules_python//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load(
    "@rules_python//python/api:executable_backends.bzl",
    "executable_backends",
)
load(":wheel_dep.bzl", "WheelDepInfo")

def _exec_python(executable_ctx):
    exec_runtime = (
        executable_ctx.exec_tools.exec_runtime if executable_ctx.exec_tools != None else None
    )
    if exec_runtime == None:
        fail("wheel_install backend requires exec_tools.exec_runtime")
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
    fail("wheel_install exec_runtime has no interpreter")

def _create_executable(*, ctx, backend, executable_ctx):
    if executable_ctx.build_zip_enabled or executable_ctx.is_legacy_runtime:
        return executable_backends.create_default_executable(executable_ctx)

    whls = [
        entry.whl
        for entry in executable_ctx.extensions.get(WheelDepInfo, depset()).to_list()
    ]
    if not whls:
        return executable_backends.create_default_executable(executable_ctx)

    # Deduplicate by path in deterministic order.
    unique_whls = {w.path: w for w in whls}
    ordered_whls = [unique_whls[p] for p in sorted(unique_whls)]

    site_dir = ctx.actions.declare_directory(
        "_{}_site_packages".format(executable_ctx.base_executable_name),
        sibling = executable_ctx.executable,
    )
    exec_python, exec_python_tools = _exec_python(executable_ctx)
    args = ctx.actions.args()
    args.add("-I")
    args.add(backend.data.installer)
    args.add(site_dir.path)
    args.add_all(ordered_whls)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = [backend.data.installer] + ordered_whls,
        outputs = [site_dir],
        tools = exec_python_tools,
        mnemonic = "PyInstallWheels",
        progress_message = "Installing wheels for %{label}",
        toolchain = executable_ctx.exec_tools_toolchain_type,
    )

    site_import = executable_backends.runfiles_root_path(
        executable_ctx,
        site_dir.short_path,
    )
    imports = depset([site_import], transitive = [executable_ctx.imports])
    venv = executable_backends.create_default_venv(
        executable_ctx,
        imports = imports,
        extra_venv_runfiles = ctx.runfiles([site_dir]),
    )
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = imports,
    )
    return PyExecutableBackendResult(
        venv = venv,
        launcher = launcher,
    )

def _wheel_install_backend_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(installer = ctx.file._installer),
            ),
        ),
    ]

wheel_install_backend_toolchain = rule(
    implementation = _wheel_install_backend_toolchain_impl,
    attrs = {
        "_installer": attr.label(
            default = "//backend:install_wheels.py",
            allow_single_file = True,
        ),
    },
)
