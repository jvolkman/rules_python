"""Core providers for the neutral Python interface."""

PyInfo = provider(
    doc = "Minimal Python provider shared across rulesets.",
    fields = {
        "imports": "depset[str]: runfiles-root-relative import paths.",
        "transitive_sources": (
            "depset[File]: Python source files required by downstream targets."
        ),
    },
)

PyLibraryFeatureInfo = provider(
    doc = "A single library feature supplied to py_library and executables.",
    fields = {
        "data": "Any immutable value passed to `implementation`.",
        "implementation": (
            "Callable `(feature_ctx, data) -> PyLibraryFeatureResult | None`."
        ),
        "name": "str: unique identifier used to deduplicate feature lists.",
    },
)

PyLibraryFeatureSetInfo = provider(
    doc = "An ordered list of PyLibraryFeatureInfo values for composition.",
    fields = {
        "features": "list[PyLibraryFeatureInfo]: features in execution order.",
    },
)

def _PyLibraryFeatureResult_init(
        *,
        providers = [],
        default_outputs = depset(),
        runfiles_files = depset(),
        output_groups = {},
        omit_sources = [],
        omit_direct_imports = False):
    if type(default_outputs) != "depset":
        fail("default_outputs must be a depset, got '{}'".format(type(default_outputs)))
    if type(runfiles_files) != "depset":
        fail("runfiles_files must be a depset, got '{}'".format(type(runfiles_files)))
    if type(omit_direct_imports) != "bool":
        fail("omit_direct_imports must be a bool, got '{}'".format(type(omit_direct_imports)))
    return {
        "default_outputs": default_outputs,
        "omit_direct_imports": omit_direct_imports,
        "omit_sources": list(omit_sources),
        "output_groups": dict(output_groups),
        "providers": list(providers),
        "runfiles_files": runfiles_files,
    }

# buildifier: disable=name-conventions
PyLibraryFeatureResult, _raw_py_library_feature_result = provider(
    doc = "Contributions returned by a PyLibraryFeatureInfo callback.",
    fields = {
        "default_outputs": "depset[File]: extra files for DefaultInfo.files.",
        "omit_direct_imports": (
            "bool: if True, omit this target's direct `imports` entries from " +
            "PyInfo.imports while retaining transitive imports from `deps`."
        ),
        "omit_sources": (
            "list[File]: direct source files to omit from DefaultInfo.files " +
            "and PyInfo.transitive_sources."
        ),
        "output_groups": "dict[str, depset[File]]: extra OutputGroupInfo groups.",
        "providers": "list: extra sibling providers returned by the target.",
        "runfiles_files": "depset[File]: extra files for default runfiles.",
    },
    init = _PyLibraryFeatureResult_init,
)
_ = _raw_py_library_feature_result
