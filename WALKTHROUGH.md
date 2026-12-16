# Walkthrough: `py_interface` and extensible `py_library`

## What this branch demonstrates

In this branch, we prototype a minimal, zero-dependency module named
`py_interface` that owns `PyInfo` and `py_library`. Instead of placing
every feature field on `PyInfo` and building one large `py_library` rule
in `rules_python`, we move feature logic into composable callbacks.
A root module registers those callbacks through a single optional Bazel
toolchain type.

Third-party modules can then depend only on `py_interface` and still work
with two kinds of consumers. A consumer that uses `rules_python` gets
precompilation, venv symlinks, and type-checking metadata on every target
in the graph. A consumer that uses another Python ruleset avoids pulling
`rules_python` into its module graph at all.

You can inspect the branch in order from `origin/main` with
`git log origin/main..HEAD --oneline --reverse`:

1. `feat: add zero-dependency py_interface submodule` adds the standalone
   `py_interface/` module, its providers, its `py_library` rule, and a
   `local_path_override` in the root `MODULE.bazel`.
2. `feat: move precompilation into a library feature` removes the five
   bytecode fields from `PyInfo`, adds `PyPrecompileInfo`, converts
   precompilation into `//python/features:precompile`, and registers
   `//python/features:default_library_features_toolchain`.
3. `examples: add py_interface_demo` adds three standalone modules under
   `examples/py_interface_demo/` to show both `rules_python` and
   minimal consumers.
4. `feat: move venv symlinks into a library feature` removes
   `venv_symlinks` from `PyInfo`, adds `PyVenvSymlinksInfo`, and adds
   `//python/features:venv_symlinks`.
5. `feat: move type checking into a library feature` removes the five
   fields for type checking from `PyInfo`, adds `PyTypeCheckingInfo`,
   adds `//python/features:type_checking`, and patches `rules_pyrefly`
   and `protobuf`.
6. `feat: unify PyInfo and alias py_library to @py_interface` aliases
   `//python:py_info.bzl%PyInfo` and
   `//python/private:py_library_rule.bzl%py_library` directly to
   `@py_interface`, drops the three legacy booleans on `PyInfo`, adds
   `//python/features:library_compat`, and deletes
   `python/private/py_library.bzl` and `python/api/libraries.bzl`.
7. `docs: add py_interface walkthrough` adds this walkthrough document
   and updates the demo README to link to it.
8. `refactor: switch py_library to make_py_library_rule factory` replaces
   `rules_python`'s helper-target macro with a `make_py_library_rule`
   factory in `py_interface`, removing `py_library_configs.bzl` so that
   `rules_python` libraries and wheels add zero extra targets to the
   graph.

## Architecture at a glance

In `py_interface`, we define one core provider (`PyInfo`), one optional
toolchain type (`library_features_toolchain_type`), a rule for combining
features (`py_library_features`), and a thin `py_library` rule. When Bazel
analyzes a `py_library` target, the rule reads the resolved toolchain and
runs every registered feature callback in order. Each callback returns a
`PyLibraryFeatureResult` with sibling providers, extra outputs, runfiles,
or output groups.

```mermaid
flowchart LR
    subgraph PI["py_interface (zero dependencies)"]
        PyInfo["PyInfo (2 fields)"]
        TCT["library_features_toolchain_type"]
        NeutralLib["py_library + make_py_library_rule"]
    end

    subgraph RP["rules_python"]
        FCompat["library_compat -> PyCcLinkParamsInfo"]
        FPre["precompile -> PyPrecompileInfo"]
        FType["type_checking -> PyTypeCheckingInfo"]
        FVenv["venv_symlinks -> PyVenvSymlinksInfo"]
        Defaults["//python/features:defaults"]
        Rule["py_library (adds rules_python attrs)"]
        Exec["py_binary / py_test"]
    end

    subgraph Root["Root module (optional)"]
        Custom["Custom feature -> CustomInfo"]
        All["all_features_toolchain"]
    end

    FCompat --> Defaults
    FPre --> Defaults
    FType --> Defaults
    FVenv --> Defaults
    Defaults --> TCT
    Defaults --> All
    Custom --> All
    All -. "higher priority" .-> TCT

    TCT --> NeutralLib
    TCT --> Rule
    TCT --> Exec
    NeutralLib --> PyInfo
    Rule --> PyInfo
    Exec --> PyInfo
```

