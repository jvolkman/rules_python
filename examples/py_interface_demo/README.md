# `py_interface` library-features demo

Three standalone Bzlmod modules demonstrating the zero-dependency
`py_interface` submodule and `rules_python`'s precompilation, type checking,
and venv symlinks moved into library features (`PyPrecompileInfo`,
`PyTypeCheckingInfo`, and `PyVenvSymlinksInfo`).

## Modules

- `fake_protobuf/`: depends **only** on `py_interface` (no dependency on
  `rules_python`). Defines `@fake_protobuf//:pb_runtime` with the neutral
  `py_library`.
- `app_rules_python/`: depends on `rules_python`, `py_interface`, and
  `fake_protobuf`. Composes a local `stamp_feature` alongside
  `@rules_python//python/features:defaults` (which contains
  `precompile_feature`, `type_checking_feature`, and `venv_symlinks_feature`).
- `app_minimal/`: depends **only** on `py_interface` and `fake_protobuf`
  (no `rules_python` anywhere in the module graph).

## Commands to try

1. Confirm `app_minimal` has no `rules_python` dependency and still consumes
   `fake_protobuf`:

   ```bash
   cd examples/py_interface_demo/app_minimal
   bazel mod graph
   bazel test //...
   ```

2. Confirm `rules_python`'s real `.pyc` precompilation and the local
   `stamp_feature` both run inside `@fake_protobuf//:pb_runtime` (even though
   `fake_protobuf` never depends on `rules_python`):

   ```bash
   cd examples/py_interface_demo/app_rules_python
   bazel test //...
   bazel run //:demo
   ```

   Both `precompile_enabled_test` and `precompile_disabled_test` run with
   `PYTHONDONTWRITEBYTECODE=1`, so the `.pyc` file asserted under
   `precompile_enabled_test` comes strictly from Bazel's `PyCompile` action.
