"""Custom alternative py_library rule installed via Layer 3 `py.override`."""

load("@py_interface//:features.bzl", "FEATURES")
load("@py_interface//:py_info.bzl", "PyInfo")

_MarkerInfo = provider(
    doc = "Internal aspect provider recording visited deps.",
    fields = {"visited": "depset[str]: visited target labels."},
)

AltPyInfo = provider(
    doc = "Provider emitted only by `alt_py_library`.",
    fields = {
        "pyi_files": "depset[File]: `.pyi` stubs extracted directly from `srcs`.",
        "rule_kind": "str: identifier proving the override rule ran.",
        "visited_deps": "depset[str]: labels seen by the `deps` aspect.",
    },
)

def _marker_aspect_impl(target, ctx):
    transitive = [
        dep[_MarkerInfo].visited
        for dep in getattr(ctx.rule.attr, "deps", [])
        if _MarkerInfo in dep
    ]
    return [_MarkerInfo(visited = depset(
        direct = [str(target.label)],
        transitive = transitive,
    ))]

_marker_aspect = aspect(
    implementation = _marker_aspect_impl,
    attr_aspects = ["deps"],
)

def _alt_py_library_impl(ctx):
    py_files = [f for f in ctx.files.srcs if f.extension != "pyi"]
    pyi_files = [f for f in ctx.files.srcs if f.extension == "pyi"]
    transitive_sources = depset(
        direct = py_files,
        transitive = [dep[PyInfo].transitive_sources for dep in ctx.attr.deps],
        order = "postorder",
    )
    transitive_pyi = depset(
        direct = pyi_files,
        transitive = [
            dep[AltPyInfo].pyi_files
            for dep in ctx.attr.deps
            if AltPyInfo in dep
        ],
    )
    visited = depset(
        transitive = [
            dep[_MarkerInfo].visited
            for dep in ctx.attr.deps
            if _MarkerInfo in dep
        ],
    )
    imports = depset(
        direct = list(ctx.attr.imports),
        transitive = [dep[PyInfo].imports for dep in ctx.attr.deps],
    )
    return [
        DefaultInfo(files = depset(ctx.files.srcs)),
        PyInfo(imports = imports, transitive_sources = transitive_sources),
        AltPyInfo(
            pyi_files = transitive_pyi,
            rule_kind = "alt_py_library",
            visited_deps = visited,
        ),
    ]

alt_py_library = rule(
    doc = "Alternative py_library accepting `.pyi` in `srcs` and attaching a deps aspect.",
    implementation = _alt_py_library_impl,
    attrs = {
        "data": attr.label_list(allow_files = True),
        "deps": attr.label_list(
            aspects = [_marker_aspect],
            providers = [PyInfo],
        ),
        "imports": attr.string_list(),
        "srcs": attr.label_list(allow_files = True),
    },
    provides = [PyInfo, AltPyInfo],
)

def _check_override_test_impl(ctx):
    if sorted(FEATURES.keys()) != ["app_custom_override:stub_srcs"]:
        fail("Unexpected FEATURES: {}".format(sorted(FEATURES.keys())))
    info = ctx.attr.target[AltPyInfo]
    if info.rule_kind != "alt_py_library":
        fail("Expected rule_kind 'alt_py_library', got {}".format(info.rule_kind))
    visited = sorted(info.visited_deps.to_list())
    if not any([label.endswith("//:pb_runtime") for label in visited]):
        fail("Expected deps aspect to visit pb_runtime, got {}".format(visited))
    pyi = [f.short_path for f in info.pyi_files.to_list()]
    if "types.pyi" not in pyi:
        fail("Expected types.pyi in AltPyInfo.pyi_files, got {}".format(pyi))
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = script,
        content = "#!/usr/bin/env bash\necho 'override ok: {}'\n".format(", ".join(visited)),
        is_executable = True,
    )
    return [DefaultInfo(executable = script)]

check_override_test = rule(
    doc = "Verifies py.override replaced @py_interface//:py_library across deps.",
    implementation = _check_override_test_impl,
    attrs = {
        "pb_runtime": attr.label(providers = [AltPyInfo], mandatory = True),
        "target": attr.label(providers = [AltPyInfo], mandatory = True),
    },
    test = True,
)
