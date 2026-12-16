"""Public symbols for defining and composing `rules_python` library features."""

load(
    "//python/private:library_features.bzl",
    _LIBRARY_FEATURES_TOOLCHAIN_TYPE = "LIBRARY_FEATURES_TOOLCHAIN_TYPE",
    _PyLibraryFeatureInfo = "PyLibraryFeatureInfo",
    _PyLibraryFeatureResult = "PyLibraryFeatureResult",
    _PyLibraryFeatureSetInfo = "PyLibraryFeatureSetInfo",
    _py_library_features = "py_library_features",
)

LIBRARY_FEATURES_TOOLCHAIN_TYPE = _LIBRARY_FEATURES_TOOLCHAIN_TYPE
PyLibraryFeatureInfo = _PyLibraryFeatureInfo

# buildifier: disable=name-conventions
PyLibraryFeatureResult = _PyLibraryFeatureResult
PyLibraryFeatureSetInfo = _PyLibraryFeatureSetInfo
py_library_features = _py_library_features
