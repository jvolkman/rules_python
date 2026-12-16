"""Static rule factory, validated attribute specs, and basic `py_library`.

This file never loads `@py_interface_impl`, so rulesets and non-Bzlmod builds
can load `make_py_library_rule`, `py_attr`, and `basic_py_library` directly
without triggering module extension evaluation or load cycles.
"""

load(":py_info.bzl", "PyInfo")

_DEFAULT_PY_LIBRARY_DOC = "Minimal Python library rule exporting PyInfo."

_BASE_ATTR_NAMES = (
    "data",
    "deps",
    "imports",
    "optional_attrs",
    "srcs",
    "_use_auto_exec_groups",
)

_LABEL_ATTR_KINDS = (
    "label",
    "label_keyed_string_dict",
    "label_list",
    "string_keyed_label_dict",
)

def _attr_spec_token():
    return None

def _contrib_token():
    return None

def _make_attr_spec(kind, factory, kwargs):
    if kwargs.get("mandatory"):
        fail("Contributed '{}' attributes cannot be mandatory".format(kind))
    if kind in _LABEL_ATTR_KINDS:
        default = kwargs.get("default")
        if default != None and default != [] and default != {}:
            fail(
                "Contributed '{}' attributes cannot have a non-empty default".format(
                    kind,
                ),
            )
    return struct(
        _token = _attr_spec_token,
        factory = factory,
        kind = kind,
        kwargs = dict(kwargs),
    )

def is_attr_spec(value):
    """Returns whether `value` was constructed via `py_attr.*`.

    Args:
        value: Arbitrary Starlark value to inspect.

    Returns:
        `True` if `value` was created by a `py_attr` constructor, else `False`.
    """
    return getattr(value, "_token", None) == _attr_spec_token

_PY_ATTR_FACTORIES = {
    "bool": lambda **kw: _make_attr_spec("bool", attr.bool, kw),
    "int": lambda **kw: _make_attr_spec("int", attr.int, kw),
    "int_list": lambda **kw: _make_attr_spec("int_list", attr.int_list, kw),
    "label": lambda **kw: _make_attr_spec("label", attr.label, kw),
    "label_keyed_string_dict": lambda **kw: _make_attr_spec(
        "label_keyed_string_dict",
        attr.label_keyed_string_dict,
        kw,
    ),
    "label_list": lambda **kw: _make_attr_spec("label_list", attr.label_list, kw),
    "string": lambda **kw: _make_attr_spec("string", attr.string, kw),
    "string_dict": lambda **kw: _make_attr_spec("string_dict", attr.string_dict, kw),
    "string_list": lambda **kw: _make_attr_spec("string_list", attr.string_list, kw),
    "string_list_dict": lambda **kw: _make_attr_spec(
        "string_list_dict",
        attr.string_list_dict,
        kw,
    ),
} | ({
    "string_keyed_label_dict": lambda **kw: _make_attr_spec(
        "string_keyed_label_dict",
        attr.string_keyed_label_dict,
        kw,
    ),
} if hasattr(attr, "string_keyed_label_dict") else {})

# Parallel attribute constructors that enforce optionality and empty label
# defaults before descriptors are turned into opaque Bazel `attr.*` objects.
py_attr = struct(**_PY_ATTR_FACTORIES)

def contribution(
        *,
        attrs = {},
        data_cfg = None,
        deps_aspects = [],
        deps_providers = [],
        doc = None,
        exec_groups = {},
        fragments = [],
        implementation = None,
        provider_hooks = [],
        provides = [],
        subrules = [],
        toolchains = []):
    """Constructs a validated contribution for `py.contribute` or merging.

    Args:
        attrs: Dict of `name -> py_attr.*(...)` descriptors. Keys must be
            public (no leading `_`) and non-colliding.
        data_cfg: Optional outgoing transition attached to `data` (singleton).
        deps_aspects: Additional aspects attached to `deps`.
        deps_providers: Additional provider sets accepted on `deps`.
        doc: Optional rule documentation string (singleton).
        exec_groups: Additional execution groups (non-colliding keys).
        fragments: Additional configuration fragments required by the rule.
        implementation: Optional `(ctx) -> list[Provider]` replacing the
            default minimal `py_library` implementation (singleton).
        provider_hooks: Optional additive `(ctx) -> list[Provider] | None`
            callbacks appended after `implementation(ctx)`.
        provides: Additional providers advertised on `rule(provides = ...)`.
        subrules: Additional subrules passed to `rule(subrules = ...)`.
        toolchains: Additional toolchain types passed to `rule(toolchains = ...)`.

    Returns:
        Struct accepted by `merge_contributions`.
    """
    return struct(
        _token = _contrib_token,
        attrs = dict(attrs),
        data_cfg = data_cfg,
        deps_aspects = list(deps_aspects),
        deps_providers = list(deps_providers),
        doc = doc,
        exec_groups = dict(exec_groups),
        fragments = list(fragments),
        implementation = implementation,
        provider_hooks = list(provider_hooks),
        provides = list(provides),
        subrules = list(subrules),
        toolchains = list(toolchains),
    )

