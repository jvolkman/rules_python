"""Synthetic dependency rules and per-mode executable backend toolchains."""

load(
    "//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load("//python:py_info.bzl", "VenvSymlinkKind")
load("//python/api:api.bzl", "py_common")
load("//python/api:executable_backends.bzl", "executable_backends")

_FakeBackendDepInfo = provider(
    doc = "Test extension provider carried in PyInfo.extensions.",
    fields = ["drop_import", "files", "manifest", "package"],
)

def _fake_backend_dep_impl(ctx):
    py_api = py_common.get(ctx)
    builder = py_api.PyInfoBuilder()
    builder.merge_targets(ctx.attr.deps)

    manifest = ctx.file.manifest
    mod_file = ctx.file.mod_file

    import_path = "{}/{}".format(ctx.workspace_name, ctx.attr.import_subpath)
    builder.imports.add(import_path)
    builder.transitive_sources.add(mod_file)

    symlink = builder.add_venv_symlink()
    symlink.set_kind(VenvSymlinkKind.LIB)
    symlink.set_venv_path(mod_file.basename)
    symlink.set_link_to_file(mod_file)
    symlink.set_package(ctx.attr.package_name)
    symlink.files.add(mod_file)

    builder.add_extension(
        _FakeBackendDepInfo,
        _FakeBackendDepInfo(
            package = ctx.attr.package_name,
            drop_import = import_path,
            manifest = manifest,
            files = depset([manifest, mod_file]),
        ),
    )

    runfiles = ctx.runfiles(files = [manifest, mod_file]).merge_all([
        dep[DefaultInfo].default_runfiles
        for dep in ctx.attr.deps
    ])
    return [
        DefaultInfo(
            files = depset([manifest, mod_file]),
            runfiles = runfiles,
        ),
        builder.build(),
    ]

fake_backend_dep = rule(
    implementation = _fake_backend_dep_impl,
    attrs = {
        "deps": attr.label_list(),
        "import_subpath": attr.string(mandatory = True),
        "manifest": attr.label(allow_single_file = True, mandatory = True),
        "mod_file": attr.label(allow_single_file = True, mandatory = True),
        "package_name": attr.string(mandatory = True),
    } | py_common.API_ATTRS,
)

def _unclaimed_venv_dep_impl(ctx):
    py_api = py_common.get(ctx)
    builder = py_api.PyInfoBuilder()
    mod_file = ctx.file.mod_file
    import_path = "{}/{}".format(ctx.workspace_name, ctx.attr.import_subpath)
    builder.imports.add(import_path)
    builder.transitive_sources.add(mod_file)

    symlink = builder.add_venv_symlink()
    symlink.set_kind(VenvSymlinkKind.LIB)
    symlink.set_venv_path(mod_file.basename)
    symlink.set_link_to_file(mod_file)
    symlink.set_package(ctx.attr.package_name)
    symlink.files.add(mod_file)

    return [
        DefaultInfo(
            files = depset([mod_file]),
            runfiles = ctx.runfiles(files = [mod_file]),
        ),
        builder.build(),
    ]

unclaimed_venv_dep = rule(
    implementation = _unclaimed_venv_dep_impl,
    attrs = {
        "import_subpath": attr.string(mandatory = True),
        "mod_file": attr.label(allow_single_file = True, mandatory = True),
        "package_name": attr.string(mandatory = True),
    } | py_common.API_ATTRS,
)

def _matching_entries(executable_ctx):
    return executable_ctx.extensions.get(
        _FakeBackendDepInfo,
        depset(),
    ).to_list()

def _filter_claimed(executable_ctx, entries):
    drop_imports = {e.drop_import: True for e in entries}
    drop_packages = {e.package: True for e in entries}
    kept_imports = depset([
        imp
        for imp in executable_ctx.imports.to_list()
        if imp not in drop_imports
    ])
    kept_symlinks = depset([
        s
        for s in executable_ctx.venv_symlinks.to_list()
        if s.package not in drop_packages
    ])
    return kept_imports, kept_symlinks, sorted(drop_imports.keys())

def _run_planner(ctx, *, backend, executable_ctx, entries, payload, plan_file):
    exec_runtime = None
    if executable_ctx.exec_tools != None:
        exec_runtime = executable_ctx.exec_tools.exec_runtime
    planner = backend.data.planner
    has_exec_runtime = bool(
        exec_runtime != None and
        (exec_runtime.interpreter != None or exec_runtime.interpreter_path),
    )
    if has_exec_runtime:
        args = ctx.actions.args()
        args.add(planner)
        args.add(payload)
        args.add(plan_file)
        if exec_runtime.interpreter != None:
            action_exe = exec_runtime.interpreter
            extra_tools = depset(
                [exec_runtime.interpreter],
                transitive = [exec_runtime.files],
            )
        else:
            action_exe = exec_runtime.interpreter_path
            extra_tools = depset()
        ctx.actions.run(
            executable = action_exe,
            arguments = [args],
            inputs = depset(
                direct = [planner],
                transitive = [e.files for e in entries],
            ),
            tools = extra_tools,
            outputs = [plan_file],
            toolchain = executable_ctx.exec_tools_toolchain_type,
            mnemonic = "TestBackendMakePlan",
        )
    else:
        ctx.actions.write(output = plan_file, content = payload)

def _posix_py_cmd(executable_ctx, venv):
    use_venv_interp = (
        venv != None and
        venv.interpreter != None and
        not venv.recreate_at_runtime
    )
    if use_venv_interp:
        interp_rf = executable_backends.runfiles_root_path(
            executable_ctx,
            venv.interpreter.short_path,
        )
        return '"$RF/{}"'.format(interp_rf)
    if executable_ctx.interpreter_is_runfile:
        return '"$RF/{}"'.format(executable_ctx.interpreter_path)
    return "'{}'".format(executable_ctx.interpreter_path)

# Mode 1: Custom stage-1 launcher + default venv (POSIX-only; falls back on
# Windows).
def _custom_launcher_cb(*, ctx, backend, executable_ctx):
    if (
        executable_ctx.build_zip_enabled or
        executable_ctx.is_legacy_runtime or
        executable_ctx.is_windows
    ):
        return executable_backends.create_default_executable(executable_ctx)
    entries = _matching_entries(executable_ctx)
    if not entries:
        return executable_backends.create_default_executable(executable_ctx)

    kept_imports, kept_symlinks, dropped_imports = _filter_claimed(
        executable_ctx,
        entries,
    )
    plan_file = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".backend_plan.json",
        sibling = executable_ctx.executable,
    )
    venv = executable_backends.create_default_venv(
        executable_ctx,
        imports = kept_imports,
        venv_symlinks = kept_symlinks,
        extra_venv_runfiles = ctx.runfiles([plan_file]),
    )
    payload = json.encode(struct(
        packages = [e.package for e in entries],
        dropped_imports = dropped_imports,
        venv_root = venv.root,
        venv_site_packages = venv.site_packages_rel,
        bin_dir = venv.bin_dir,
        include_dir = venv.include_dir,
    ))
    _run_planner(
        ctx,
        backend = backend,
        executable_ctx = executable_ctx,
        entries = entries,
        payload = payload,
        plan_file = plan_file,
    )

    plan_rf = executable_backends.runfiles_root_path(
        executable_ctx,
        plan_file.short_path,
    )
    stage2_rf = executable_backends.runfiles_root_path(
        executable_ctx,
        venv.stage2_bootstrap.short_path,
    )
    marker_file = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".backend_marker.txt",
        sibling = executable_ctx.executable,
    )
    ctx.actions.write(marker_file, "custom_launcher\n")

    ctx.actions.expand_template(
        template = backend.data.posix_tpl,
        output = executable_ctx.executable,
        substitutions = {
            "%plan_rf%": plan_rf,
            "%py_cmd%": _posix_py_cmd(executable_ctx, venv),
            "%stage2_rf%": stage2_rf,
        },
        is_executable = True,
    )

    return PyExecutableBackendResult(
        venv = venv,
        extra_runfiles = ctx.runfiles([marker_file]),
        extra_default_outputs = depset([marker_file]),
        output_groups = {"test_backend_plan": depset([plan_file])},
    )

