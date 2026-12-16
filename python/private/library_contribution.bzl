"""Granular `@py_interface` contributions for `rules_python`'s `py_library`.

This file never loads `@py_interface//:py_library.bzl` so that `@py_interface`'s
Bzlmod extension can load it without creating a cycle.
"""

load("@py_interface//:factory.bzl", "contribution", "py_attr")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(
    ":attributes.bzl",
    "PY_SRCS_ATTRS",
    "REQUIRED_EXEC_GROUP_BUILDERS",
)
load(
    ":library_features.bzl",
    "LIBRARY_FEATURES_TOOLCHAIN_TYPE",
    "py_library_impl",
)
load(":py_info.bzl", "PyInfo")
load(":reexports.bzl", "BuiltinPyInfo")

_DEFAULT_PY_LIBRARY_DOC = """
A library of Python code that can be depended upon.

Default outputs:
* The input Python sources
* The precompiled artifacts from the sources.

NOTE: Precompilation affects which of the default outputs are included in the
resulting runfiles. See the precompile-related attributes and flags for
more information.

:::{versionchanged} 0.37.0
Source files are no longer added to the runfiles directly.
:::
"""

_MaybeBuiltinPyInfo = [[BuiltinPyInfo]] if BuiltinPyInfo != None else []

CORE = contribution(
    attrs = {
        "distribs": py_attr.string_list(
            doc = "Deprecated and slated for removal.",
        ),
        "srcs_version": py_attr.string(
            doc = "Defunct, unused, does nothing.",
        ),
    },
    deps_providers = [[CcInfo]] + _MaybeBuiltinPyInfo,
    doc = _DEFAULT_PY_LIBRARY_DOC,
    exec_groups = {
        name: builder().build()
        for name, builder in REQUIRED_EXEC_GROUP_BUILDERS.items()
    },
    implementation = py_library_impl,
    toolchains = [
        config_common.toolchain_type(
            LIBRARY_FEATURES_TOOLCHAIN_TYPE,
            mandatory = False,
        ),
    ],
)

PRECOMPILE = contribution(
    attrs = {
        "precompile": py_attr.string(**PY_SRCS_ATTRS["precompile"]().kwargs),
        "precompile_invalidation_mode": py_attr.string(
            **PY_SRCS_ATTRS["precompile_invalidation_mode"]().kwargs
        ),
        "precompile_optimize_level": py_attr.int(
            **PY_SRCS_ATTRS["precompile_optimize_level"]().kwargs
        ),
        "precompile_source_retention": py_attr.string(
            **PY_SRCS_ATTRS["precompile_source_retention"]().kwargs
        ),
    },
)

TYPE_CHECKING = contribution(
    attrs = {
        "pyi_deps": py_attr.label_list(
            doc = PY_SRCS_ATTRS["pyi_deps"]().doc(),
            providers = [[PyInfo], [CcInfo]] + _MaybeBuiltinPyInfo,
        ),
        "pyi_srcs": py_attr.label_list(
            allow_files = True,
            doc = PY_SRCS_ATTRS["pyi_srcs"]().doc(),
        ),
    },
)

VENV_SYMLINKS = contribution(
    attrs = {
        "experimental_venvs_site_packages": py_attr.label(
            doc = """
**INTERNAL ATTRIBUTE. SHOULD ONLY BE SET BY rules_python-INTERNAL CODE.**

:::{include} /_includes/experimental_api.md
:::

A flag that decides whether the library should treat its sources as a
site-packages layout relative to `imports`. Populates
`PyVenvSymlinksInfo.venv_symlinks` via the `venv_symlinks` library feature.
""",
        ),
        "namespace_package_files": py_attr.label_list(
            allow_empty = True,
            allow_files = True,
            doc = """
Files whose directories are namespace packages.

When {obj}`--venvs_site_packages=yes` is set, informs `venv_symlinks` which
directories are namespace packages that may receive files from other targets.
""",
        ),
    },
)
