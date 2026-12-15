# Build-Time Import Index Backend Example

This example demonstrates an executable backend that works on **unmodified,
stock `py_library`, `py_binary`, and `py_test` targets** — with no custom
dependency rules and no `PyInfo.extensions`.

## Problem

Repositories with many `py_library(imports = [...])` roots (for example,
`src/`-layout sub-packages or per-wheel import roots) accumulate long
`sys.path` lists. At runtime, Python linearly probes every `sys.path` directory
on imports and especially on failed/optional imports.

## How it works

1. `//backend:toolchain` (`backend/backend.bzl`) reads all import roots from
   `executable_ctx.imports` and collected files from
   `executable_ctx.app_runfiles`.
2. A single build action (`backend/build_index.py`, mnemonic
   `PyBuildImportIndex`) precomputes a compact JSON mapping from fully
   qualified module and package names (including PEP 420 namespace packages
   split across multiple `imports` roots) to runfiles-relative paths.
3. The backend calls `executable_backends.create_default_venv(executable_ctx,
   imports = depset())` and `executable_backends.create_default_launcher(...)`,
   stripping all custom `imports` roots from `sys.path`.
4. Through `PyExecutableBackendResult.extra_runfiles`, the backend places
   `_bazel_import_index.json`, `_bazel_import_index.py`, and
   `zzz_import_index.pth` directly inside the venv's `site-packages`. Python's
   standard `site` startup loads the `.pth` file and installs a small
   `sys.meta_path` finder that resolves indexed modules in $O(1)$ without
   walking `sys.path`.

## Why this needs an executable backend

Stock `rules_python` has no way to strip transitive `imports` roots from
`py_binary` / `py_test` and inject a generated per-binary index into the venv,
and an aspect cannot modify `sys.path` or `sys.meta_path` for `bazel run` or
`bazel test`. Because this backend keeps both `create_default_venv` and
`create_default_launcher`, targets preserve coverage, stamping, `--debugger`,
and Windows launcher support.

## Running the example

```bash
cd examples/executable_backends/import_index
bazel run //app:demo
bazel test //...
```

Toggle back to stock `sys.path` imports for comparison:

```bash
bazel run //app:demo --//backend:mode=stock
```
