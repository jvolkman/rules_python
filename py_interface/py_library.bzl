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

def _collect_imports(ctx, *, include_direct = True, extra_imports = depset()):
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
    transitive = [
        dep[PyInfo].imports
        for dep in ctx.attr.deps
        if PyInfo in dep
    ]
    if extra_imports:
        transitive.append(extra_imports)
    return depset(direct = direct, transitive = transitive)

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
            features (neutral `py_library` passes `{}`).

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
            feature_configs = getattr(ctx.attr, "feature_configs", []),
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

def _py_library_impl(ctx, *, extra_attrs = {}):
    _validate_srcs(ctx)
    direct_sources = [f for f in ctx.files.srcs if _is_direct_source(f)]
    feature_result = run_library_features(
        ctx,
        attrs = extra_attrs,
        direct_sources = direct_sources,
        deps = ctx.attr.deps,
        kind = "library",
    )
    imports = _collect_imports(
        ctx,
        include_direct = not feature_result.omit_direct_imports,
        extra_imports = feature_result.extra_imports,
    )
    required_py = [f for f in feature_result.keep_sources if f.extension == "py"]
    dep_sources = [
        dep[PyInfo].transitive_sources
        for dep in ctx.attr.deps
        if PyInfo in dep
    ]
    if feature_result.extra_transitive_sources:
        dep_sources.append(feature_result.extra_transitive_sources)
    transitive_sources = depset(
        direct = required_py,
        transitive = dep_sources,
        order = "postorder",
    )
    py_info = PyInfo(
        imports = imports,
        transitive_sources = transitive_sources,
    )
    output_groups = dict(feature_result.output_groups)
    output_groups.setdefault("compilation_prerequisites_INTERNAL_", transitive_sources)
    output_groups.setdefault("compilation_outputs", transitive_sources)
    runfiles_direct = required_py if feature_result.include_srcs_in_runfiles else []
    return [
        DefaultInfo(
            files = depset(
                direct = feature_result.keep_sources,
                transitive = [feature_result.default_outputs],
            ),
            runfiles = ctx.runfiles(
                files = runfiles_direct,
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

_DEFAULT_PY_LIBRARY_DOC = (
    "Minimal Python library rule whose optional behavior is supplied " +
    "through @py_interface//:library_features_toolchain_type."
)

_BASE_ATTR_NAMES = (
    "data",
    "deps",
    "feature_configs",
    "imports",
    "srcs",
    "_use_auto_exec_groups",
)

def make_py_library_rule(
        *,
        doc = _DEFAULT_PY_LIBRARY_DOC,
        extra_attrs = {},
        extra_deps_providers = [],
        extra_exec_groups = {}):
    """Creates a `py_library` rule backed by the neutral implementation.

    Args:
        doc: Documentation string passed to `rule()`.
        extra_attrs: Additional rule attributes forwarded as raw `ctx.attr`
            values into `feature_ctx.attrs`. Keys must not collide with base
            attributes (`data`, `deps`, `feature_configs`, `imports`, `srcs`,
            `_use_auto_exec_groups`).
        extra_deps_providers: Extra provider lists accepted on `deps` in
            addition to `[PyInfo]`.
        extra_exec_groups: Extra execution groups passed to `rule()`.

    Returns:
        A Bazel rule callable (assign to a top-level symbol such as
        `py_library`).
    """
    for name in extra_attrs:
        if name in _BASE_ATTR_NAMES:
            fail("extra_attrs cannot override base attribute '{}'".format(name))
    extra_attr_names = tuple(sorted(extra_attrs.keys()))
    attrs = {
        "data": attr.label_list(allow_files = True),
        "deps": attr.label_list(
            providers = [[PyInfo]] + list(extra_deps_providers),
        ),
        "feature_configs": attr.label_list(
            doc = (
                "Optional targets supplying per-target config providers to " +
                "library features."
            ),
        ),
        "imports": attr.string_list(),
        "srcs": attr.label_list(
            allow_files = True,
            flags = ["DIRECT_COMPILE_TIME_INPUT"],
        ),
        "_use_auto_exec_groups": attr.bool(default = True),
    }
    attrs.update(extra_attrs)

    def _impl(ctx):
        return _py_library_impl(
            ctx,
            extra_attrs = {
                name: getattr(ctx.attr, name)
                for name in extra_attr_names
                if hasattr(ctx.attr, name)
            },
        )

    return rule(
        doc = doc,
        implementation = _impl,
        attrs = attrs,
        exec_groups = dict(extra_exec_groups),
        provides = [PyInfo],
        toolchains = [
            config_common.toolchain_type(
                LIBRARY_FEATURES_TOOLCHAIN_TYPE,
                mandatory = False,
            ),
        ],
    )

py_library = make_py_library_rule()
