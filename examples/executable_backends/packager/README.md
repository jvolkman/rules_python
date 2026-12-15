# Packager Executable Backend Example (PEX and shiv)

This example module demonstrates a `PyExecutableBackendInfo` toolchain on top
of `@rules_python//python:executable_backend_toolchain_type` that builds
reproducible PEX (`.pex`) or shiv (`.pyz`) archives for unmodified `py_binary`
and `py_test` targets without modifying `rules_python` or target `BUILD.bazel`
definitions.

## Primary mode: `addon` sidecar packaging

In the default `addon` mode, normal `bazel run` and `bazel test` keep using
`rules_python`'s fast stock symlink venv and launcher, while a lazy
`packaged_app` output group produces the standalone `.pex` or `.pyz` archive
on demand:

```bash
cd examples/executable_backends/packager
bazel build //app:demo_main \
  --//packager:packager=pex \
  --output_groups=+packaged_app
```

Because `//packager:toolchain` is gated with
`target_settings = ["@rules_python//python/config_settings:is_target_config"]`,
the packaging tools (`assemble_site_tool`, `build_pex_tool`, `build_shiv_tool`)
are normal `py_binary` targets (`cfg = "exec"`) that fall back to stock
`rules_python` with no dependency cycle, and actions run via
`toolchain = executable_ctx.executable_backend_toolchain_type`.

## Secondary mode: `replace`

`--//packager:mode=replace` skips `create_default_venv()`, writes a thin POSIX
launcher at `executable_ctx.executable` that execs the hermetic runtime
interpreter on the packaged `.pex`/`.pyz`, and adds the packaged artifact to
default outputs and `OutputGroupInfo["packaged_app"]`.

Note on runfiles in `replace` mode: `PyExecutableBackendResult` is currently
additive on top of `rules_python`'s base runfiles, so `replace` mode cannot
prune unpacked sources and wheels from `.runfiles` — the application ships both
inside the archive and unpacked in `.runfiles`.

## Build flags

* `--//packager:packager=none|pex|shiv` (default `none`)
* `--//packager:mode=addon|replace` (default `addon`)

## Running the example

```bash
cd examples/executable_backends/packager

# Run the full packager x mode x entry-point test matrix:
bazel test //...

# Build standalone archives in addon mode (default):
bazel build //app:demo_main --//packager:packager=pex --output_groups=+packaged_app
bazel build //app:demo_module --//packager:packager=shiv --output_groups=+packaged_app

# Or run binaries through the packaged archive in replace mode:
bazel run //app:demo_main --//packager:packager=pex --//packager:mode=replace -- alice
bazel run //app:demo_module --//packager:packager=shiv --//packager:mode=replace -- bob
```
