"""Executable backend replacing py_library imports roots with an O(1) index."""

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

def _exec_python(executable_ctx):
    exec_runtime = (
        executable_ctx.exec_tools.exec_runtime if executable_ctx.exec_tools != None else None
    )
    if exec_runtime == None:
        fail("import_index backend requires exec_tools.exec_runtime")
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
    fail("import_index exec_runtime has no interpreter")

def _collect_app_files(ctx, executable_ctx):
    records = []
    dir_inputs = []
    for f in executable_ctx.app_runfiles.files.to_list():
        rf_path = executable_backends.runfiles_root_path(
            executable_ctx,
            f.short_path,
        )
        records.append({
            "exec_path": f.path,
            "is_dir": f.is_directory,
            "rf_path": rf_path,
        })
        if f.is_directory:
            dir_inputs.append(f)
    for sym in executable_ctx.app_runfiles.symlinks.to_list():
        records.append({
            "exec_path": sym.target_file.path,
            "is_dir": sym.target_file.is_directory,
            "rf_path": ctx.workspace_name + "/" + sym.path,
        })
        if sym.target_file.is_directory:
            dir_inputs.append(sym.target_file)
    for sym in executable_ctx.app_runfiles.root_symlinks.to_list():
        records.append({
            "exec_path": sym.target_file.path,
            "is_dir": sym.target_file.is_directory,
            "rf_path": sym.path,
        })
        if sym.target_file.is_directory:
            dir_inputs.append(sym.target_file)
    return records, dir_inputs

def _create_executable(*, ctx, backend, executable_ctx):
    if (
        not backend.data.enabled or
        executable_ctx.build_zip_enabled or
        executable_ctx.is_legacy_runtime
    ):
        return executable_backends.create_default_executable(executable_ctx)

    # Index all extra py_library(imports = [...]) roots, keeping only the
    # workspace root itself on sys.path (or empty if absent).
    ws_root = ctx.workspace_name
    all_imports = executable_ctx.imports.to_list()
    extra_roots = [imp for imp in all_imports if imp != ws_root]
    if not extra_roots:
        return executable_backends.create_default_executable(executable_ctx)

    kept_imports = depset([ws_root] if ws_root in all_imports else [])

    base = executable_ctx.base_executable_name
    manifest_file = ctx.actions.declare_file(
        "_{}_import_index_manifest.json".format(base),
        sibling = executable_ctx.executable,
    )
    index_file = ctx.actions.declare_file(
        "_{}_import_index.json".format(base),
        sibling = executable_ctx.executable,
    )

    records, dir_inputs = _collect_app_files(ctx, executable_ctx)
    ctx.actions.write(
        output = manifest_file,
        content = json.encode({
            "files": records,
            "import_roots": extra_roots,
        }),
    )

    exec_python, exec_python_tools = _exec_python(executable_ctx)
    args = ctx.actions.args()
    args.add("-I")
    args.add(backend.data.builder)
    args.add(manifest_file)
    args.add(index_file)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = [backend.data.builder, manifest_file] + dir_inputs,
        outputs = [index_file],
        tools = exec_python_tools,
        mnemonic = "PyBuildImportIndex",
        progress_message = "Building Python import index for %{label}",
        toolchain = executable_ctx.exec_tools_toolchain_type,
    )

    venv = executable_backends.create_default_venv(
        executable_ctx,
        imports = kept_imports,
    )
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = kept_imports,
    )

    site_prefix = "{}/{}".format(venv.root, venv.site_packages_rel)
    index_runfiles = ctx.runfiles(
        root_symlinks = {
            site_prefix + "/_bazel_import_index.json": index_file,
            site_prefix + "/_bazel_import_index.py": backend.data.runtime_py,
            site_prefix + "/zzz_import_index.pth": backend.data.pth_file,
        },
    )

    return PyExecutableBackendResult(
        venv = venv,
        launcher = launcher,
        extra_runfiles = index_runfiles,
        output_groups = {"import_index": depset([index_file])},
    )

def _import_index_backend_toolchain_impl(ctx):
    mode = ctx.attr._mode[BuildSettingInfo].value
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(
                    builder = ctx.file._builder,
                    enabled = mode == "indexed",
                    pth_file = ctx.file._pth_file,
                    runtime_py = ctx.file._runtime_py,
                ),
            ),
        ),
    ]

import_index_backend_toolchain = rule(
    implementation = _import_index_backend_toolchain_impl,
    attrs = {
        "_builder": attr.label(
            default = "//backend:build_index.py",
            allow_single_file = True,
        ),
        "_mode": attr.label(
            default = "//backend:mode",
            providers = [BuildSettingInfo],
        ),
        "_pth_file": attr.label(
            default = "//backend:import_index.pth",
            allow_single_file = True,
        ),
        "_runtime_py": attr.label(
            default = "//backend:import_index_runtime.py",
            allow_single_file = True,
        ),
    },
)
