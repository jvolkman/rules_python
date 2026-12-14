"""Minimal dependency rule passing raw .whl files via PyInfo.extensions."""

load("@rules_python//python/api:api.bzl", "py_common")

WheelDepInfo = provider(
    doc = "Raw .whl file carried in PyInfo.extensions.",
    fields = ["whl"],
)

def _wheel_dep_impl(ctx):
    py_api = py_common.get(ctx)
    builder = py_api.PyInfoBuilder()
    builder.merge_targets(ctx.attr.deps)

    whl = ctx.file.whl
    builder.add_extension(WheelDepInfo, WheelDepInfo(whl = whl))
    return [
        DefaultInfo(files = depset([whl])),
        builder.build(),
    ]

wheel_dep = rule(
    implementation = _wheel_dep_impl,
    attrs = {
        "deps": attr.label_list(),
        "whl": attr.label(
            allow_single_file = [".whl"],
            mandatory = True,
        ),
    } | py_common.API_ATTRS,
)