def _append_unique(dest, items):
    for item in items:
        if item not in dest:
            dest.append(item)

def merge_contributions(items):
    """Merges `(feature_id, contribution)` pairs into `make_py_library_rule` kwargs.

    Args:
        items: Sequence of `(str, struct)` pairs where each value was created
            with `contribution(...)`.

    Returns:
        Dict of keyword arguments ready to unpack into `make_py_library_rule`.
    """
    extra_attrs = {}
    attr_owners = {}
    extra_exec_groups = {}
    exec_group_owners = {}
    extra_deps_aspects = []
    extra_deps_providers = []
    extra_provides = []
    extra_toolchains = []
    fragments = []
    provider_hooks = []
    subrules = []
    data_cfg = None
    data_cfg_owner = None
    doc = None
    doc_owner = None
    implementation = None
    implementation_owner = None

    for feature_id, contrib in items:
        if getattr(contrib, "_token", None) != _contrib_token:
            fail("Feature '{}' must export a value created by contribution()".format(
                feature_id,
            ))
        if contrib.doc != None:
            if doc != None:
                fail("Rule doc collision between '{}' and '{}'".format(
                    doc_owner,
                    feature_id,
                ))
            doc = contrib.doc
            doc_owner = feature_id
        if contrib.implementation != None:
            if implementation != None:
                fail("Rule implementation collision between '{}' and '{}'".format(
                    implementation_owner,
                    feature_id,
                ))
            implementation = contrib.implementation
            implementation_owner = feature_id
        if contrib.data_cfg != None:
            if data_cfg != None:
                fail("Attribute 'data' cfg collision between '{}' and '{}'".format(
                    data_cfg_owner,
                    feature_id,
                ))
            data_cfg = contrib.data_cfg
            data_cfg_owner = feature_id
        for name, spec in contrib.attrs.items():
            if not is_attr_spec(spec):
                fail("Feature '{}' attribute '{}' must be created with py_attr.*".format(
                    feature_id,
                    name,
                ))
            if name.startswith("_"):
                fail("Feature '{}' cannot contribute private attribute '{}'".format(
                    feature_id,
                    name,
                ))
            if name in _BASE_ATTR_NAMES:
                fail("Feature '{}' cannot override base attribute '{}'".format(
                    feature_id,
                    name,
                ))
            if name in attr_owners:
                fail("Attribute '{}' collision between '{}' and '{}'".format(
                    name,
                    attr_owners[name],
                    feature_id,
                ))
            attr_owners[name] = feature_id
            extra_attrs[name] = spec
        for name, group in contrib.exec_groups.items():
            if name in exec_group_owners:
                fail("Exec group '{}' collision between '{}' and '{}'".format(
                    name,
                    exec_group_owners[name],
                    feature_id,
                ))
            exec_group_owners[name] = feature_id
            extra_exec_groups[name] = group
        extra_deps_providers.extend(contrib.deps_providers)
        _append_unique(extra_deps_aspects, contrib.deps_aspects)
        _append_unique(extra_toolchains, contrib.toolchains)
        _append_unique(extra_provides, contrib.provides)
        _append_unique(fragments, contrib.fragments)
        _append_unique(subrules, contrib.subrules)
        provider_hooks.extend(contrib.provider_hooks)

    kwargs = {
        "data_cfg": data_cfg,
        "extra_attrs": extra_attrs,
        "extra_deps_aspects": extra_deps_aspects,
        "extra_deps_providers": extra_deps_providers,
        "extra_exec_groups": extra_exec_groups,
        "extra_provides": extra_provides,
        "extra_toolchains": extra_toolchains,
        "fragments": fragments,
        "implementation": implementation,
        "provider_hooks": provider_hooks,
        "subrules": subrules,
    }
    if doc != None:
        kwargs["doc"] = doc
    return kwargs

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

def _collect_imports(ctx):
    repo_dir = ctx.label.repo_name or ctx.workspace_name
    prefix = "{}/{}".format(repo_dir, ctx.label.package) if ctx.label.package else repo_dir
    direct = []
    for raw in ctx.attr.imports:
        if raw.startswith("/"):
            fail("Import path '{}' must be relative".format(raw), attr = "imports")
        normalized = _normalize_path("{}/{}".format(prefix, raw))
        if normalized == ".." or normalized.startswith("../"):
            fail(
                "Import path '{}' escapes the runfiles root".format(raw),
                attr = "imports",
            )
        direct.append(normalized)
    transitive = [
        dep[PyInfo].imports
        for dep in ctx.attr.deps
        if PyInfo in dep
    ]
    return depset(direct = direct, transitive = transitive)

