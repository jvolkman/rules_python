"""Example PyExecutableBackendInfo toolchain packaging py_binary via PEX or shiv."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(
    "@rules_python//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load("@rules_python//python:py_info.bzl", "PyInfo", "VenvSymlinkKind")
load(
    "@rules_python//python/api:executable_backends.bzl",
    "executable_backends",
)

def _shell_quote(arg):
    return "'" + arg.replace("'", "'\"'\"'") + "'"

def _file_record(f, executable_ctx, rf_override = None):
    return {
        "exec_path": f.path,
        "is_dir": f.is_directory,
        "rf_path": (
            rf_override if rf_override != None else executable_backends.runfiles_root_path(
                executable_ctx,
                f.short_path,
            )
        ),
    }

def _resolve_entry(ctx, executable_ctx, import_roots):
    if executable_ctx.main_module:
        return "module", executable_ctx.main_module
    if executable_ctx.main_py == None:
        fail("packager backend requires main_py or main_module on {}".format(
            ctx.label,
        ))
    main_rf = executable_backends.runfiles_root_path(
        executable_ctx,
        executable_ctx.main_py.short_path,
    )
    ws_prefix = ctx.workspace_name + "/"
    if main_rf.startswith(ws_prefix):
        return "script", main_rf[len(ws_prefix):]
    for root in import_roots:
        root_prefix = root.rstrip("/") + "/"
        if main_rf.startswith(root_prefix):
            return "script", main_rf[len(root_prefix):]
    fail(
        "packager backend could not map main_py {} under workspace {} or imports".format(
            main_rf,
            ctx.workspace_name,
        ),
    )

def _collect_site_inputs(ctx, executable_ctx, import_roots):
    input_depsets = []
    venv_entries = []
    for entry in executable_ctx.venv_symlinks.to_list():
        if entry.kind != VenvSymlinkKind.LIB:
            continue
        input_depsets.append(entry.files)
        link_to_file = None
        if entry.link_to_file != None:
            input_depsets.append(depset([entry.link_to_file]))
            link_to_file = _file_record(entry.link_to_file, executable_ctx)
        venv_entries.append({
            "files": [
                _file_record(f, executable_ctx)
                for f in entry.files.to_list()
            ],
            "link_to_file": link_to_file,
            "link_to_path": entry.link_to_path,
            "venv_path": entry.venv_path,
        })

    import_runfiles = []
    if import_roots:
        import_prefixes = [r.rstrip("/") + "/" for r in import_roots]
        matched_import_files = []
        for f in executable_ctx.app_runfiles.files.to_list():
            rf = executable_backends.runfiles_root_path(
                executable_ctx,
                f.short_path,
            )
            if any([rf.startswith(p) for p in import_prefixes]):
                matched_import_files.append(f)
                import_runfiles.append(_file_record(f, executable_ctx, rf))
        for sym in executable_ctx.app_runfiles.symlinks.to_list():
            rf = ctx.workspace_name + "/" + sym.path
            if any([rf.startswith(p) for p in import_prefixes]):
                matched_import_files.append(sym.target_file)
                import_runfiles.append(
                    _file_record(sym.target_file, executable_ctx, rf),
                )
        for sym in executable_ctx.app_runfiles.root_symlinks.to_list():
            rf = sym.path
            if any([rf.startswith(p) for p in import_prefixes]):
                matched_import_files.append(sym.target_file)
                import_runfiles.append(
                    _file_record(sym.target_file, executable_ctx, rf),
                )
        if matched_import_files:
            input_depsets.append(depset(matched_import_files))

    source_depsets = [depset(ctx.files.srcs)]
    if executable_ctx.main_py != None:
        source_depsets.append(depset([executable_ctx.main_py]))
    for dep in ctx.attr.deps:
        if PyInfo in dep:
            source_depsets.append(dep[PyInfo].transitive_sources)
    sources_depset = depset(transitive = source_depsets)
    input_depsets.append(sources_depset)
    source_files = [
        _file_record(f, executable_ctx)
        for f in sources_depset.to_list()
    ]

    return (
        depset(transitive = input_depsets),
        venv_entries,
        import_runfiles,
        source_files,
    )

def _create_executable(*, ctx, backend, executable_ctx):
    packager = backend.data.packager
    mode = backend.data.mode
    if (
        packager == "none" or
        executable_ctx.is_windows or
        executable_ctx.build_zip_enabled or
        executable_ctx.is_legacy_runtime
    ):
        return executable_backends.create_default_executable(executable_ctx)

    import_roots = sorted(executable_ctx.imports.to_list())
    entry_mode, entry_target = _resolve_entry(ctx, executable_ctx, import_roots)
    site_inputs, venv_entries, import_runfiles, source_files = (
        _collect_site_inputs(ctx, executable_ctx, import_roots)
    )

    base = executable_ctx.base_executable_name
    manifest_file = ctx.actions.declare_file(
        "_{}_site_manifest.json".format(base),
        sibling = executable_ctx.executable,
    )
    site_tree = ctx.actions.declare_directory(
        "_{}_site".format(base),
        sibling = executable_ctx.executable,
    )
    manifest = {
        "import_roots": import_roots,
        "import_runfiles": import_runfiles,
        "shiv_entry": (
            {"mode": entry_mode, "target": entry_target} if packager == "shiv" else None
        ),
        "source_files": source_files,
        "venv_entries": venv_entries,
        "workspace_name": ctx.workspace_name,
    }
    ctx.actions.write(
        output = manifest_file,
        content = json.encode(manifest),
    )

    assemble_args = ctx.actions.args()
    assemble_args.add(manifest_file)
    assemble_args.add(site_tree.path)
    ctx.actions.run(
        executable = backend.data.assemble_tool,
        arguments = [assemble_args],
        inputs = depset(
            [manifest_file],
            transitive = [site_inputs],
        ),
        outputs = [site_tree],
        mnemonic = "PyAssembleSiteTree",
        progress_message = "Assembling site tree for %{label}",
        toolchain = executable_ctx.executable_backend_toolchain_type,
    )

    ext = "pex" if packager == "pex" else "pyz"
    packaged_app = ctx.actions.declare_file(
        "{}.{}".format(base, ext),
        sibling = executable_ctx.executable,
    )

    if packager == "pex":
        pex_args = ctx.actions.args()
        pex_args.add(backend.data.pex_tool)
        pex_args.add(site_tree.path)
        pex_args.add(entry_mode)
        pex_args.add(entry_target)
        pex_args.add(packaged_app)
        ctx.actions.run(
            executable = backend.data.build_pex_tool,
            arguments = [pex_args],
            inputs = [
                backend.data.pex_tool,
                site_tree,
            ],
            outputs = [packaged_app],
            mnemonic = "PyPackagePex",
            progress_message = "Packaging PEX for %{label}",
            toolchain = executable_ctx.executable_backend_toolchain_type,
        )
    else:
        shiv_args = ctx.actions.args()
        shiv_args.add(backend.data.shiv_whl)
        shiv_args.add(backend.data.click_whl)
        shiv_args.add(site_tree.path)
        shiv_args.add(packaged_app)
        ctx.actions.run(
            executable = backend.data.build_shiv_tool,
            arguments = [shiv_args],
            inputs = [
                backend.data.shiv_whl,
                backend.data.click_whl,
                site_tree,
            ],
            outputs = [packaged_app],
            mnemonic = "PyPackageShiv",
            progress_message = "Packaging shiv zipapp for %{label}",
            toolchain = executable_ctx.executable_backend_toolchain_type,
        )

    output_groups = {"packaged_app": depset([packaged_app])}

    if mode == "addon":
        default = executable_backends.create_default_executable(executable_ctx)
        return PyExecutableBackendResult(
            venv = default.venv,
            launcher = default.launcher,
            output_groups = output_groups,
        )

    interp_args_str = "".join([
        " " + _shell_quote(a)
        for a in executable_ctx.interpreter_args
    ])
    ctx.actions.expand_template(
        template = backend.data.launcher_tpl,
        output = executable_ctx.executable,
        substitutions = {
            "%artifact_rf%": executable_backends.runfiles_root_path(
                executable_ctx,
                packaged_app.short_path,
            ),
            "%interpreter_args%": interp_args_str,
            "%interpreter_is_runfile%": (
                "1" if executable_ctx.interpreter_is_runfile else "0"
            ),
            "%interpreter_path%": executable_ctx.interpreter_path,
            "%packager%": packager,
        },
        is_executable = True,
    )
    return PyExecutableBackendResult(
        extra_default_outputs = depset([packaged_app]),
        output_groups = output_groups,
    )

def _packager_backend_toolchain_impl(ctx):
    packager = ctx.attr._packager[BuildSettingInfo].value
    mode = ctx.attr._mode[BuildSettingInfo].value
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(
                    assemble_tool = ctx.attr._assemble_tool[DefaultInfo].files_to_run,
                    build_pex_tool = ctx.attr._build_pex_tool[DefaultInfo].files_to_run,
                    build_shiv_tool = ctx.attr._build_shiv_tool[DefaultInfo].files_to_run,
                    click_whl = ctx.file._click_whl,
                    launcher_tpl = ctx.file._launcher_tpl,
                    mode = mode,
                    packager = packager,
                    pex_tool = ctx.file._pex_tool,
                    shiv_whl = ctx.file._shiv_whl,
                ),
            ),
        ),
    ]

packager_backend_toolchain = rule(
    implementation = _packager_backend_toolchain_impl,
    attrs = {
        "_assemble_tool": attr.label(
            default = "//packager:assemble_site_tool",
            cfg = "exec",
            executable = True,
        ),
        "_build_pex_tool": attr.label(
            default = "//packager:build_pex_tool",
            cfg = "exec",
            executable = True,
        ),
        "_build_shiv_tool": attr.label(
            default = "//packager:build_shiv_tool",
            cfg = "exec",
            executable = True,
        ),
        "_click_whl": attr.label(
            default = "@click_whl//file",
            allow_single_file = True,
        ),
        "_launcher_tpl": attr.label(
            default = "//packager:launcher.sh.tpl",
            allow_single_file = True,
        ),
        "_mode": attr.label(
            default = "//packager:mode",
            providers = [BuildSettingInfo],
        ),
        "_packager": attr.label(
            default = "//packager:packager",
            providers = [BuildSettingInfo],
        ),
        "_pex_tool": attr.label(
            default = "@pex_tool//file",
            allow_single_file = True,
        ),
        "_shiv_whl": attr.label(
            default = "@shiv_whl//file",
            allow_single_file = True,
        ),
    },
)
