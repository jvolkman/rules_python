"""Type-checking library feature for Python targets."""

load(
    "@py_interface//:py_info.bzl",
    "PyLibraryFeatureInfo",
    "PyLibraryFeatureResult",
    CorePyInfo = "PyInfo",
)
load(":py_info.bzl", "PyInfo")
load(
    ":py_type_checking_info.bzl",
    "PyTypeCheckingDepsInfo",
    "PyTypeCheckingInfo",
)
load(":reexports.bzl", "BuiltinPyInfo")

def _get_py_info(target):
    if PyInfo in target:
        return target[PyInfo]
    if BuiltinPyInfo != None and BuiltinPyInfo in target:
        return target[BuiltinPyInfo]
    if CorePyInfo in target:
        return target[CorePyInfo]
    return None

def _append_nested_tc(
        nested,
        tc_imports,
        tc_sources,
        tc_original_sources,
        tc_pyi_files):
    if nested.imports:
        tc_imports.append(nested.imports)
    if nested.transitive_sources:
        tc_sources.append(nested.transitive_sources)
    if nested.transitive_original_sources:
        tc_original_sources.append(nested.transitive_original_sources)
    if nested.transitive_pyi_files:
        tc_pyi_files.append(nested.transitive_pyi_files)

def _run_type_checking_feature(feature_ctx, _data):
    """Library feature callback that emits and propagates `PyTypeCheckingInfo`."""
    direct_sources = feature_ctx.direct_sources
    pyi_srcs = feature_ctx.attrs.get("pyi_srcs", [])

    transitive_original_sources = []
    transitive_pyi_files = []
    tc_imports = []
    tc_sources = []
    tc_original_sources = []
    tc_pyi_files = []

    for dep in feature_ctx.deps:
        if PyTypeCheckingInfo not in dep:
            continue
        dep_tc = dep[PyTypeCheckingInfo]
        if dep_tc.transitive_original_sources:
            transitive_original_sources.append(dep_tc.transitive_original_sources)
        if dep_tc.transitive_pyi_files:
            transitive_pyi_files.append(dep_tc.transitive_pyi_files)
        _append_nested_tc(
            dep_tc.type_checking_info,
            tc_imports,
            tc_sources,
            tc_original_sources,
            tc_pyi_files,
        )

    for dep in feature_ctx.attrs.get("pyi_deps", []):
        dep_py = _get_py_info(dep)
        if dep_py != None:
            if dep_py.imports:
                tc_imports.append(dep_py.imports)
            if dep_py.transitive_sources:
                tc_sources.append(dep_py.transitive_sources)
        if PyTypeCheckingInfo in dep:
            dep_tc = dep[PyTypeCheckingInfo]
            if dep_tc.transitive_pyi_files:
                transitive_pyi_files.append(dep_tc.transitive_pyi_files)
                tc_pyi_files.append(dep_tc.transitive_pyi_files)
            if dep_tc.transitive_original_sources:
                tc_original_sources.append(dep_tc.transitive_original_sources)
            _append_nested_tc(
                dep_tc.type_checking_info,
                tc_imports,
                tc_sources,
                tc_original_sources,
                tc_pyi_files,
            )

    if tc_imports or tc_sources or tc_original_sources or tc_pyi_files:
        type_checking_deps = PyTypeCheckingDepsInfo(
            imports = depset(transitive = tc_imports),
            transitive_original_sources = depset(transitive = tc_original_sources),
            transitive_pyi_files = depset(transitive = tc_pyi_files),
            transitive_sources = depset(transitive = tc_sources),
        )
    else:
        type_checking_deps = None

    return PyLibraryFeatureResult(
        providers = [
            PyTypeCheckingInfo(
                direct_original_sources = depset(direct_sources),
                direct_pyi_files = depset(pyi_srcs),
                transitive_original_sources = depset(
                    direct = direct_sources,
                    transitive = transitive_original_sources,
                ),
                transitive_pyi_files = depset(
                    direct = pyi_srcs,
                    transitive = transitive_pyi_files,
                ),
                type_checking_info = type_checking_deps,
            ),
        ],
    )

def _type_checking_feature_impl(_ctx):
    return [PyLibraryFeatureInfo(
        name = "rules_python:type_checking",
        implementation = _run_type_checking_feature,
        data = None,
    )]

type_checking_feature = rule(
    doc = (
        "Library feature that collects and propagates original sources, " +
        "`.pyi` files, and `pyi_deps` metadata for static analysis."
    ),
    implementation = _type_checking_feature_impl,
    provides = [PyLibraryFeatureInfo],
)
