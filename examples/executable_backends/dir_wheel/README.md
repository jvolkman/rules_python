# Directory-Wheel Venv Backend Example

This example demonstrates why `PyExecutableBackendInfo` and
`PyInfo.extensions` exist: integrating dependency rules whose wheels are
unpacked as opaque directory outputs (`ctx.actions.declare_directory`) into
unmodified `py_binary` and `py_test` targets.

## Problem

When a dependency rule unpacks a `.whl` archive in a build action into a
directory output (TreeArtifact), its files are unknown at analysis time:

- It cannot emit per-file `VenvSymlinkEntry` entries at analysis time without
  first listing wheel contents in a repository rule or lockfile.
- Giving each unpacked wheel its own `imports` (`sys.path`) entry slows down
  imports as dependency counts grow and breaks packages split across wheels
  that share an `__init__.py` (the first wheel on `sys.path` shadows the
  second).

## How this example works

1. `dir_wheel_library` (`backend/dir_wheel.bzl`) unpacks a `.whl` into a
   directory output via `exec_tools_toolchain_type`. It emits:
   - a normal `imports` entry so targets still work under stock `rules_python`
     when the backend is disabled or bypassed, and
   - a `DirWheelInfo` extension entry on `PyInfo.extensions` carrying the
     package name, version, import root, and directory artifact.
2. `PyInfo.extensions` propagates automatically through unmodified
   intermediate `py_library` targets (`//app:greeter`).
3. `//backend:toolchain` (`backend/backend.bzl`) reads `DirWheelInfo` entries
   from `executable_ctx.extensions`, drops their per-wheel import roots from
   `executable_ctx.imports`, runs one `PyMergeDirWheels` action
   (`backend/merge_wheels.py`) to merge the claimed directories into a single
   site-packages directory (with package deduplication, reserved-name checks,
   and collision checks), attaches that tree via `extra_venv_runfiles` with a
   single import root, and delegates launching to
   `executable_backends.create_default_launcher()`.
4. Targets without `dir_wheel_library` deps call
   `executable_backends.create_default_executable(executable_ctx)` and fall
   back to stock `rules_python` with zero extra actions.

## Trade-off and production note

This example merges wheels by copying every claimed wheel into a per-binary
directory artifact during the build. That keeps the example small and
self-contained, but copying every wheel once per binary does not scale to large
monorepos. A production backend would instead emit a compact symlink plan at
build time and materialize symlinks into the venv at launch time (using a
custom stage-1 launcher).

## Running the example

```bash
cd examples/executable_backends/dir_wheel
bazel run //app:demo
bazel test //...
```

Toggle back to stock per-wheel `imports` for comparison:

```bash
bazel run //app:demo --//backend:mode=stock
```
