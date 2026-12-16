"""Rule for assembling composable library feature toolchains."""

load(":py_info.bzl", "PyLibraryFeatureInfo", "PyLibraryFeatureSetInfo")

def _py_library_features_impl(ctx):
    features = []
    seen = {}
    for target in ctx.attr.library_features:
        if PyLibraryFeatureSetInfo in target:
            candidates = target[PyLibraryFeatureSetInfo].features
        else:
            candidates = [target[PyLibraryFeatureInfo]]
        for feature in candidates:
            if feature.name in seen:
                continue
            seen[feature.name] = True
            features.append(feature)

    return [
        platform_common.ToolchainInfo(features = features),
        PyLibraryFeatureSetInfo(features = features),
    ]

py_library_features = rule(
    doc = (
        "Combines individual library features and nested feature sets into " +
        "one toolchain for @py_interface//:library_features_toolchain_type."
    ),
    implementation = _py_library_features_impl,
    attrs = {
        "library_features": attr.label_list(
            doc = "Features or nested py_library_features targets.",
            providers = [[PyLibraryFeatureInfo], [PyLibraryFeatureSetInfo]],
        ),
    },
    provides = [platform_common.ToolchainInfo, PyLibraryFeatureSetInfo],
)
