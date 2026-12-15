# Direct Wheel-Install Backend Example

This is the smallest standalone example of an executable backend. It lets
unmodified `py_binary` and `py_test` targets depend directly on raw `.whl`
files (downloaded or produced by a build action) without unpacking them in a
repository rule.

## How it works

1. `wheel_dep` (`backend/wheel_dep.bzl`) attaches a `WheelDepInfo` provider
   carrying a `.whl` `File` to `PyInfo.extensions`. That metadata propagates
   automatically through unmodified `py_library` targets (`//app:greeter`).
2. `//backend:toolchain` (`backend/backend.bzl`) looks up `WheelDepInfo` in
   `executable_ctx.extensions`, extracts the `.whl` files in one build action
   (`backend/install_wheels.py`) into a single `site-packages` directory,
   attaches that directory through `create_default_venv(extra_venv_runfiles=...)`
   with one import root, and keeps `create_default_launcher()`.
3. Targets without `wheel_dep` dependencies delegate to
   `executable_backends.create_default_executable(executable_ctx)` with zero
   extra actions.

## Why this needs an executable backend

Stock `rules_python` cannot install build-action-produced `.whl` files (such as
`py_wheel` or sdist build outputs) directly into an unmodified `py_binary` or
`py_test` virtual environment, and an aspect cannot alter what `bazel run` or
`bazel test` executes. Because this backend keeps both `create_default_venv`
and `create_default_launcher`, targets retain coverage, `--stamp`, `--debugger`,
`py_zipapp`, and Windows launcher support.

## Trade-off

Extracting every wheel into a per-binary directory keeps the example tiny and
self-contained, but scales with the number of binaries. See `../dir_wheel` for
separating per-wheel unpacking from per-binary assembly (and its README for how
a production backend avoids per-binary copies with launch-time symlinks).

## Running the example

```bash
cd examples/executable_backends/wheel_install
bazel run //app:demo
bazel test //...
```
