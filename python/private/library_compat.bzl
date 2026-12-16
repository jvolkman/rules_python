"""Compatibility library feature for legacy `py_library` behavior."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(
    "@py_interface//:py_info.bzl",
    "PyLibraryFeatureInfo",
    "PyLibraryFeatureResult",
)
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(":common_labels.bzl", "labels")
load(":flags.bzl", "AddSrcsToRunfilesFlag")
load(":py_cc_link_params_info.bzl", "PyCcLinkParamsInfo")

def _run_library_compat_feature(feature_ctx, data):
    """Emits `PyCcLinkParamsInfo` and honors `add_srcs_to_runfiles`."""
    if feature_ctx.kind != "library":
        return None
    cc_infos = []
    for dep in feature_ctx.deps:
        if CcInfo in dep:
            cc_infos.append(dep[CcInfo])
        if PyCcLinkParamsInfo in dep:
            cc_infos.append(dep[PyCcLinkParamsInfo].cc_info)
    return PyLibraryFeatureResult(
        include_srcs_in_runfiles = data.add_srcs_to_runfiles,
        providers = [
            PyCcLinkParamsInfo(
                cc_info = cc_common.merge_cc_infos(cc_infos = cc_infos),
            ),
        ],
    )

def _library_compat_feature_impl(ctx):
    return [PyLibraryFeatureInfo(
        name = "rules_python:library_compat",
        implementation = _run_library_compat_feature,
        data = struct(
            add_srcs_to_runfiles = AddSrcsToRunfilesFlag.is_enabled(ctx),
        ),
    )]

library_compat_feature = rule(
    doc = (
        "Library feature preserving `add_srcs_to_runfiles` and " +
        "`PyCcLinkParamsInfo` propagation on `py_library` targets."
    ),
    implementation = _library_compat_feature_impl,
    attrs = {
        "_add_srcs_to_runfiles_flag": attr.label(
            default = labels.ADD_SRCS_TO_RUNFILES,
            providers = [BuildSettingInfo],
        ),
    },
    provides = [PyLibraryFeatureInfo],
)
