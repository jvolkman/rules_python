"""Core providers for the neutral Python interface."""

def _PyInfo_init(*, transitive_sources = depset(), imports = depset()):
    if type(transitive_sources) != "depset":
        fail("parameter 'transitive_sources' got value of type '{}', want 'depset'".format(
            type(transitive_sources),
        ))

    # Verify postorder compatibility while retaining original ordering.
    depset(transitive = [transitive_sources], order = "postorder")

    if type(imports) != "depset":
        fail("parameter 'imports' got value of type '{}', want 'depset'".format(
            type(imports),
        ))
    return {
        "imports": imports,
        "transitive_sources": transitive_sources,
    }

PyInfo, _unused_raw_py_info_ctor = provider(
    doc = "Minimal Python provider shared across rulesets.",
    fields = {
        "imports": "depset[str]: runfiles-root-relative import paths.",
        "transitive_sources": (
            "depset[File]: postorder-compatible Python source files required " +
            "by downstream targets."
        ),
    },
    init = _PyInfo_init,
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
        omit_direct_imports = False,
        include_srcs_in_runfiles = False,
        extra_transitive_sources = depset(),
        extra_imports = depset()):
    for name, value in (
        ("default_outputs", default_outputs),
        ("runfiles_files", runfiles_files),
        ("extra_transitive_sources", extra_transitive_sources),
        ("extra_imports", extra_imports),
    ):
        if type(value) != "depset":
            fail("{} must be a depset, got '{}'".format(name, type(value)))
    for name, value in (
        ("omit_direct_imports", omit_direct_imports),
        ("include_srcs_in_runfiles", include_srcs_in_runfiles),
    ):
        if type(value) != "bool":
            fail("{} must be a bool, got '{}'".format(name, type(value)))
    return {
        "default_outputs": default_outputs,
        "extra_imports": extra_imports,
        "extra_transitive_sources": extra_transitive_sources,
        "include_srcs_in_runfiles": include_srcs_in_runfiles,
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
        "extra_imports": (
            "depset[str]: extra import paths merged into PyInfo.imports."
        ),
        "extra_transitive_sources": (
            "depset[File]: extra source files merged into " +
            "PyInfo.transitive_sources."
        ),
        "include_srcs_in_runfiles": (
            "bool: if True, add retained direct `.py` sources to " +
            "DefaultInfo.runfiles."
        ),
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
