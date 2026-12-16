"""Tiny zero-dependency consumer of @py_interface PyInfo."""

load("@py_interface//:features.bzl", "FEATURES")
load("@py_interface//:py_info.bzl", "PyInfo")

def _alt_py_check_test_impl(ctx):
    if sorted(FEATURES.keys()) != sorted(ctx.attr.expect_features):
        fail("Expected FEATURES={}, got {}".format(
            sorted(ctx.attr.expect_features),
            sorted(FEATURES.keys()),
        ))
    sources = sorted([
        f.short_path
        for dep in ctx.attr.deps
        for f in dep[PyInfo].transitive_sources.to_list()
    ])
    imports = sorted(depset(
        transitive = [dep[PyInfo].imports for dep in ctx.attr.deps],
    ).to_list())
    missing = [
        want
        for want in ctx.attr.expect_source_suffixes
        if not any([s.endswith(want) for s in sources])
    ]
    if missing:
        fail("Missing expected transitive sources: {} (got {})".format(missing, sources))
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = script,
        content = "#!/usr/bin/env bash\necho 'sources: {}'\necho 'imports: {}'\n".format(
            ", ".join(sources),
            ", ".join(imports),
        ),
        is_executable = True,
    )
    return [DefaultInfo(executable = script)]

alt_py_check_test = rule(
    doc = "Verifies that deps expose expected files via @py_interface PyInfo.",
    implementation = _alt_py_check_test_impl,
    attrs = {
        "deps": attr.label_list(providers = [PyInfo]),
        "expect_features": attr.string_list(),
        "expect_source_suffixes": attr.string_list(),
    },
    test = True,
)