def _custom_launcher_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _custom_launcher_cb,
                data = struct(
                    planner = ctx.file._planner,
                    posix_tpl = ctx.file._posix_tpl,
                ),
            ),
        ),
    ]

custom_launcher_backend_toolchain = rule(
    implementation = _custom_launcher_toolchain_impl,
    attrs = {
        "_planner": attr.label(
            default = "//tests/executable_backend:test_planner.py",
            allow_single_file = True,
        ),
        "_posix_tpl": attr.label(
            default = "//tests/executable_backend:custom_launcher.sh.tpl",
            allow_single_file = True,
        ),
    },
)

# Mode 2: Custom venv + default launcher (reuses stock stage-1 and legacy zip).
def _custom_venv_default_launcher_cb(*, ctx, backend, executable_ctx):
    entries = _matching_entries(executable_ctx)
    if not entries:
        return executable_backends.create_default_executable(executable_ctx)
    kept_imports, kept_symlinks, dropped_imports = _filter_claimed(
        executable_ctx,
        entries,
    )
    plan_file = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".backend_plan.json",
        sibling = executable_ctx.executable,
    )
    venv = executable_backends.create_default_venv(
        executable_ctx,
        imports = kept_imports,
        venv_symlinks = kept_symlinks,
        extra_venv_runfiles = ctx.runfiles([plan_file]),
    )
    payload = json.encode(struct(
        packages = [e.package for e in entries],
        dropped_imports = dropped_imports,
    ))
    _run_planner(
        ctx,
        backend = backend,
        executable_ctx = executable_ctx,
        entries = entries,
        payload = payload,
        plan_file = plan_file,
    )
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = kept_imports,
    )
    return PyExecutableBackendResult(
        venv = venv,
        launcher = launcher,
        output_groups = {"test_backend_plan": depset([plan_file])},
    )

