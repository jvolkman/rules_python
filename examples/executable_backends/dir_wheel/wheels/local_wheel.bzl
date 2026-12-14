"""Helper rule creating small local .whl fixtures without committing blobs."""

_EXEC_TOOLS_TOOLCHAIN_TYPE = "@rules_python//python:exec_tools_toolchain_type"

def _local_wheel_impl(ctx):
    tc = ctx.toolchains[_EXEC_TOOLS_TOOLCHAIN_TYPE]
    exec_runtime = tc.exec_tools.exec_runtime
    if exec_runtime.interpreter != None:
        exec_python = exec_runtime.interpreter
        exec_tools = depset(
            [exec_runtime.interpreter],
            transitive = [exec_runtime.files],
        )
    else:
        exec_python = exec_runtime.interpreter_path
        exec_tools = depset()

    spec_file = ctx.actions.declare_file(ctx.label.name + "_spec.json")
    ctx.actions.write(spec_file, json.encode(ctx.attr.files))

    out_whl = ctx.actions.declare_file(ctx.attr.wheel_name)
    args = ctx.actions.args()
    args.add("-I")
    args.add(ctx.file._script)
    args.add(spec_file)
    args.add(out_whl)
    ctx.actions.run(
        executable = exec_python,
        arguments = [args],
        inputs = [ctx.file._script, spec_file],
        outputs = [out_whl],
        tools = exec_tools,
        mnemonic = "PyMakeFixtureWheel",
        toolchain = _EXEC_TOOLS_TOOLCHAIN_TYPE,
    )
    return [DefaultInfo(files = depset([out_whl]))]

local_wheel = rule(
    implementation = _local_wheel_impl,
    attrs = {
        "files": attr.string_dict(mandatory = True),
        "wheel_name": attr.string(mandatory = True),
        "_script": attr.label(
            default = "//wheels:make_wheel.py",
            allow_single_file = True,
        ),
    },
    toolchains = [_EXEC_TOOLS_TOOLCHAIN_TYPE],
)
