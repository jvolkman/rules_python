# Copyright 2022 The Bazel Authors. All rights reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Implementation of py_library rule built from @py_interface."""

load("@bazel_skylib//lib:dicts.bzl", "dicts")
load("@py_interface//:py_library.bzl", "make_py_library_rule")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(
    ":attributes.bzl",
    "COMMON_ATTRS",
    "PY_SRCS_ATTRS",
    "REQUIRED_EXEC_GROUP_BUILDERS",
)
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

_EXCLUDED_BASE_ATTRS = (
    "data",
    "deps",
    "srcs",
    "_pyi_deps_to_runfiles_flag",
    "_use_auto_exec_groups",
)

def _build_attr(attr_or_builder):
    return attr_or_builder().build() if type(attr_or_builder) == "function" else attr_or_builder

_EXTRA_ATTRS = {
    name: _build_attr(value)
    for name, value in dicts.add(COMMON_ATTRS, PY_SRCS_ATTRS).items()
    if name not in _EXCLUDED_BASE_ATTRS
} | {
    "experimental_venvs_site_packages": attr.label(
        doc = """
**INTERNAL ATTRIBUTE. SHOULD ONLY BE SET BY rules_python-INTERNAL CODE.**

:::{include} /_includes/experimental_api.md
:::

A flag that decides whether the library should treat its sources as a
site-packages layout relative to `imports`. Populates
`PyVenvSymlinksInfo.venv_symlinks` via the `venv_symlinks` library feature.
""",
    ),
    "namespace_package_files": attr.label_list(
        allow_empty = True,
        allow_files = True,
        doc = """
Files whose directories are namespace packages.

When {obj}`--venvs_site_packages=yes` is set, informs `venv_symlinks` which
directories are namespace packages that may receive files from other targets.
""",
    ),
}

_MaybeBuiltinPyInfo = [[BuiltinPyInfo]] if BuiltinPyInfo != None else []

py_library = make_py_library_rule(
    doc = _DEFAULT_PY_LIBRARY_DOC,
    extra_attrs = _EXTRA_ATTRS,
    extra_deps_providers = [[CcInfo]] + _MaybeBuiltinPyInfo,
    extra_exec_groups = {
        name: builder().build()
        for name, builder in REQUIRED_EXEC_GROUP_BUILDERS.items()
    },
)
