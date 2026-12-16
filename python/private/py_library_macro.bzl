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
"""Implementation of macro-half of py_library rule."""

load(
    ":py_library_configs.bzl",
    "precompile_config",
    "type_checking_config",
    "venv_symlinks_config",
)
load(":py_library_rule.bzl", py_library_rule = "py_library")

def _is_set(value):
    return value != None and not (type(value) == "list" and not value)

def _maybe_add_config(extra_configs, config_name, rule_fn, values, common_kwargs):
    if not any([_is_set(v) for v in values.values()]):
        return
    config_kwargs = dict(common_kwargs)
    for key, value in values.items():
        if value != None:
            config_kwargs[key] = value
    rule_fn(name = config_name, **config_kwargs)
    extra_configs.append(":" + config_name)

# A wrapper macro forwards standard attributes to @py_interface's py_library
# and translates rules_python-specific keyword arguments into private
# feature_configs targets.
def py_library(
        *,
        name,
        precompile = None,
        precompile_invalidation_mode = None,
        precompile_optimize_level = None,
        precompile_source_retention = None,
        experimental_venvs_site_packages = None,
        namespace_package_files = None,
        pyi_srcs = None,
        pyi_deps = None,
        srcs_version = None,
        distribs = None,
        licenses = None,
        feature_configs = None,
        **kwargs):
    """Defines a `py_library` backed by `@py_interface//:py_library.bzl`.

    Feature-specific attributes are converted into private, manual helper
    targets passed via `feature_configs` only when set.

    Args:
        name: Name of the `py_library` target.
        precompile: Per-target precompilation mode.
        precompile_invalidation_mode: Per-target `.pyc` invalidation mode.
        precompile_optimize_level: Bytecode optimization level.
        precompile_source_retention: Whether to retain `.py` sources.
        experimental_venvs_site_packages: Flag label enabling venv symlinks.
        namespace_package_files: Files marking namespace package directories.
        pyi_srcs: Direct type-definition files.
        pyi_deps: Dependencies providing type definitions.
        srcs_version: Deprecated; accepted and ignored here (Python 2 values
            are rejected in `//python:py_library.bzl`).
        distribs: Deprecated; accepted and ignored.
        licenses: Deprecated; accepted and ignored.
        feature_configs: Optional list or `select()` of extra config targets.
        **kwargs: Remaining attributes forwarded to `py_library_rule`.
    """
    _ = (distribs, licenses, srcs_version)

    common_kwargs = {
        "tags": ["manual"],
        "visibility": ["//visibility:private"],
    }
    if kwargs.get("testonly") != None:
        common_kwargs["testonly"] = kwargs["testonly"]
    if kwargs.get("target_compatible_with") != None:
        common_kwargs["target_compatible_with"] = kwargs["target_compatible_with"]

    extra_configs = []
    _maybe_add_config(
        extra_configs,
        name + "._precompile",
        precompile_config,
        {
            "precompile": precompile,
            "precompile_invalidation_mode": precompile_invalidation_mode,
            "precompile_optimize_level": precompile_optimize_level,
            "precompile_source_retention": precompile_source_retention,
        },
        common_kwargs,
    )
    _maybe_add_config(
        extra_configs,
        name + "._venv_symlinks",
        venv_symlinks_config,
        {
            "experimental_venvs_site_packages": experimental_venvs_site_packages,
            "namespace_package_files": namespace_package_files,
        },
        common_kwargs,
    )
    _maybe_add_config(
        extra_configs,
        name + "._type_checking",
        type_checking_config,
        {
            "pyi_deps": pyi_deps,
            "pyi_srcs": pyi_srcs,
        },
        common_kwargs,
    )

    if extra_configs:
        if feature_configs == None:
            kwargs["feature_configs"] = extra_configs
        elif type(feature_configs) == "tuple":
            kwargs["feature_configs"] = list(feature_configs) + extra_configs
        else:
            kwargs["feature_configs"] = feature_configs + extra_configs
    elif feature_configs != None:
        kwargs["feature_configs"] = feature_configs

    py_library_rule(name = name, **kwargs)
