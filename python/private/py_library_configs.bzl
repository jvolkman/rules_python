"""Per-target config providers and helper rules for `py_library` features."""

load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(
    ":attributes.bzl",
    "PrecompileAttr",
    "PrecompileInvalidationModeAttr",
    "PrecompileSourceRetentionAttr",
)
load(":flags.bzl", "VenvsSitePackages")
load(":py_info.bzl", "PyInfo")
load(":reexports.bzl", "BuiltinPyInfo")

_MaybeBuiltinPyInfo = [[BuiltinPyInfo]] if BuiltinPyInfo != None else []

PrecompileConfigInfo = provider(
    doc = "Per-target precompilation settings passed via `feature_configs`.",
    fields = {
        "precompile": "str: `inherit`, `enabled`, or `disabled`.",
        "precompile_invalidation_mode": (
            "str: `auto`, `checked_hash`, or `unchecked_hash`."
        ),
        "precompile_optimize_level": "int: bytecode optimization level.",
        "precompile_source_retention": (
            "str: `inherit`, `keep_source`, or `omit_source`."
        ),
    },
)

VenvSymlinksConfigInfo = provider(
    doc = "Per-target venv-symlink settings passed via `feature_configs`.",
    fields = {
        "enabled": "bool: whether site-packages symlink emission is enabled.",
        "namespace_package_files": (
            "list[File]: files whose directories are namespace packages."
        ),
    },
)

TypeCheckingConfigInfo = provider(
    doc = "Per-target type-checking inputs passed via `feature_configs`.",
    fields = {
        "pyi_deps": "list[Target]: dependencies providing type definitions.",
        "pyi_srcs": "list[File]: direct type-definition files.",
    },
)

def find_feature_config(feature_ctx, provider_type):
    """Returns the matching provider from `feature_ctx.feature_configs`.

    Args:
        feature_ctx: Struct passed to a library feature callback.
        provider_type: Provider constructor to look up in `feature_configs`.

    Returns:
        The matching provider instance, or `None` if absent.
    """
    found = None
    for target in feature_ctx.feature_configs:
        if provider_type not in target:
            continue
        if found != None:
            fail("Duplicate feature config provider on {}".format(target.label))
        found = target[provider_type]
    return found

def _precompile_config_impl(ctx):
    return [PrecompileConfigInfo(
        precompile = ctx.attr.precompile,
        precompile_invalidation_mode = ctx.attr.precompile_invalidation_mode,
        precompile_optimize_level = ctx.attr.precompile_optimize_level,
        precompile_source_retention = ctx.attr.precompile_source_retention,
    )]

precompile_config = rule(
    doc = "Supplies `PrecompileConfigInfo` to a `py_library` via `feature_configs`.",
    implementation = _precompile_config_impl,
    attrs = {
        "precompile": attr.string(
            default = PrecompileAttr.INHERIT,
            values = sorted(PrecompileAttr.__members__.values()),
        ),
        "precompile_invalidation_mode": attr.string(
            default = PrecompileInvalidationModeAttr.AUTO,
            values = sorted(PrecompileInvalidationModeAttr.__members__.values()),
        ),
        "precompile_optimize_level": attr.int(default = 0),
        "precompile_source_retention": attr.string(
            default = PrecompileSourceRetentionAttr.INHERIT,
            values = sorted(PrecompileSourceRetentionAttr.__members__.values()),
        ),
    },
    provides = [PrecompileConfigInfo],
)

def _venv_symlinks_config_impl(ctx):
    return [VenvSymlinksConfigInfo(
        enabled = VenvsSitePackages.is_enabled(ctx),
        namespace_package_files = ctx.files.namespace_package_files,
    )]

venv_symlinks_config = rule(
    doc = "Supplies `VenvSymlinksConfigInfo` to a `py_library` via `feature_configs`.",
    implementation = _venv_symlinks_config_impl,
    attrs = {
        "experimental_venvs_site_packages": attr.label(),
        "namespace_package_files": attr.label_list(allow_files = True),
    },
    provides = [VenvSymlinksConfigInfo],
)

def _type_checking_config_impl(ctx):
    return [TypeCheckingConfigInfo(
        pyi_deps = ctx.attr.pyi_deps,
        pyi_srcs = ctx.files.pyi_srcs,
    )]

type_checking_config = rule(
    doc = "Supplies `TypeCheckingConfigInfo` to a `py_library` via `feature_configs`.",
    implementation = _type_checking_config_impl,
    attrs = {
        "pyi_deps": attr.label_list(
            providers = [[PyInfo], [CcInfo]] + _MaybeBuiltinPyInfo,
        ),
        "pyi_srcs": attr.label_list(allow_files = True),
    },
    provides = [TypeCheckingConfigInfo],
)
