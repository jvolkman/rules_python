# `py_interface` demo

Four standalone Bzlmod modules demonstrating the zero-dependency
`py_interface` submodule across all four customization layers, along with
load-time feature reflection (`FEATURES` and `if_feature`) and
`rules_python`'s unified two-field `PyInfo`.

For a full tour of the branch, see [`py_interface/README.md`](../../py_interface/README.md).

## Modules

- `fake_protobuf/`: depends **only** on `py_interface` (no dependency on
  `rules_python`). Defines `@fake_protobuf//:pb_runtime` with
  `@py_interface//:py_library.bzl` and gates `precompile = "inherit"`
  behind `optional_attrs = {"rules_python:precompile": ...}`.
- `app_minimal/` (**Layer 0**): depends **only** on `py_interface` and
  `fake_protobuf` (no `rules_python` in the module graph). Uses
  `basic_py_library` with `FEATURES == {}`.
- `app_rules_python/` (**Layers 1 and 2 + reflection**): depends on
  `rules_python`, `py_interface`, and `fake_protobuf`. Uses
  `rules_python`'s four auto-registered contributions (`core`,
  `precompile`, `type_checking`, `venv_symlinks`), adds a local
  `app_rules_python:custom_tag` contribution via `py.contribute`, drops an
  intentionally colliding `app_rules_python:conflicting` contribution via
  `py.disable`, and composes a local `stamp_feature` alongside
  `@rules_python//python/features:defaults`.
- `app_custom_override/` (**Layer 3**): depends **only** on `py_interface`
  and `fake_protobuf` (no `rules_python`). Uses `py.override` to replace
  `@py_interface//:py_library.bzl` with a custom rule that accepts `.pyi`
  files in `srcs` and attaches an aspect to `deps`.

## Commands to try

1. **Layer 0 (`app_minimal`)** — confirm zero `rules_python` dependency
   and empty `FEATURES`:

   ```bash
   cd examples/py_interface_demo/app_minimal
   bazel mod graph
   bazel test //...
   ```

2. **Layers 1 and 2 (`app_rules_python`)** — confirm `rules_python`'s
   precompilation and `stamp_feature` reach `@fake_protobuf//:pb_runtime`,
   `custom_tag` is merged into `@py_interface//:py_library.bzl`, and
   `app_rules_python:conflicting` is disabled cleanly:

   ```bash
   cd examples/py_interface_demo/app_rules_python
   bazel test //...
   bazel run //:demo
   ```

   Both precompile tests set `PYTHONDONTWRITEBYTECODE=1`, so the `.pyc`
   file asserted under `precompile_enabled_test` comes strictly from
   Bazel's `PyCompile` action.

3. **Layer 3 (`app_custom_override`)** — confirm a custom `rule()` replaces
   `@py_interface//:py_library.bzl` (including on `@fake_protobuf//:pb_runtime`)
   with zero `rules_python` dependency:

   ```bash
   cd examples/py_interface_demo/app_custom_override
   bazel mod graph
   bazel test //...
   ```
