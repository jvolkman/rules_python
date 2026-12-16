"""Thin, feature-extensible py_library rule and feature runner."""

load(":py_info.bzl", "PyInfo")

LIBRARY_FEATURES_TOOLCHAIN_TYPE = Label("//:library_features_toolchain_type")

def _is_direct_source(f):
    return f.is_directory or f.extension in ("py", "pyc")

def _normalize_path(path):
    parts = []
    for part in path.split("/"):
        if not part or part == ".":
            continue
        if part == "..":
            if parts and parts[-1] != "..":
                parts.pop()
            else:
                parts.append("..")
        else:
            parts.append(part)
    return "/".join(parts) if parts else "."

def _validate_srcs(ctx):
    for target in ctx.attr.srcs:
        files = target[DefaultInfo].files.to_list()
        if not files and PyInfo in target:
            continue
        if any([_is_direct_source(f) for f in files]):
            continue
        fail(
            ("{} does not produce any py_library srcs files " +
             "(expected .py, .pyc, or directory) and is not an empty target " +
             "providing PyInfo").format(target.label),
            attr = "srcs",
        )

def _collect_imports(ctx, *, include_direct = True):
    direct = []
    if include_direct:
        repo_dir = ctx.label.repo_name or ctx.workspace_name
        prefix = "{}/{}".format(repo_dir, ctx.label.package) if ctx.label.package else repo_dir
        for raw in ctx.attr.imports:
            expanded = ctx.expand_make_variables("imports", raw, {})
            if expanded.startswith("/"):
                continue
            normalized = _normalize_path("{}/{}".format(prefix, expanded))
            if normalized == ".." or normalized.startswith("../"):
                fail("Path '{}' references a path above the execution root".format(raw))
            direct.append(normalized)
    return depset(
        direct = direct,
        transitive = [
            dep[PyInfo].imports
            for dep in ctx.attr.deps
            if PyInfo in dep
        ],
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
        attrs: dict of optional rule-specific attribute values exposed to
            features (neutral `py_library` passes `{}`).

    Returns:
        Struct with `providers`, `default_outputs`, `runfiles_files`,
        `output_groups`, `keep_sources`, `omit_sources`, and
        `omit_direct_imports`.
    """
    toolchain = ctx.toolchains[LIBRARY_FEATURES_TOOLCHAIN_TYPE]
    providers = []
    default_outputs = []
    runfiles_files = []
    output_groups = {}
    omit_sources = {}
    omit_direct_imports = False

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

    keep_sources = [f for f in direct_sources if f not in omit_sources]
    return struct(
        default_outputs = depset(transitive = default_outputs),
        keep_sources = keep_sources,
        omit_direct_imports = omit_direct_imports,
        omit_sources = omit_sources,
        output_groups = output_groups,
        providers = providers,
        runfiles_files = depset(transitive = runfiles_files),
    )

def _py_library_impl(ctx):
    _validate_srcs(ctx)
    direct_sources = [f for f in ctx.files.srcs if _is_direct_source(f)]
    feature_result = run_library_features(
        ctx,
        direct_sources = direct_sources,
        deps = ctx.attr.deps,
        kind = "library",
    )
    imports = _collect_imports(
        ctx,
        include_direct = not feature_result.omit_direct_imports,
    )
    required_py = [f for f in feature_result.keep_sources if f.extension == "py"]
    transitive_sources = depset(
        direct = required_py,
        transitive = [
            dep[PyInfo].transitive_sources
            for dep in ctx.attr.deps
            if PyInfo in dep
        ],
        order = "postorder",
    )
    py_info = PyInfo(
        imports = imports,
        transitive_sources = transitive_sources,
    )
    output_groups = dict(feature_result.output_groups)
    output_groups.setdefault("compilation_outputs", transitive_sources)
    return [
        DefaultInfo(
            files = depset(
                direct = feature_result.keep_sources,
                transitive = [feature_result.default_outputs],
            ),
            runfiles = ctx.runfiles(
                transitive_files = feature_result.runfiles_files,
                collect_default = True,
            ),
        ),
        py_info,
        coverage_common.instrumented_files_info(
            ctx,
            dependency_attributes = ["deps", "data"],
            extensions = ["py"],
            source_attributes = ["srcs"],
        ),
        OutputGroupInfo(**output_groups),
    ] + feature_result.providers

py_library = rule(
    doc = (
        "Minimal Python library rule whose optional behavior is supplied " +
        "through @py_interface//:library_features_toolchain_type."
    ),
    implementation = _py_library_impl,
    attrs = {
        "data": attr.label_list(allow_files = True),
        "deps": attr.label_list(providers = [PyInfo]),
        "imports": attr.string_list(),
        "srcs": attr.label_list(allow_files = True),
        "_use_auto_exec_groups": attr.bool(default = True),
    },
    provides = [PyInfo],
    toolchains = [
        config_common.toolchain_type(
            LIBRARY_FEATURES_TOOLCHAIN_TYPE,
            mandatory = False,
        ),
    ],
)