Each feature owns its own provider instead of extending `PyInfo`. In
`rules_python`, `py_binary` and `py_test` also call `run_library_features`
with `kind = "executable"` so that they participate in precompilation,
type checking, and custom features without duplicating callback logic.

## Guided tour of the code

### The `py_interface/` module

The `py_interface/` directory is a standalone Bzlmod module with no
`bazel_dep` entries in `py_interface/MODULE.bazel`. It contains three
Starlark files:

- `py_interface/py_info.bzl` defines `PyInfo`, `PyLibraryFeatureInfo`,
  `PyLibraryFeatureSetInfo`, and `PyLibraryFeatureResult`. The `PyInfo`
  initializer accepts only `transitive_sources` and `imports`, both of
  which default to empty depsets, and checks that `transitive_sources`
  is compatible with postorder traversal.
- `py_interface/features.bzl` defines `py_library_features`, which merges
  individual `PyLibraryFeatureInfo` targets and nested feature sets into
  one toolchain. It keeps the first feature seen for each unique `name`
  so that a root module can safely replace a single feature from a default
  set.
- `py_interface/py_library.bzl` defines `run_library_features`,
  `make_py_library_rule`, and the default neutral `py_library` rule. The
  base rule accepts `srcs`, `deps`, `data`, `imports`, and
  `feature_configs`, and it sets `_use_auto_exec_groups = True` so that
  actions started by features work under automatic execution groups.

### How features are registered and composed

In `python/features/BUILD.bazel`, we instantiate the four `rules_python`
features, group them into `//python/features:defaults`, and expose
`//python/features:default_library_features_toolchain`. We register that
toolchain in `MODULE.bazel` so that every `rules_python` user gets the
default behavior automatically.

Because Bazel gives the root module higher toolchain priority, a root
module can add or override features without patching any dependency. In
`examples/py_interface_demo/app_rules_python/BUILD.bazel`, we combine
`@rules_python//python/features:defaults` with a local `:stamp` feature
and register `//:all_features_toolchain` in `MODULE.bazel`. If a root
module instead defines its own `stamp` or `precompile` feature with the
same `name` and lists it ahead of `defaults`, `py_library_features` skips
the later duplicate.

### The four extracted features

We moved every optional behavior out of `py_library` into four feature
rules under `python/private/`:

- `precompile` (`python/private/precompile.bzl`) resolves the target
  Python runtime and exec-tools toolchains on the feature target itself,
  rather than on `py_library`. It reads `--precompile` and
  `--precompile_source_retention`, schedules `PyCompile` actions with
  `toolchain = feature_ctx.toolchain_type`, omits retained `.py` sources
  when requested, and returns `PyPrecompileInfo`
  (`python/py_precompile_info.bzl`).
- `venv_symlinks` (`python/private/venv_symlinks.bzl`) computes site
  package symlink entries for libraries that opt in through
  `experimental_venvs_site_packages`. It sets `omit_direct_imports = True`
  on those targets and returns `PyVenvSymlinksInfo`
  (`python/py_venv_symlinks_info.bzl`).
- `type_checking` (`python/private/type_checking.bzl`) collects direct
  and transitive original sources, `.pyi` files, and `pyi_deps`, and
  returns `PyTypeCheckingInfo` (`python/py_type_checking_info.bzl`). It
  also reads `--pyi_deps_to_runfiles` and returns `extra_imports` and
  `extra_transitive_sources` when that flag is enabled.
- `library_compat` (`python/private/library_compat.bzl`) runs only when
  `feature_ctx.kind == "library"`. It reads `--add_srcs_to_runfiles` to
  set `include_srcs_in_runfiles`, merges `CcInfo` and `PyCcLinkParamsInfo`
  from `deps`, and emits `PyCcLinkParamsInfo`.

Notice that the four feature flags and the two Python toolchains no longer
appear as implicit dependencies on `py_library`. We attached them to the
feature targets, which Bazel analyzes once per configuration rather than
repeating on every library target.

### Unifying `PyInfo`

On `origin/main`, `PyInfo` carried 16 fields. On this branch,
`python/private/py_info.bzl` aliases `PyInfo` directly to
`@py_interface//:py_info.bzl%PyInfo`, leaving 2 fields:
`transitive_sources` and `imports`.

