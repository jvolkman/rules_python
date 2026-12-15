"""Dependency rule unpacking a wheel into an opaque directory output."""

load("@bazel_skylib//lib:paths.bzl", "paths")
load("@rules_python//python/api:api.bzl", "py_common")

DirWheelInfo = provider(
    doc = "Unpacked directory wheel metadata carried in PyInfo.extensions.",
    fields = ["dir", "import_root", "package", "version"],
)
_EXEC_TOOLS_TOOLCHAIN_TYPE = "@rules_python//python:exec_tools_toolchain_type"

def _runfiles_root_path(ctx, short_path):
    if short_path.startswith("../"):
        return short_path[3:]
    return paths.normalize("{}/{}".format(ctx.workspace_name, short_path))

def _resolve_exec_python(ctx):
    tc = ctx.toolchains[_EXEC_TOOLS_TOOLCHAIN_TYPE]
    exec_runtime = tc.exec_tools.exec_runtime if tc != None else None
    if exec_runtime == None:
        fail("dir_wheel_library requires rules_python exec_tools toolchain")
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
    fail("exec_runtime has neither interpreter nor interpreter_path")

def _dir_wheel_library_impl(ctx):
    out_dir = ctx.actions.declare_directory(ctx.label.name + "_unpacked")
    exec_python, exec_tools = _resolve_exec_python(ctx)

    args = ctx.actions.args()
    args.add("-I")
    args.add(ctx.file._unpack_script)
    args.add(ctx.file.wheel)
    args.add(out_dir.path)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = [ctx.file._unpack_script, ctx.file.wheel],
        outputs = [out_dir],
        tools = exec_tools,
        mnemonic = "PyUnpackDirWheel",
        progress_message = "Unpacking directory wheel %{label}",
        toolchain = _EXEC_TOOLS_TOOLCHAIN_TYPE,
    )

    dir_rf = _runfiles_root_path(ctx, out_dir.short_path)
    import_root = paths.join(dir_rf, "site-packages")

    py_api = py_common.get(ctx)
    builder = py_api.PyInfoBuilder()
    builder.merge_targets(ctx.attr.deps)

    # Emit a normal import root so targets still work under stock rules_python
    # when the backend is disabled or bypassed.
    builder.imports.add(import_root)
    builder.add_extension(
        DirWheelInfo,
        DirWheelInfo(
            dir = out_dir,
            import_root = import_root,
            package = ctx.attr.package,
            version = ctx.attr.version,
        ),
    )

    runfiles = ctx.runfiles([out_dir]).merge_all([
        dep[DefaultInfo].default_runfiles
        for dep in ctx.attr.deps
    ])
    return [
        DefaultInfo(
            files = depset([out_dir]),
            runfiles = runfiles,
        ),
        builder.build(),
    ]

dir_wheel_library = rule(
    implementation = _dir_wheel_library_impl,
    attrs = {
        "deps": attr.label_list(),
        "package": attr.string(mandatory = True),
        "version": attr.string(mandatory = True),
        "wheel": attr.label(allow_single_file = [".whl"], mandatory = True),
        "_unpack_script": attr.label(
            default = "//backend:unpack_wheel.py",
            allow_single_file = True,
        ),
    } | py_common.API_ATTRS,
    toolchains = [_EXEC_TOOLS_TOOLCHAIN_TYPE],
)
