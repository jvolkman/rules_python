"""Provider and types for virtual-environment symlink entries."""

def _VenvSymlinkKind_typedef():
    """An enum of types of venv directories.

    :::{field} BIN
    :type: object

    Indicates to create paths under the directory that has binaries
    within the venv.
    :::

    :::{field} LIB
    :type: object

    Indicates to create paths under the venv's site-packages directory.
    :::

    :::{field} INCLUDE
    :type: object

    Indicates to create paths under the venv's include directory.
    :::

    :::{field} DATA
    :type: object

    Indicates to create paths under the venv's data directory.
    :::
    """

# buildifier: disable=name-conventions
VenvSymlinkKind = struct(
    TYPEDEF = _VenvSymlinkKind_typedef,
    BIN = "BIN",
    LIB = "LIB",
    INCLUDE = "INCLUDE",
    DATA = "DATA",
)

def _check_arg_type(name, required_type, value):
    """Check that a value is of an expected type."""
    value_type = type(value)
    if value_type != required_type:
        fail("parameter '{}' got value of type '{}', want '{}'".format(
            name,
            value_type,
            required_type,
        ))

def _VenvSymlinkEntry_init(**kwargs):
    kwargs.setdefault("link_to_file", None)
    link_to_subpaths = kwargs.get("link_to_subpaths")
    if link_to_subpaths == None:
        kwargs["link_to_subpaths"] = depset()
        return kwargs
    _check_arg_type("link_to_subpaths", "depset", link_to_subpaths)
    return kwargs

# A provider is used for memory efficiency.
# buildifier: disable=name-conventions
VenvSymlinkEntry, _ = provider(
    doc = """
An entry in `PyVenvSymlinksInfo.venv_symlinks`.
""",
    init = _VenvSymlinkEntry_init,
    fields = {
        "files": """
:type: depset[File]

Files backing this entry in runfiles. Entries may be regular `File` objects or
directory artifacts (`File.is_directory`).

A directory artifact's contents aren't known at analysis time, so conflict
merging can't look inside one. To make an entry backed by a directory artifact
mergeable, list the files under `link_to_path` in {obj}`link_to_subpaths`;
conflict merging then uses those paths instead of `files`, and `files` only
supplies runfiles. If {obj}`link_to_subpaths` is empty, the entry is linked as
a single unit (`venv_path` to `link_to_path`) and can't be merged: analysis
fails if another entry's files have to be created under its `venv_path`.

Conflict merging occurs when multiple targets have overlapping `venv_path`
paths, e.g. if one adds files to `venv_path=a/` and another adds files to
`venv_path=a/b/`.
""",
        "kind": """
:type: str

One of the {obj}`VenvSymlinkKind` values. It represents which directory within
the venv to create the path under.
""",
        "link_to_file": """
:type: File | None

A file that `venv_path` should point to. The file to link to should also be in
`files`.

:::{versionadded} 1.7.0
:::
""",
        "link_to_path": """
:type: str | None

A runfiles-root relative path that `venv_path` will symlink to (if
`link_to_file` is `None`). If `None`, it means to not create it in the venv.
""",
        "link_to_subpaths": """
:type: depset[str]

:::{include} /_includes/experimental_api.md
:::

Relative paths of the files under `link_to_path`, for entries whose `files`
are directory artifacts (`File.is_directory`) and whose `link_to_path` is a
directory. Optional. When non-empty, it must list every file under
`link_to_path`, and conflict merging uses these paths instead of `files`
(`files` then only supplies runfiles). When empty, the entry is linked as a
single unit and can't be merged with entries under its `venv_path`.

This is for entries whose target isn't a single `File`, so it's mutually
exclusive with `link_to_file`: `link_to_file` is only used when an entry
doesn't conflict, whereas `link_to_subpaths` is only used during conflict
merging.

:::{versionadded} VERSION_NEXT_FEATURE
:::
""",
        "package": """
:type: str | None

Represents the PyPI package name that the code originates from. It is normalized
according to PEP 440 with all `-` replaced with `_`, i.e. the same as the
package name in the hub repository that it would come from.
""",
        "venv_path": """
:type: str

A path relative to the `kind` directory within the venv.
""",
        "version": """
:type: str | None

Represents the PyPI package version that the code originates from. It is the
version as it is spelled in the name of the `.dist-info` directory, which the
installers normalize according to the PEP 440 standard.

:::{versionchanged} VERSION_NEXT_PATCH
The version is no longer normalized by `rules_python`.
:::
""",
    },
)

PyVenvSymlinksInfo = provider(
    doc = "Venv symlink entries emitted and propagated by venv_symlinks.",
    fields = {
        "venv_symlinks": """
:type: depset[VenvSymlinkEntry]

Transitive symlink entries to materialize inside a consuming binary's venv.
""",
    },
)