| Previous fields | Count | Where they moved |
| --- | --- | --- |
| `direct_pyc_files`, `transitive_pyc_files`, `direct_implicit_pyc_files`, `transitive_implicit_pyc_files`, `transitive_implicit_pyc_source_files` | 5 | `PyPrecompileInfo` via `precompile` |
| `venv_symlinks` | 1 | `PyVenvSymlinksInfo` via `venv_symlinks` |
| `direct_original_sources`, `transitive_original_sources`, `direct_pyi_files`, `transitive_pyi_files`, `type_checking_info` | 5 | `PyTypeCheckingInfo` via `type_checking` |
| `has_py2_only_sources`, `has_py3_only_sources`, `uses_shared_libraries` | 3 | Removed |
| `transitive_sources`, `imports` | 2 | Kept on `PyInfo` |

Because `//python:py_info.bzl%PyInfo` and `@py_interface//:py_info.bzl%PyInfo`
are now the same provider symbol, we no longer need rules to emit both a
core provider and a `rules_python` provider. We also removed the
`CorePyInfo` branches from `attributes.bzl`, `common.bzl`,
`py_executable.bzl`, and `type_checking.bzl`, and dropped the unused
`data` scan for `uses_shared_libraries` in `common.bzl`.

### Replacing `py_library`

In `python/private/py_library_rule.bzl`, we replaced the custom
implementation with a call to `make_py_library_rule` from
`@py_interface//:py_library.bzl`, and we deleted
`python/private/py_library.bzl` and `python/api/libraries.bzl`. Both
`@py_interface`'s `py_library` and `rules_python`'s `py_library` share
the exact same implementation function, the same two-field `PyInfo`, and
the same toolchain of library features.

Existing `BUILD` files still pass attributes that are specific to
`rules_python`, such as `precompile`, `pyi_srcs`, `pyi_deps`,
`experimental_venvs_site_packages`, and `namespace_package_files`. In
`python/private/py_library_rule.bzl`, we pass those attributes through
`extra_attrs`, add `CcInfo` through `extra_deps_providers`, and pass
`REQUIRED_EXEC_GROUP_BUILDERS` through `extra_exec_groups`. Bazel
therefore handles `select()` expressions and attribute validation
natively on `py_library`, and `python/private/py_library_macro.bzl`
stays a plain pass-through wrapper that creates zero extra targets.

