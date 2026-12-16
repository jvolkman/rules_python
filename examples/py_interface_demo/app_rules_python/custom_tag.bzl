"""Layer 2 contribution adding a validated `custom_tag` attr and provider hook."""

load("@py_interface//:factory.bzl", "contribution", "py_attr")
load("@py_interface//:features.bzl", "FEATURES")

CustomTagInfo = provider(
    doc = "Carries the `custom_tag` attribute contributed via `py.contribute`.",
    fields = {"tag": "str: tag value recorded on the target."},
)

def _tag_hook(ctx):
    return [CustomTagInfo(tag = ctx.attr.custom_tag)]

CONTRIBUTION = contribution(
    attrs = {
        "custom_tag": py_attr.string(
            default = "",
            doc = "Optional tag recorded into CustomTagInfo.",
        ),
    },
    provider_hooks = [_tag_hook],
)

def _check_custom_tag_test_impl(ctx):
    actual = ctx.attr.target[CustomTagInfo].tag
    if actual != ctx.attr.expect_tag:
        fail("Expected custom_tag={!r}, got {!r}".format(ctx.attr.expect_tag, actual))
    for fid in ctx.attr.expect_present:
        if fid not in FEATURES:
            fail("Expected feature '{}' in FEATURES ({})".format(fid, sorted(FEATURES.keys())))
    for fid in ctx.attr.expect_absent:
        if fid in FEATURES:
            fail("Did not expect feature '{}' in FEATURES ({})".format(fid, sorted(FEATURES.keys())))
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(
        output = script,
        content = "#!/usr/bin/env bash\necho 'custom_tag: {}'\n".format(actual),
        is_executable = True,
    )
    return [DefaultInfo(executable = script)]

check_custom_tag_test = rule(
    doc = "Verifies CustomTagInfo and load-time FEATURES contents.",
    implementation = _check_custom_tag_test_impl,
    attrs = {
        "expect_absent": attr.string_list(),
        "expect_present": attr.string_list(),
        "expect_tag": attr.string(mandatory = True),
        "target": attr.label(providers = [CustomTagInfo], mandatory = True),
    },
    test = True,
)
