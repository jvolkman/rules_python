"""Small custom library feature composed alongside rules_python's defaults."""

load(
    "@rules_python//python/features:defs.bzl",
    "PyLibraryFeatureInfo",
    "PyLibraryFeatureResult",
)

StampInfo = provider(
    doc = "Labels of all Python targets in the transitive closure.",
    fields = {"labels": "depset[str]: target labels visited by this feature."},
)

def _run_stamp(feature_ctx, _data):
    labels = depset(
        direct = [str(feature_ctx.label)],
        transitive = [
            dep[StampInfo].labels
            for dep in feature_ctx.deps
            if StampInfo in dep
        ],
    )
    return PyLibraryFeatureResult(providers = [StampInfo(labels = labels)])

def _stamp_feature_impl(_ctx):
    return [PyLibraryFeatureInfo(
        name = "app_rules_python:stamp",
        implementation = _run_stamp,
        data = None,
    )]

stamp_feature = rule(
    doc = "Library feature that collects transitive Python target labels.",
    implementation = _stamp_feature_impl,
    provides = [PyLibraryFeatureInfo],
)

def _check_stamp_test_impl(ctx):
    labels = sorted(ctx.attr.target[StampInfo].labels.to_list())
    missing = [
        want
        for want in ctx.attr.expect_suffixes
        if not any([label.endswith(want) for label in labels])
    ]
    if missing:
        fail("Missing expected labels {} in {}".format(missing, labels))
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = script,
        content = "#!/usr/bin/env bash\necho 'stamped: {}'\n".format(", ".join(labels)),
        is_executable = True,
    )
    return [DefaultInfo(executable = script)]

check_stamp_test = rule(
    doc = "Verifies that StampInfo propagated through a target's deps.",
    implementation = _check_stamp_test_impl,
    attrs = {
        "expect_suffixes": attr.string_list(),
        "target": attr.label(providers = [StampInfo]),
    },
    test = True,
)