def _custom_venv_default_launcher_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _custom_venv_default_launcher_cb,
                data = struct(planner = ctx.file._planner),
            ),
        ),
    ]

custom_venv_default_launcher_backend_toolchain = rule(
    implementation = _custom_venv_default_launcher_toolchain_impl,
    attrs = {
        "_planner": attr.label(
            default = "//tests/executable_backend:test_planner.py",
            allow_single_file = True,
        ),
    },
)

# Mode 3: Add-on only (stock venv + stock launcher + extra outputs).
def _addon_only_cb(*, ctx, backend, executable_ctx):
    _ = backend  # @unused
    default = executable_backends.create_default_executable(executable_ctx)
    if not _matching_entries(executable_ctx):
        return default
    addon_file = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".addon.txt",
        sibling = executable_ctx.executable,
    )
    ctx.actions.write(addon_file, "addon_only\n")
    return PyExecutableBackendResult(
        venv = default.venv,
        launcher = default.launcher,
        extra_runfiles = ctx.runfiles([addon_file]),
        output_groups = {"test_addon": depset([addon_file])},
    )

def _addon_only_toolchain_impl(ctx):
    _ = ctx  # @unused
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _addon_only_cb,
            ),
        ),
    ]

addon_only_backend_toolchain = rule(
    implementation = _addon_only_toolchain_impl,
)

# Mode 4: Full replacement (venv = None, skips default venv/stage2/zip).
def _full_replacement_cb(*, ctx, backend, executable_ctx):
    if executable_ctx.is_windows:
        return executable_backends.create_default_executable(executable_ctx)
    entries = _matching_entries(executable_ctx)
    if not entries:
        return executable_backends.create_default_executable(executable_ctx)

    info_file = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".full_replacement.json",
        sibling = executable_ctx.executable,
    )
    ctx.actions.write(
        output = info_file,
        content = json.encode(struct(
            packages = [e.package for e in entries],
            has_app_runfiles = executable_ctx.app_runfiles != None,
            interpreter_is_runfile = executable_ctx.interpreter_is_runfile,
        )),
    )

    main_rf = executable_backends.runfiles_root_path(
        executable_ctx,
        executable_ctx.main_py.short_path,
    )
    ctx.actions.expand_template(
        template = backend.data.posix_tpl,
        output = executable_ctx.executable,
        substitutions = {
            "%main_rf%": main_rf,
            "%py_cmd%": _posix_py_cmd(executable_ctx, None),
            "%workspace_name%": ctx.workspace_name,
        },
        is_executable = True,
    )

    return PyExecutableBackendResult(
        extra_runfiles = ctx.runfiles([info_file]),
        output_groups = {"test_full_replacement": depset([info_file])},
    )

def _full_replacement_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _full_replacement_cb,
                data = struct(
                    posix_tpl = ctx.file._posix_tpl,
                ),
            ),
        ),
    ]

full_replacement_backend_toolchain = rule(
    implementation = _full_replacement_toolchain_impl,
    attrs = {
        "_posix_tpl": attr.label(
            default = "//tests/executable_backend:full_replacement.sh.tpl",
            allow_single_file = True,
        ),
    },
)

# Mode 5: Explicit fallback calling create_default_executable.
def _noop_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    return executable_backends.create_default_executable(executable_ctx)

def _noop_toolchain_impl(ctx):
    _ = ctx  # @unused
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _noop_cb,
            ),
        ),
    ]

noop_backend_toolchain = rule(implementation = _noop_toolchain_impl)

# Mode 6: Legacy runtime custom imports via create_default_launcher(venv=None).
def _legacy_custom_imports_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    venv = executable_backends.create_default_venv(executable_ctx)
    custom_imports = depset(["custom_legacy_import_root"])
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = custom_imports,
    )
    return PyExecutableBackendResult(venv = venv, launcher = launcher)

def _legacy_custom_imports_toolchain_impl(ctx):
    _ = ctx  # @unused
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _legacy_custom_imports_cb,
            ),
        ),
    ]

legacy_custom_imports_backend_toolchain = rule(
    implementation = _legacy_custom_imports_toolchain_impl,
)