Earlier in this branch, we tried aliasing `py_library` directly to
`@py_interface` and turning extra attributes into private helper targets
passed through `feature_configs`. That added one or two extra targets for
every wheel and every library using `precompile` or `pyi_*`, so we
switched to `make_py_library_rule` instead. We kept `feature_configs` on
the base rule only as an optional escape hatch for a standalone feature
that wants per-target input on a neutral target. (We could not reuse
Bazel's built-in `aspect_hints` attribute because Bazel hides
`ctx.attr.aspect_hints` from a target's own rule implementation.)

## Trying it yourself

All commands below assume that you are starting from the root of this
repository with Bazel 9.

1. Build `py_interface` on its own to confirm that it needs no external
   dependencies:

   ```bash
   (cd py_interface && bazel build //...)
   ```

2. Inspect and test `app_minimal`, which depends on `py_interface` and
   `fake_protobuf` without pulling `rules_python` into the graph:

   ```bash
   cd examples/py_interface_demo/app_minimal
   bazel mod graph
   bazel test //...
   ```

3. Run `app_rules_python`, which applies both `rules_python`'s real
   precompiler and a local `stamp_feature` to `@fake_protobuf//:pb_runtime`:

   ```bash
   cd examples/py_interface_demo/app_rules_python
   bazel test //...
   bazel run //:demo
   ```

   Both precompile tests set `PYTHONDONTWRITEBYTECODE=1`, so the `.pyc`
   file checked by `precompile_enabled_test` comes strictly from Bazel's
   `PyCompile` action.

4. Inspect a `rules_python` library target from the repository root to
   see that it has no extra helper targets and carries its attributes
   directly on the factory-built rule:

   ```bash
   bazel query --output=build //python/private:py_console_script_gen_lib
   ```

## What broke in external modules

When we built the `rules_python` test suite, docs, and wheel examples
with the default `.bazelrc` (which enables `--config=pyrefly` on every
build), only two external files in the fetched dependency graph failed:

- `rules_pyrefly` (`tests/support/pyrefly/rules_pyrefly.patch`) read
  `direct_original_sources`, `transitive_original_sources`,
  `direct_pyi_files`, and `transitive_pyi_files` directly from `PyInfo`.
  We patched `pyrefly/private/pyrefly.bzl` to read those fields from
  `PyTypeCheckingInfo` instead.
- `protobuf` (`tests/support/protobuf.patch`) constructed `PyInfo` in
  `bazel/py_proto_library.bzl` with `direct_pyi_files`,
  `transitive_pyi_files`, `has_py2_only_sources = False`, and
  `has_py3_only_sources = False`. We patched it to pass only
  `transitive_sources` and `imports` to `PyInfo`, emit
  `PyTypeCheckingInfo` alongside it, and add
  `@rules_python//python:py_type_checking_info` to `bazel/BUILD.bazel`.

This points to a clear ecosystem boundary. Removing implementation fields
from `PyInfo` lets `py_library` consumers avoid `rules_python`, but a
custom rule such as `py_proto_library` does not run `py_library`'s
features automatically. To drop its `rules_python` dependency, `protobuf`
would load `PyInfo` from `py_interface` and either skip
`PyTypeCheckingInfo`, call `run_library_features`, or let an aspect handle
generated `.pyi` files.

## Known limitations and open questions

- **Root-only overrides.** We declared `local_path_override` for
  `py_interface` and `single_version_override` for `protobuf` and
  `rules_pyrefly` in the root `MODULE.bazel`. Bzlmod ignores overrides in
  non-root modules, so downstream consumers would need published versions
  of `py_interface`, `protobuf`, and `rules_pyrefly` once this leaves the
  prototype stage.
- **Direct `CcInfo` targets and empty `exec_groups` on the bare rule.**
  The default `@py_interface//:py_library` rule requires `PyInfo` on
  `deps` and defines no extra execution groups. `rules_python`'s own
  `py_library` restores `CcInfo` in `deps` via `extra_deps_providers` and
  restores the empty `cpp_link` and `py_precompile` execution groups via
  `extra_exec_groups`, without adding either dependency to `py_interface`.
- **Removed `python/api/libraries.bzl`.** We deleted the volatile
  `py_library_rule_builder` helper because `py_library` is now built with
  `make_py_library_rule` from `@py_interface//:py_library.bzl`. Callers
  that customized `py_library` through that builder can write a library
  feature or call `make_py_library_rule` directly. The fenced code
  snippet in `docs/extending.md` still references the old load path.
- **Stale wheel-contents integration test.** The test in
  `tests/integration/whl_library/test_contents.py` still asserts that a
  wheel's `py_library` depends directly on `add_srcs_to_runfiles`,
  `precompile`, `precompile_source_retention`, and `pyi_deps_to_runfiles`.
  Those flags now live on the feature rules instead of on `py_library`.
- **Standalone `sphinxdocs/` workspace.** The `sphinxdocs/` directory has
  its own module and `.bazelrc` enabling `rules_pyrefly`, and we did not
  patch or build it in this branch.
- **Legacy `--pyi_deps_to_runfiles` scope.** When that flag is set to
  `yes`, `type_checking` forwards `pyi_deps` sources and imports into
  `PyInfo` and merges their `PyTypeCheckingInfo`. Other features such as
  `precompile` and `venv_symlinks` do not see `pyi_deps` on `py_library`
  targets, because those targets sit in `feature_ctx.attrs` rather than
  in `feature_ctx.deps`.
- **Executables are still in `rules_python`.** `py_binary` and `py_test`
  remain concrete rules in `rules_python`, though they call
  `run_library_features` with the same `feature_ctx.attrs` contract.
  Decoupling executable creation is a separate question.
- **Rule factory versus Bzlmod registration.** Using
  `make_py_library_rule` keeps each rule's accepted attributes tied
  strictly to the file that a `BUILD` file loads, requires no Bzlmod
  extension, and avoids attribute name collisions across rulesets. A
  standalone feature that wants a new first-class attribute on existing
  `py_library` calls cannot inject one without changing `load()`
  statements or using `feature_configs`. Because `make_py_library_rule`
  is a plain Starlark function, a Bzlmod extension could still wrap it
  later if the ecosystem wants global attribute composition.
