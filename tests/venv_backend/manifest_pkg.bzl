"""Test helper rule producing a TreeArtifact-backed MANIFEST venv entry."""

load("//python:py_info.bzl", "PyInfo", "VenvSymlinkEntry", "VenvSymlinkKind")
load("//python/private:common.bzl", "runfiles_root_path")  # buildifier: disable=bzl-visibility

def _manifest_tree_lib_impl(ctx):
    tree = ctx.actions.declare_directory(ctx.label.name + "_tree")
    manifest = ctx.actions.declare_file(ctx.label.name + ".manifest")

    # Write relative paths into the manifest and populate the TreeArtifact
    # with matching files at build time.
    manifest_lines = sorted(ctx.attr.contents.keys())
    ctx.actions.write(manifest, "\n".join(manifest_lines) + "\n")

    cmds = ['mkdir -p "$1"']
    for rel_path in manifest_lines:
        content = ctx.attr.contents[rel_path]
        cmds.append('mkdir -p "$1/$(dirname "{p}")"'.format(p = rel_path))
        cmds.append("cat <<'__EOF__' > \"$1/{p}\"\n{c}\n__EOF__".format(
            p = rel_path,
            c = content,
        ))
    args = ctx.actions.args()
    args.add(tree.path)
    ctx.actions.run_shell(
        outputs = [tree],
        command = "\n".join(cmds),
        arguments = [args],
        mnemonic = "MockManifestTree",
    )

    entry = VenvSymlinkEntry(
        kind = VenvSymlinkKind.MANIFEST,
        package = ctx.attr.package,
        version = ctx.attr.version,
        venv_path = "",
        link_to_file = manifest,
        link_to_path = runfiles_root_path(ctx, tree.short_path),
        files = depset([tree]),
    )
    return [
        DefaultInfo(
            files = depset([tree, manifest]),
            runfiles = ctx.runfiles(files = [tree]),
        ),
        PyInfo(
            transitive_sources = depset(),
            venv_symlinks = depset([entry]),
        ),
    ]

manifest_tree_lib = rule(
    implementation = _manifest_tree_lib_impl,
    attrs = {
        "contents": attr.string_dict(mandatory = True),
        "package": attr.string(default = ""),
        "version": attr.string(default = ""),
    },
)
