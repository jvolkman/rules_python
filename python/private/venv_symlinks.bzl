"""Venv symlink library feature for Python targets."""

load("@bazel_skylib//lib:paths.bzl", "paths")
load(
    "@py_interface//:py_info.bzl",
    "PyLibraryFeatureInfo",
    "PyLibraryFeatureResult",
)
load(":normalize_name.bzl", "normalize_name")
load(
    ":py_library_configs.bzl",
    "TypeCheckingConfigInfo",
    "VenvSymlinksConfigInfo",
    "find_feature_config",
)
load(":py_venv_symlinks_info.bzl", "PyVenvSymlinksInfo")
load(":venv_runfiles.bzl", "get_venv_symlinks")

def get_package_and_version(data_files):
    """Return package name and version.

    If the package comes from PyPI then it will have a `.dist-info` as part of
    `data`, which allows us to get the name of the package and its version.

    Args:
        data_files: {type}`list[File]` the files in the library's `data`
            attribute.

    Returns:
        {type}`tuple[str | None, str | None]` the distribution name, lowercased
        with runs of `-`, `_` and `.` turned into `_` (e.g.
        `google_cloud_storage`), and the version as it is spelled in the name
        of the `.dist-info` directory; `(None, None)` without a
        `.dist-info/METADATA` file.
    """
    dist_info_metadata = None
    for d in data_files:
        # Work on case-insensitive filesystems.
        if d.basename.lower() != "metadata":
            continue
        if d.dirname.endswith(".dist-info"):
            dist_info_metadata = d

    if not dist_info_metadata:
        return None, None

    # Include the normalized package name so consuming binaries can replace
    # matching `.dist-info` directories when multiple versions collide.
    dist_info_dir = paths.basename(dist_info_metadata.dirname)
    package, _, _suffix = dist_info_dir.rpartition(".dist-info")
    package, _, version_str = package.rpartition("-")
    return (
        normalize_name(package),
        version_str,
    )

def _collect_direct_symlinks(
        feature_ctx,
        *,
        namespace_package_files,
        pyi_srcs):
    """Computes direct `VenvSymlinkEntry` values for a site-packages library."""
    raw_imports = list(feature_ctx.raw_imports)
    if len(raw_imports) == 0:
        fail("When venvs_site_packages is enabled, exactly one `imports` " +
             "value must be specified, got 0")
    if len(raw_imports) > 1:
        fail("When venvs_site_packages is enabled, exactly one `imports` " +
             "value must be specified, got {}".format(raw_imports))

    site_packages_root = paths.normalize(paths.join(
        feature_ctx.label.package,
        raw_imports[0],
    ))

    # Prevent escaping out of the repo root.
    if site_packages_root.startswith("../") or site_packages_root == "..":
        fail(("Invalid `imports` value '{}': resolves to '{}' which is " +
              "above the repo root").format(
            raw_imports[0],
            site_packages_root,
        ))

    src_files = [
        f
        for target in feature_ctx.srcs
        for f in target[DefaultInfo].files.to_list()
    ]
    data_files = [
        f
        for target in feature_ctx.data
        for f in target[DefaultInfo].files.to_list()
    ]
    package, version_str = get_package_and_version(data_files)
    return get_venv_symlinks(
        feature_ctx,
        src_files + data_files + pyi_srcs,
        package,
        version_str,
        site_packages_root = site_packages_root,
        namespace_package_files = namespace_package_files,
    )

def _run_venv_symlinks_feature(feature_ctx, _data):
    """Library feature callback that emits and propagates `PyVenvSymlinksInfo`."""
    direct_symlinks = []
    omit_direct_imports = False
    venv_config = find_feature_config(feature_ctx, VenvSymlinksConfigInfo)
    if feature_ctx.kind == "library" and venv_config != None and venv_config.enabled:
        tc_config = find_feature_config(feature_ctx, TypeCheckingConfigInfo)
        pyi_srcs = tc_config.pyi_srcs if tc_config != None else []
        direct_symlinks = _collect_direct_symlinks(
            feature_ctx,
            namespace_package_files = venv_config.namespace_package_files,
            pyi_srcs = pyi_srcs,
        )
        omit_direct_imports = True

    transitive = [
        dep[PyVenvSymlinksInfo].venv_symlinks
        for dep in feature_ctx.deps
        if PyVenvSymlinksInfo in dep
    ]
    return PyLibraryFeatureResult(
        omit_direct_imports = omit_direct_imports,
        providers = [
            PyVenvSymlinksInfo(
                venv_symlinks = depset(
                    direct = direct_symlinks,
                    transitive = transitive,
                ),
            ),
        ],
    )

def _venv_symlinks_feature_impl(_ctx):
    return [PyLibraryFeatureInfo(
        name = "rules_python:venv_symlinks",
        implementation = _run_venv_symlinks_feature,
        data = None,
    )]

venv_symlinks_feature = rule(
    doc = (
        "Library feature that computes and propagates venv symlink entries " +
        "for site-packages libraries."
    ),
    implementation = _venv_symlinks_feature_impl,
    provides = [PyLibraryFeatureInfo],
)