# Mode 7: Target-config-gated backend depending on a cfg="exec" py_binary tool.
def _gated_py_binary_tool_cb(*, ctx, backend, executable_ctx):
    default = executable_backends.create_default_executable(executable_ctx)
    marker = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".gated_marker.txt",
        sibling = executable_ctx.executable,
    )
    args = ctx.actions.args()
    args.add("gated_ok")
    args.add(marker)
    ctx.actions.run(
        executable = backend.data.tool,
        arguments = [args],
        outputs = [marker],
        mnemonic = "TestGatedPyBinaryTool",
        toolchain = executable_ctx.executable_backend_toolchain_type,
    )
    return PyExecutableBackendResult(
        venv = default.venv,
        launcher = default.launcher,
        extra_runfiles = ctx.runfiles([marker]),
        output_groups = {"test_gated_marker": depset([marker])},
    )

def _gated_py_binary_tool_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _gated_py_binary_tool_cb,
                data = struct(tool = ctx.attr._tool[DefaultInfo].files_to_run),
            ),
        ),
    ]

gated_py_binary_tool_backend_toolchain = rule(
    implementation = _gated_py_binary_tool_toolchain_impl,
    attrs = {
        "_tool": attr.label(
            default = "//tests/executable_backend:gated_tool",
            cfg = "exec",
            executable = True,
        ),
    },
)

# Negative-test callbacks for validation error coverage.
def _return_none_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend, executable_ctx  # @unused
    return None

def _bad_result_type_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend, executable_ctx  # @unused
    return "not_a_result"

def _lookalike_result_struct_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend, executable_ctx  # @unused
    return struct(
        extra_default_outputs = None,
        extra_runfiles = None,
        launcher = None,
        output_groups = None,
        venv = None,
    )

def _unknown_result_field_cb(*, ctx, backend, executable_ctx):
    _ = backend, executable_ctx  # @unused
    return PyExecutableBackendResult(extra_runfile = ctx.runfiles())

def _bad_extra_default_outputs_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend, executable_ctx  # @unused
    return PyExecutableBackendResult(extra_default_outputs = [])

def _reserved_output_group_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend, executable_ctx  # @unused
    return PyExecutableBackendResult(
        output_groups = {"compilation_outputs": depset()},
    )

def _default_launcher_none_venv_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = None,
    )
    return PyExecutableBackendResult(launcher = launcher)

def _launcher_venv_mismatch_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    venv = executable_backends.create_default_venv(executable_ctx)
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
    )
    return PyExecutableBackendResult(venv = None, launcher = launcher)

def _double_create_venv_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    executable_backends.create_default_venv(executable_ctx)
    venv = executable_backends.create_default_venv(executable_ctx)
    return PyExecutableBackendResult(venv = venv)

def _double_create_launcher_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    venv = executable_backends.create_default_venv(executable_ctx)
    executable_backends.create_default_launcher(executable_ctx, venv = venv)
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
    )
    return PyExecutableBackendResult(venv = venv, launcher = launcher)

def _dropped_created_venv_cb(*, ctx, backend, executable_ctx):
    _ = backend  # @unused
    executable_backends.create_default_venv(executable_ctx)
    ctx.actions.write(
        executable_ctx.executable,
        "#!/bin/sh\n",
        is_executable = True,
    )
    return PyExecutableBackendResult(venv = None)

def _dropped_created_launcher_cb(*, ctx, backend, executable_ctx):
    _ = ctx, backend  # @unused
    venv = executable_backends.create_default_venv(executable_ctx)
    executable_backends.create_default_launcher(executable_ctx, venv = venv)
    return PyExecutableBackendResult(venv = venv, launcher = None)

_ERROR_CALLBACKS = {
    "bad_extra_default_outputs": _bad_extra_default_outputs_cb,
    "bad_result_type": _bad_result_type_cb,
    "default_launcher_none_venv": _default_launcher_none_venv_cb,
    "double_create_launcher": _double_create_launcher_cb,
    "double_create_venv": _double_create_venv_cb,
    "dropped_created_launcher": _dropped_created_launcher_cb,
    "dropped_created_venv": _dropped_created_venv_cb,
    "launcher_venv_mismatch": _launcher_venv_mismatch_cb,
    "lookalike_result_struct": _lookalike_result_struct_cb,
    "reserved_output_group": _reserved_output_group_cb,
    "return_none": _return_none_cb,
    "unknown_result_field": _unknown_result_field_cb,
}

def _error_backend_toolchain_impl(ctx):
    case = ctx.attr.case
    if case == "missing_toolchain_field":
        return [platform_common.ToolchainInfo()]
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _ERROR_CALLBACKS[case],
            ),
        ),
    ]

error_backend_toolchain = rule(
    implementation = _error_backend_toolchain_impl,
    attrs = {
        "case": attr.string(
            mandatory = True,
            values = sorted(
                _ERROR_CALLBACKS.keys() + ["missing_toolchain_field"],
            ),
        ),
    },
)
