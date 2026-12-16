"""Composable library features toolchain and `rules_python` `py_library` impl."""

load(
    ":common.bzl",
    "collect_imports",
    "collect_runfiles",
    "create_instrumented_files_info",
    "create_output_group_info",
    "filter_to_direct_sources",
    "filter_to_py_srcs",
)
load(":py_info.bzl", "PyInfo")
load(":reexports.bzl", "BuiltinPyInfo")

LIBRARY_FEATURES_TOOLCHAIN_TYPE = Label("//python/features:toolchain_type")

_FEATURE_ATTR_NAMES = (
    "experimental_venvs_site_packages",
    "namespace_package_files",
    "precompile",
    "precompile_invalidation_mode",
    "precompile_optimize_level",
    "precompile_source_retention",
    "pyi_deps",
    "pyi_srcs",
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
        "one toolchain for //python/features:toolchain_type."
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

def run_library_features(
        ctx,
        *,
        direct_sources,
        deps,
        kind = "library",
        attrs = {}):
    """Invokes every feature from the registered library-features toolchain.

    Args:
        ctx: Rule context of the calling library or executable target.
        direct_sources: list[File] of direct `.py`, `.pyc`, or directory inputs.
        deps: list[Target] of dependency targets.
        kind: `"library"` or `"executable"`.
        attrs: dict of optional rule-specific `ctx.attr` values exposed to
            features.

    Returns:
        Struct with `providers`, `default_outputs`, `runfiles_files`,
        `output_groups`, `keep_sources`, `omit_sources`, `omit_direct_imports`,
        `include_srcs_in_runfiles`, `extra_transitive_sources`, and
        `extra_imports`.
    """
    toolchain = ctx.toolchains[LIBRARY_FEATURES_TOOLCHAIN_TYPE]
    providers = []
    default_outputs = []
    runfiles_files = []
    extra_transitive_sources = []
    extra_imports = []
    output_groups = {}
    omit_sources = {}
    omit_direct_imports = False
    include_srcs_in_runfiles = False

    if toolchain != None:
        feature_ctx = struct(
            actions = ctx.actions,
            attrs = attrs,
            compilation_mode = ctx.var.get("COMPILATION_MODE", ""),
            data = ctx.attr.data,
            deps = deps,
            direct_sources = direct_sources,
            kind = kind,
            label = ctx.label,
            raw_imports = list(ctx.attr.imports),
            srcs = ctx.attr.srcs,
            toolchain_type = LIBRARY_FEATURES_TOOLCHAIN_TYPE,
            workspace_name = ctx.workspace_name,
        )
        for feature in toolchain.features:
            result = feature.implementation(feature_ctx, feature.data)
            if result == None:
                continue
            providers.extend(result.providers)
            if result.default_outputs:
                default_outputs.append(result.default_outputs)
            if result.runfiles_files:
                runfiles_files.append(result.runfiles_files)
            if result.extra_transitive_sources:
                extra_transitive_sources.append(result.extra_transitive_sources)
            if result.extra_imports:
                extra_imports.append(result.extra_imports)
            for group_name, group_files in result.output_groups.items():
                if group_name in output_groups:
                    fail("Duplicate output group '{}' from library feature '{}'".format(
                        group_name,
                        feature.name,
                    ))
                output_groups[group_name] = group_files
            for omitted in result.omit_sources:
                omit_sources[omitted] = True
            omit_direct_imports = omit_direct_imports or result.omit_direct_imports
            include_srcs_in_runfiles = (
                include_srcs_in_runfiles or result.include_srcs_in_runfiles
            )

    keep_sources = [f for f in direct_sources if f not in omit_sources]
    return struct(
        default_outputs = depset(transitive = default_outputs),
        extra_imports = depset(transitive = extra_imports),
        extra_transitive_sources = depset(transitive = extra_transitive_sources),
        include_srcs_in_runfiles = include_srcs_in_runfiles,
        keep_sources = keep_sources,
        omit_direct_imports = omit_direct_imports,
        omit_sources = omit_sources,
        output_groups = output_groups,
        providers = providers,
        runfiles_files = depset(transitive = runfiles_files),
    )

def _validate_srcs(ctx):
    for target in ctx.attr.srcs:
        files = target[DefaultInfo].files.to_list()
        if not files and (
            PyInfo in target or
            (BuiltinPyInfo != None and BuiltinPyInfo in target)
        ):
            continue
        if filter_to_direct_sources(files):
            continue
        fail(
            ("{} does not produce any py_library srcs files " +
             "(expected .py, .pyc, or directory) and is not an empty target " +
             "providing PyInfo").format(target.label),
            attr = "srcs",
        )

def py_library_impl(ctx):
    """`rules_python` implementation of `py_library`.

    Args:
        ctx: Rule context of the `py_library` target.

    Returns:
        List of providers emitted by the library target.
    """
    _validate_srcs(ctx)
    direct_sources = filter_to_direct_sources(ctx.files.srcs)
    feature_attrs = {
        name: getattr(ctx.attr, name)
        for name in _FEATURE_ATTR_NAMES
        if hasattr(ctx.attr, name)
    }
    feature_result = run_library_features(
        ctx,
        attrs = feature_attrs,
        deps = ctx.attr.deps,
        direct_sources = direct_sources,
        kind = "library",
    )

    if feature_result.omit_direct_imports:
        dep_imports = []
        for dep in ctx.attr.deps:
            if PyInfo in dep:
                dep_imports.append(dep[PyInfo].imports)
            if BuiltinPyInfo != None and BuiltinPyInfo in dep:
                dep_imports.append(dep[BuiltinPyInfo].imports)
        if feature_result.extra_imports:
            dep_imports.append(feature_result.extra_imports)
        imports = depset(transitive = dep_imports)
    else:
        base_imports = collect_imports(ctx)
        if feature_result.extra_imports:
            imports = depset(transitive = [base_imports, feature_result.extra_imports])
        else:
            imports = base_imports

    required_py = filter_to_py_srcs(feature_result.keep_sources)
    dep_sources = []
    for dep in ctx.attr.deps:
        if PyInfo in dep:
            dep_sources.append(dep[PyInfo].transitive_sources)
        elif BuiltinPyInfo != None and BuiltinPyInfo in dep:
            dep_sources.append(dep[BuiltinPyInfo].transitive_sources)
    if feature_result.extra_transitive_sources:
        dep_sources.append(feature_result.extra_transitive_sources)
    transitive_sources = depset(
        direct = required_py,
        transitive = dep_sources,
        order = "postorder",
    )
    runfiles_direct = required_py if feature_result.include_srcs_in_runfiles else []
    runfiles = collect_runfiles(
        ctx,
        files = depset(
            direct = runfiles_direct,
            transitive = [feature_result.runfiles_files],
        ),
    )
    return [
        DefaultInfo(
            files = depset(
                direct = feature_result.keep_sources,
                transitive = [feature_result.default_outputs],
            ),
            runfiles = runfiles,
        ),
        PyInfo(
            imports = imports,
            transitive_sources = transitive_sources,
        ),
        create_instrumented_files_info(ctx),
        create_output_group_info(transitive_sources, feature_result.output_groups),
    ] + feature_result.providers