def _default_py_library_impl(ctx):
    direct_sources = [f for f in ctx.files.srcs if f.extension == "py"]
    transitive_sources = depset(
        direct = direct_sources,
        transitive = [
            dep[PyInfo].transitive_sources
            for dep in ctx.attr.deps
            if PyInfo in dep
        ],
        order = "postorder",
    )
    runfiles = ctx.runfiles(files = ctx.files.data).merge_all([
        target[DefaultInfo].default_runfiles
        for target in ctx.attr.deps + ctx.attr.data
    ])
    return [
        DefaultInfo(
            files = depset(ctx.files.srcs),
            default_runfiles = runfiles,
        ),
        PyInfo(
            imports = _collect_imports(ctx),
            transitive_sources = transitive_sources,
        ),
        coverage_common.instrumented_files_info(
            ctx,
            dependency_attributes = ["deps", "data"],
            extensions = ["py"],
            source_attributes = ["srcs"],
        ),
    ]

def make_py_library_rule(
        *,
        doc = _DEFAULT_PY_LIBRARY_DOC,
        implementation = None,
        provider_hooks = [],
        extra_attrs = {},
        extra_deps_providers = [],
        extra_deps_aspects = [],
        data_cfg = None,
        extra_exec_groups = {},
        extra_toolchains = [],
        extra_provides = [],
        subrules = [],
        fragments = []):
    """Creates a `py_library` rule sharing the neutral base contract.

    Args:
        doc: Documentation string passed to `rule()`.
        implementation: Optional `(ctx) -> list[Provider]` replacing the
            default minimal `py_library` implementation.
        provider_hooks: Optional additive `(ctx) -> list[Provider] | None`
            callbacks run after `implementation(ctx)`.
        extra_attrs: Additional rule attributes (either `py_attr.*` specs or
            raw `attr.*` descriptors). Must not collide with base attributes
            (`data`, `deps`, `imports`, `srcs`, `_use_auto_exec_groups`).
        extra_deps_providers: Extra provider lists accepted on `deps` in
            addition to `[PyInfo]`.
        extra_deps_aspects: Extra aspects attached to `deps`.
        data_cfg: Optional outgoing transition attached to `data`.
        extra_exec_groups: Extra execution groups passed to `rule()`.
        extra_toolchains: Extra toolchain types passed to `rule()`.
        extra_provides: Extra providers advertised in addition to `PyInfo`.
        subrules: Extra subrules passed to `rule()`.
        fragments: Extra configuration fragments passed to `rule()`.

    Returns:
        A Bazel rule callable (assign to a top-level symbol such as
        `py_library`).
    """
    data_kwargs = {"allow_files": True}
    if data_cfg != None:
        data_kwargs["cfg"] = data_cfg
    deps_kwargs = {"providers": [[PyInfo]] + list(extra_deps_providers)}
    if extra_deps_aspects:
        deps_kwargs["aspects"] = list(extra_deps_aspects)
    attrs = {
        "data": attr.label_list(**data_kwargs),
        "deps": attr.label_list(**deps_kwargs),
        "imports": attr.string_list(),
        "srcs": attr.label_list(
            allow_files = True,
            flags = ["DIRECT_COMPILE_TIME_INPUT"],
        ),
        "_use_auto_exec_groups": attr.bool(default = True),
    }
    for name, value in extra_attrs.items():
        if name in _BASE_ATTR_NAMES:
            fail("extra_attrs cannot override base attribute '{}'".format(name))
        attrs[name] = value.factory(**value.kwargs) if is_attr_spec(value) else value

    base_impl = implementation or _default_py_library_impl
    hooks = tuple(provider_hooks)
    if hooks:
        def _wrapped_impl(ctx):
            providers = list(base_impl(ctx))
            for hook in hooks:
                extra = hook(ctx)
                if extra:
                    providers.extend(extra)
            return providers

        rule_impl = _wrapped_impl
    else:
        rule_impl = base_impl

    provides = [PyInfo]
    _append_unique(provides, extra_provides)

    return rule(
        doc = doc,
        implementation = rule_impl,
        attrs = attrs,
        exec_groups = dict(extra_exec_groups),
        fragments = list(fragments),
        provides = provides,
        subrules = list(subrules),
        toolchains = list(extra_toolchains),
    )

basic_py_library = make_py_library_rule()
