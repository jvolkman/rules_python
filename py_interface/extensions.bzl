"""Bzlmod module extension assembling `@py_interface_impl`."""

_FACTORY_LABEL = str(Label("//:factory.bzl"))

def _impl_repo_impl(repository_ctx):
    mode = repository_ctx.attr.mode
    repository_ctx.file(
        "BUILD.bazel",
        'exports_files(["features.bzl", "py_library.bzl"])\n',
        executable = False,
    )

    if mode == "override":
        lib_content = "\n".join([
            '"""Root-overridden py_library re-export."""',
            "",
            "load({}, _py_library = {})".format(
                repr(repository_ctx.attr.override_bzl),
                repr(repository_ctx.attr.override_symbol),
            ),
            "",
            "py_library = _py_library",
            "",
        ])
    elif mode == "contribute":
        loads = [
            'load({}, "make_py_library_rule", "merge_contributions")'.format(
                repr(_FACTORY_LABEL),
            ),
        ]
        entries = []
        for i, (feature_id, bzl, symbol) in enumerate(zip(
            repository_ctx.attr.feature_ids,
            repository_ctx.attr.contrib_bzls,
            repository_ctx.attr.contrib_symbols,
        )):
            alias = "_c{}".format(i)
            loads.append("load({}, {} = {})".format(
                repr(bzl),
                alias,
                repr(symbol),
            ))
            entries.append("    ({}, {}),".format(repr(feature_id), alias))
        lib_content = "\n".join(
            [
                '"""Auto-constructed py_library merged from registered contributions."""',
                "",
            ] +
            loads +
            [
                "",
                "py_library = make_py_library_rule(**merge_contributions([",
            ] +
            entries +
            [
                "]))",
                "",
            ],
        )
    else:
        lib_content = "\n".join([
            '"""Default minimal py_library re-export."""',
            "",
            "load({}, _py_library = {})".format(
                repr(_FACTORY_LABEL),
                repr("basic_py_library"),
            ),
            "",
            "py_library = _py_library",
            "",
        ])

    feature_lines = [
        "    {}: True,".format(repr(fid))
        for fid in sorted(repository_ctx.attr.feature_ids)
    ]
    features_content = "\n".join(
        [
            '"""Enabled canonical `<module>:<feature>` IDs for py_library."""',
            "",
            "FEATURES = {" if feature_lines else "FEATURES = {}",
        ] +
        (feature_lines + ["}"] if feature_lines else []) +
        [""],
    )

    repository_ctx.file("py_library.bzl", lib_content, executable = False)
    repository_ctx.file("features.bzl", features_content, executable = False)

_py_interface_impl_repo = repository_rule(
    implementation = _impl_repo_impl,
    attrs = {
        "contrib_bzls": attr.string_list(),
        "contrib_symbols": attr.string_list(),
        "feature_ids": attr.string_list(),
        "mode": attr.string(
            default = "basic",
            values = ["basic", "contribute", "override"],
        ),
        "override_bzl": attr.string(),
        "override_symbol": attr.string(),
    },
)

def _py_impl(module_ctx):
    disabled = {}
    override = None
    root_contributes = []
    other_contributes = []
    seen_ids = {}

    for mod in module_ctx.modules:
        for tag in mod.tags.disable:
            if not mod.is_root:
                fail("py.disable may only be called from the root module (called by '{}')".format(
                    mod.name,
                ))
            for fid in tag.features:
                disabled[fid] = True

        for tag in mod.tags.override:
            if not mod.is_root:
                fail("py.override may only be called from the root module (called by '{}')".format(
                    mod.name,
                ))
            if override != None:
                fail("py.override may be called at most once in the root module")
            override = struct(
                bzl = str(tag.bzl),
                features = sorted({fid: True for fid in tag.features}.keys()),
                symbol = tag.symbol,
            )

        for tag in mod.tags.contribute:
            if not mod.name:
                fail("py.contribute requires module(name = ...) to be set in MODULE.bazel")
            if not tag.name or ":" in tag.name:
                fail("py.contribute name must be non-empty and must not contain ':', got {}".format(
                    repr(tag.name),
                ))
            feature_id = "{}:{}".format(mod.name, tag.name)
            if feature_id in seen_ids:
                fail("Duplicate py.contribute feature '{}'".format(feature_id))
            seen_ids[feature_id] = True
            entry = (feature_id, str(tag.bzl), tag.symbol)
            if mod.is_root:
                root_contributes.append(entry)
            else:
                other_contributes.append(entry)

    if override != None:
        if root_contributes:
            fail(
                ("Root module cannot combine py.override with py.contribute ({}); " +
                 "remove the py.contribute tags or wrap the override rule directly.").format(
                    ", ".join([entry[0] for entry in root_contributes]),
                ),
            )
        _py_interface_impl_repo(
            name = "py_interface_impl",
            feature_ids = override.features,
            mode = "override",
            override_bzl = override.bzl,
            override_symbol = override.symbol,
        )
    else:
        active = sorted(
            [
                entry
                for entry in other_contributes + root_contributes
                if entry[0] not in disabled
            ],
            key = lambda entry: entry[0],
        )
        if active:
            _py_interface_impl_repo(
                name = "py_interface_impl",
                contrib_bzls = [entry[1] for entry in active],
                contrib_symbols = [entry[2] for entry in active],
                feature_ids = [entry[0] for entry in active],
                mode = "contribute",
            )
        else:
            _py_interface_impl_repo(
                name = "py_interface_impl",
                mode = "basic",
            )

    if hasattr(module_ctx, "extension_metadata"):
        return module_ctx.extension_metadata(reproducible = True)
    return None

_contribute = tag_class(
    doc = "Contributes a named feature to `@py_interface//:py_library.bzl`.",
    attrs = {
        "bzl": attr.label(
            doc = "Label of the .bzl file exporting the `contribution(...)` value.",
            mandatory = True,
        ),
        "name": attr.string(
            doc = "Feature name (auto-namespaced as `<module.name>:<name>`).",
            mandatory = True,
        ),
        "symbol": attr.string(
            default = "CONTRIBUTION",
            doc = "Exported symbol name in `bzl`.",
        ),
    },
)

_disable = tag_class(
    doc = "Root-only: disables `<module>:<name>` contributions before loading them.",
    attrs = {
        "features": attr.string_list(
            doc = "Canonical `<module>:<name>` feature IDs to omit.",
            mandatory = True,
        ),
    },
)

_override = tag_class(
    doc = "Root-only: replaces `@py_interface//:py_library.bzl` with a custom rule.",
    attrs = {
        "bzl": attr.label(
            doc = "Label of the .bzl file exporting the replacement rule.",
            mandatory = True,
        ),
        "features": attr.string_list(
            doc = "Self-declared canonical `<module>:<name>` feature IDs.",
        ),
        "symbol": attr.string(
            default = "py_library",
            doc = "Exported rule symbol name in `bzl`.",
        ),
    },
)

py = module_extension(
    doc = "Configures `@py_interface//:py_library.bzl` and load-time `FEATURES`.",
    implementation = _py_impl,
    tag_classes = {
        "contribute": _contribute,
        "disable": _disable,
        "override": _override,
    },
)
