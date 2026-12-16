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
"""Precompile library feature for Python targets."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(
    "@py_interface//:py_info.bzl",
    "PyLibraryFeatureInfo",
    "PyLibraryFeatureResult",
)
load(
    ":attributes.bzl",
    "PrecompileAttr",
    "PrecompileInvalidationModeAttr",
    "PrecompileSourceRetentionAttr",
)
load(":common.bzl", "actions_run", "filter_to_py_srcs", "is_py_source")
load(":common_labels.bzl", "labels")
load(
    ":flags.bzl",
    "CompilationMode",
    "PrecompileFlag",
    "PrecompileSourceRetentionFlag",
)
load(":py_interpreter_program.bzl", "PyInterpreterProgramInfo")
load(":py_library_configs.bzl", "PrecompileConfigInfo", "find_feature_config")
load(":py_precompile_info.bzl", "PyPrecompileInfo")
load(":toolchain_types.bzl", "EXEC_TOOLS_TOOLCHAIN_TYPE", "TARGET_TOOLCHAIN_TYPE")

def _effective_source_retention(attr_value, flag_value):
    if attr_value == PrecompileSourceRetentionAttr.INHERIT:
        attr_value = flag_value
    if attr_value not in (
        PrecompileSourceRetentionAttr.KEEP_SOURCE,
        PrecompileSourceRetentionAttr.OMIT_SOURCE,
    ):
        fail("Unexpected final precompile_source_retention value: {}".format(
            repr(attr_value),
        ))
    return attr_value

def _run_precompile_feature(feature_ctx, data):
    """Library feature callback that precompiles direct sources to `.pyc`."""
    config = find_feature_config(feature_ctx, PrecompileConfigInfo)
    if config != None:
        precompile_attr = config.precompile
        source_retention_attr = config.precompile_source_retention
        invalidation_mode = config.precompile_invalidation_mode
        optimize_level = config.precompile_optimize_level
    else:
        precompile_attr = feature_ctx.attrs.get("precompile", PrecompileAttr.INHERIT)
        source_retention_attr = feature_ctx.attrs.get(
            "precompile_source_retention",
            PrecompileSourceRetentionAttr.INHERIT,
        )
        invalidation_mode = feature_ctx.attrs.get(
            "precompile_invalidation_mode",
            PrecompileInvalidationModeAttr.AUTO,
        )
        optimize_level = feature_ctx.attrs.get("precompile_optimize_level", 0)

    if (data.exec_tools == None or
        data.exec_tools.precompiler == None or
        data.target_runtime == None):
        precompile = PrecompileAttr.DISABLED
    elif data.precompile_flag == PrecompileFlag.FORCE_ENABLED:
        precompile = PrecompileAttr.ENABLED
    elif data.precompile_flag == PrecompileFlag.FORCE_DISABLED:
        precompile = PrecompileAttr.DISABLED
    else:
        precompile = precompile_attr

    should_precompile = precompile != PrecompileAttr.DISABLED
    source_retention = _effective_source_retention(
        source_retention_attr,
        data.source_retention_flag,
    )
    keep_source = (
        not should_precompile or
        source_retention == PrecompileSourceRetentionAttr.KEEP_SOURCE
    )

    pyc_files = []
    omit_sources = []
    py_to_pyc_map = {}
    for src in feature_ctx.direct_sources:
        pyc = None
        if should_precompile:
            pyc = _precompile(
                feature_ctx,
                data,
                src,
                use_pycache = keep_source,
                invalidation_mode = invalidation_mode,
                optimize_level = optimize_level,
            )
        if pyc:
            pyc_files.append(pyc)
            py_to_pyc_map[src] = pyc
        if not keep_source and pyc:
            omit_sources.append(src)

    if feature_ctx.kind == "library":
        is_required = (
            precompile_attr == PrecompileAttr.ENABLED or
            data.precompile_flag == PrecompileFlag.FORCE_ENABLED
        )
    else:
        is_required = precompile_attr == PrecompileAttr.ENABLED

    required_pyc_files = pyc_files if is_required else []
    implicit_pyc_files = [] if is_required else pyc_files
    implicit_pyc_source_files = filter_to_py_srcs(feature_ctx.direct_sources)

    dep_infos = [
        dep[PyPrecompileInfo]
        for dep in feature_ctx.deps
        if PyPrecompileInfo in dep
    ]
    precompile_info = PyPrecompileInfo(
        direct_pyc_files = depset(required_pyc_files),
        transitive_pyc_files = depset(
            direct = required_pyc_files,
            transitive = [info.transitive_pyc_files for info in dep_infos],
        ),
        direct_implicit_pyc_files = depset(implicit_pyc_files),
        transitive_implicit_pyc_files = depset(
            direct = implicit_pyc_files,
            transitive = [info.transitive_implicit_pyc_files for info in dep_infos],
        ),
        transitive_implicit_pyc_source_files = depset(
            direct = implicit_pyc_source_files,
            transitive = [
                info.transitive_implicit_pyc_source_files
                for info in dep_infos
            ],
        ),
        direct_py_to_pyc = py_to_pyc_map,
    )

    return PyLibraryFeatureResult(
        default_outputs = depset(required_pyc_files),
        omit_sources = omit_sources,
        providers = [precompile_info],
    )

def _precompile(
        feature_ctx,
        data,
        src,
        *,
        use_pycache,
        invalidation_mode,
        optimize_level):
    """Compile a single `.py` file to `.pyc`."""
    if feature_ctx.label.package != src.owner.package:
        return None
    if src.is_directory or not is_py_source(src):
        return None

    precompiler = data.exec_tools.precompiler
    if (PyInterpreterProgramInfo not in precompiler and
        not precompiler[DefaultInfo].files_to_run):
        fail(("Unrecognized precompiler: target '{}' does not provide " +
              "PyInterpreterProgramInfo nor appears to be executable").format(
            precompiler,
        ))

    target_runtime = data.target_runtime
    stem = src.basename[:-(len(src.extension) + 1)]
    if use_pycache:
        if not hasattr(target_runtime, "pyc_tag") or not target_runtime.pyc_tag:
            return None
        pyc_path = "__pycache__/{stem}.{tag}.pyc".format(
            stem = stem,
            tag = target_runtime.pyc_tag,
        )
    else:
        pyc_path = "{}.pyc".format(stem)

    pyc = feature_ctx.actions.declare_file(pyc_path, sibling = src)

    if invalidation_mode == PrecompileInvalidationModeAttr.AUTO:
        if feature_ctx.compilation_mode == CompilationMode.OPT:
            invalidation_mode = PrecompileInvalidationModeAttr.UNCHECKED_HASH
        else:
            invalidation_mode = PrecompileInvalidationModeAttr.CHECKED_HASH

    precompile_request_args = feature_ctx.actions.args()
    precompile_request_args.use_param_file("@%s", use_always = True)
    precompile_request_args.set_param_file_format("multiline")
    precompile_request_args.add("--invalidation_mode", invalidation_mode)
    precompile_request_args.add("--src", src)
    precompile_request_args.add("--src_name", src.short_path)
    precompile_request_args.add("--pyc", pyc)
    precompile_request_args.add("--optimize", str(optimize_level))

    version_info = target_runtime.interpreter_version_info
    python_version = "{}.{}".format(version_info.major, version_info.minor)
    precompile_request_args.add("--python_version", python_version)

    actions_run(
        feature_ctx,
        executable = precompiler,
        arguments = [precompile_request_args],
        inputs = [src],
        outputs = [pyc],
        exec_tools = data.exec_tools,
        toolchain = feature_ctx.toolchain_type,
        mnemonic = "PyCompile",
        progress_message = "Python precompiling %{input} into %{output}",
    )
    return pyc

def _precompile_feature_impl(ctx):
    exec_tools_tc = ctx.toolchains[EXEC_TOOLS_TOOLCHAIN_TYPE]
    target_tc = ctx.toolchains[TARGET_TOOLCHAIN_TYPE]
    return [PyLibraryFeatureInfo(
        name = "rules_python:precompile",
        implementation = _run_precompile_feature,
        data = struct(
            exec_tools = exec_tools_tc.exec_tools if exec_tools_tc != None else None,
            precompile_flag = ctx.attr._precompile_flag[BuildSettingInfo].value,
            source_retention_flag = PrecompileSourceRetentionFlag.get_effective_value(ctx),
            target_runtime = target_tc.py3_runtime if target_tc != None else None,
        ),
    )]

precompile_feature = rule(
    doc = "Library feature that precompiles Python sources into .pyc files.",
    implementation = _precompile_feature_impl,
    attrs = {
        "_precompile_flag": attr.label(
            default = labels.PRECOMPILE,
            providers = [BuildSettingInfo],
        ),
        "_precompile_source_retention_flag": attr.label(
            default = labels.PRECOMPILE_SOURCE_RETENTION,
            providers = [BuildSettingInfo],
        ),
    },
    provides = [PyLibraryFeatureInfo],
    toolchains = [
        config_common.toolchain_type(TARGET_TOOLCHAIN_TYPE, mandatory = False),
        config_common.toolchain_type(EXEC_TOOLS_TOOLCHAIN_TYPE, mandatory = False),
    ],
)
