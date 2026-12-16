# Walkthrough: `py_interface` and extensible `py_library`

## What this branch demonstrates

In this branch, we prototype a minimal, zero-dependency module named
`py_interface` that owns `PyInfo` and a neutral `py_library` entry point.
Instead of placing every feature field on `PyInfo` and locking third-party
modules to `rules_python`, we separate the shared contract into two
primitives: a static rule factory and a thin Bzlmod extension.

Third-party modules can then depend only on `py_interface` and still work
with any consumer. A consumer with no Python ruleset gets a basic rule
with zero extra dependencies. A consumer using `rules_python` gets
precompilation, venv symlinks, and type-checking metadata on every target
in the graph. A consumer using another Python ruleset can swap in its own
`py_library` rule without pulling `rules_python` into its module graph.

You can inspect the branch in order from `origin/main` with
`git log origin/main..HEAD --oneline --reverse`:

1. `feat: add zero-dependency py_interface submodule` adds the standalone
   `py_interface/` module and a `local_path_override` in `MODULE.bazel`.
2. `feat: move precompilation into a library feature` removes the five
   bytecode fields from `PyInfo`, adds `PyPrecompileInfo`, converts
   precompilation into `//python/features:precompile`, and registers
   `//python/features:default_library_features_toolchain`.
3. `examples: add py_interface_demo` adds standalone modules under
   `examples/py_interface_demo/` showing minimal and `rules_python`
   consumers.
4. `feat: move venv symlinks into a library feature` removes
   `venv_symlinks` from `PyInfo`, adds `PyVenvSymlinksInfo`, and adds
   `//python/features:venv_symlinks`.
5. `feat: move type checking into a library feature` removes the five
   fields for type checking from `PyInfo`, adds `PyTypeCheckingInfo`,
   adds `//python/features:type_checking`, and patches `rules_pyrefly`
   and `protobuf`.
6. `feat: unify PyInfo and alias py_library to @py_interface` aliases
   `//python:py_info.bzl%PyInfo` directly to `@py_interface`, drops the
   three legacy booleans on `PyInfo`, adds
   `//python/features:library_compat`, and deletes
   `python/private/py_library.bzl` and `python/api/libraries.bzl`.
7. `docs: add py_interface walkthrough` adds this walkthrough document
   and updates the demo README to link to it.
8. `refactor: switch py_library to make_py_library_rule factory` replaces
   the macro-generated helper targets from commit 6 with
   `make_py_library_rule` so that libraries and wheels add zero extra
   targets to the graph.
9. `refactor: layer py_interface with Bzlmod extension and reflection`
   moves all `rules_python`-specific feature hooks and semantics back into
   `rules_python`, splits `py_interface/` into `factory.bzl` and
   `extensions.bzl` covering Layers 0 through 3, adds `py_attr`
   validation and `FEATURES` reflection, and adds `app_custom_override`.

## Architecture at a glance

We support four customization layers on top of just two primitives inside
`py_interface`:

- **Layer 0 (basic library):** Load `basic_py_library` from `factory.bzl`,
  or load `@py_interface//:py_library.bzl` with no extension tags
  registered.
- **Layer 1 (custom rule):** Call `make_py_library_rule(...)` from
  `factory.bzl` directly in a ruleset or repository. This layer is pure
  Starlark and works without Bzlmod.
- **Layer 2 (Bzlmod composition):** Modules call `py.contribute(...)`
  with validated `py_attr.*` descriptors and rule hooks. The extension
  merges active contributions into a single `make_py_library_rule(...)`
  call, and a root module can call `py.disable(...)` to drop any
  contribution before Bazel loads it.
- **Layer 3 (full swap):** A root module calls `py.override(...)` to
  replace `@py_interface//:py_library.bzl` with its own `rule()`. This
  allows changing attributes, `data` transitions, `deps` aspects, and
  execution groups on third-party targets.

```mermaid
flowchart LR
    subgraph PI["py_interface (zero dependencies)"]
        PyInfo["py_info.bzl: PyInfo (2 fields)"]
        Factory["factory.bzl: py_attr + make_py_library_rule"]
        Ext["extensions.bzl: contribute / disable / override"]
        Gen["@py_interface_impl (generated)"]
        PubLib["py_library.bzl + features.bzl"]
    end

    subgraph RP["rules_python"]
        Contrib["library_contribution.bzl (4 contributions)"]
        FeatTC["//python/features:toolchain_type + defaults"]
        RPRule["py_library (Layer 1 factory)"]
        Exec["py_binary / py_test"]
    end

    subgraph Alt["Alternative ruleset (optional)"]
        Override["Custom rule() (Layer 3 override)"]
    end

    PyInfo --> Factory
    Factory --> Gen
    Ext --> Gen
    Gen --> PubLib

    Contrib -. "py.contribute" .-> Ext
    Contrib --> RPRule
    Factory --> RPRule
    FeatTC --> RPRule
    FeatTC --> Exec

    Override -. "py.override (root only)" .-> Ext

    PubLib --> PyInfo
    RPRule --> PyInfo
    Exec --> PyInfo
    Override --> PyInfo
```

## Guided tour of the code

### The `py_interface/` module

The `py_interface/` directory is a standalone Bzlmod module with no
`bazel_dep` entries in `py_interface/MODULE.bazel`. It contains five
Starlark files:

- `py_interface/py_info.bzl` defines only `PyInfo`. Its initializer
  accepts `transitive_sources` and `imports`, both defaulting to empty
  depsets, and checks that `transitive_sources` is compatible with
  postorder traversal. It never loads the generated repository.
- `py_interface/factory.bzl` defines `py_attr`, `contribution`,
  `merge_contributions`, `make_py_library_rule`, and `basic_py_library`.
  It never loads `@py_interface_impl`, so rulesets and non-Bzlmod builds
  can use it without triggering the extension or creating load cycles.
  The default implementation in `basic_py_library` uses clean, neutral
  semantics with no `rules_python` quirks or legacy flags.
- `py_interface/extensions.bzl` defines the `py` module extension with
  `contribute`, root-only `disable`, and root-only `override`. It emits
  `@py_interface_impl//:py_library.bzl` and
  `@py_interface_impl//:features.bzl`, and returns reproducible extension
  metadata so that it does not dirty `MODULE.bazel.lock`.
- `py_interface/features.bzl` re-exports `FEATURES` (a dict mapping each
  enabled `<module>:<feature>` ID to `True`) and provides
  `if_feature(name, **kwargs)` for conditional arguments inside `.bzl`
  macros.
- `py_interface/py_library.bzl` wraps the active `py_library` rule from
  `@py_interface_impl//:py_library.bzl` in a thin macro that adds
  `optional_attrs` for `BUILD` files (since Bazel disallows `**kwargs`
  unpacking in `BUILD` files). Third-party modules such as `fake_protobuf`
  load `py_library` from here.

### Attribute validation and precedence

Because Bazel's `attr.*` descriptors are opaque in Starlark, `py.contribute`
requires every attribute in `attrs` to be created with `py_attr.*` rather
than raw `attr.*`. Before calling `rule()`, `py_attr` and
`merge_contributions` enforce three rules:

1. Contributed attributes cannot be mandatory.
2. Contributed label attributes cannot declare a non-empty `default`, so
   they cannot silently attach an implicit dependency to every library.
3. Contributed attribute names cannot start with `_` and cannot collide
   with base attributes or with another active contribution.

Every `py.contribute(name = ...)` call is auto-namespaced by `module.name`
to produce `<module.name>:<name>`. The extension resolves the active rule
with three precedence steps:

1. If the root module calls `py.override`, the extension re-exports that
   rule with its self-declared `features`. It ignores non-root
   `py.contribute` tags so that a transitive `rules_python` dependency
   does not break an alternative ruleset. If the root module calls both
   `py.override` and `py.contribute`, the extension fails loudly.
2. Otherwise, the extension removes any `<module>:<name>` listed in a
   root `py.disable` tag before writing `load()` statements. Disabled
   contributions are never loaded or merged, so they neither collide nor
   trigger archive fetches. Any remaining contributions are sorted by
   feature ID and merged with `merge_contributions`.
3. If no contributions remain, the extension re-exports
   `basic_py_library` and sets `FEATURES = {}`.

### Load-time feature reflection

Because Bazel `rule` objects are opaque and `BUILD` files forbid both
top-level `if` statements and `**kwargs` unpacking, `BUILD` files gate
optional arguments through `optional_attrs` on `py_library`:

```python
load("@py_interface//:py_library.bzl", "py_library")

py_library(
    name = "pb_runtime",
    srcs = ["pb_runtime.py"],
    imports = ["."],
    optional_attrs = {
        "rules_python:precompile": {"precompile": "inherit"},
    },
)
```

Inside `.bzl` macros, authors can inspect `FEATURES` directly or unpack
`**if_feature("rules_python:precompile", precompile = "inherit")`. Both
helpers pass values through untouched, so `select(...)` expressions work
as expected. Gating on namespaced feature IDs instead of bare attribute
names avoids mismatches when two rulesets share an attribute name with
different allowed values.

### How `rules_python` integrates

We moved all `rules_python`-specific feature plumbing out of
`py_interface` and back into `rules_python`:

- `python/private/library_features.bzl` (re-exported publicly from
  `python/features/defs.bzl`) owns `LIBRARY_FEATURES_TOOLCHAIN_TYPE`
  (`//python/features:toolchain_type`), `PyLibraryFeatureInfo`,
  `PyLibraryFeatureSetInfo`, `PyLibraryFeatureResult`,
  `py_library_features`, `run_library_features`, and `py_library_impl`.
  All legacy compatibility behaviors (`collect_default = True`,
  `compilation_prerequisites_INTERNAL_`, `omit_sources`,
  `omit_direct_imports`, `include_srcs_in_runfiles`,
  `extra_transitive_sources`, and `extra_imports`) stay strictly inside
  `rules_python`.
- `python/private/library_contribution.bzl` exports four granular
  `contribution(...)` values built with `py_attr.*`: `CORE`, `PRECOMPILE`,
  `TYPE_CHECKING`, and `VENV_SYMLINKS`. We register them in `MODULE.bazel`
  so that root modules can disable an individual feature such as
  `rules_python:precompile` without disabling the rest of `rules_python`.
- `python/private/py_library_rule.bzl` merges those same four
  contributions via `make_py_library_rule` (Layer 1) and adds the
  deprecated `licenses` attribute. Because it uses Layer 1 directly,
  `rules_python`'s own `py_library` stays pure Starlark, works without
  Bzlmod, adds zero extra targets, and keeps `rules_python`'s internal
  targets working even under a root `py.override`.
- `python/features/BUILD.bazel` instantiates `library_compat`,
  `precompile`, `type_checking`, and `venv_symlinks`, groups them into
  `//python/features:defaults`, and registers
  `//python/features:default_library_features_toolchain` in `MODULE.bazel`.
  The four feature flags and the Python runtime and exec-tools toolchains
  live on those feature targets rather than on `py_library`.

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

## Trying it yourself

All commands below assume that you are starting from the root of this
repository with Bazel 9.

1. Build `py_interface` on its own to confirm that it needs no external
   dependencies:

   ```bash
   (cd py_interface && bazel build //...)
   ```

2. Run `app_minimal` (**Layer 0**), which depends only on `py_interface`
   and `fake_protobuf` and asserts `FEATURES == {}`:

   ```bash
   cd examples/py_interface_demo/app_minimal
   bazel mod graph
   bazel test //...
   ```

3. Run `app_rules_python` (**Layers 1 and 2 + reflection**), which checks
   real `.pyc` precompilation and `stamp_feature` on
   `@fake_protobuf//:pb_runtime`, adds `app_rules_python:custom_tag` via
   `py.contribute`, and drops an intentionally colliding
   `app_rules_python:conflicting` feature via `py.disable`:

   ```bash
   cd examples/py_interface_demo/app_rules_python
   bazel test //...
   bazel run //:demo
   ```

   Both precompile tests set `PYTHONDONTWRITEBYTECODE=1`, so the `.pyc`
   file checked by `precompile_enabled_test` comes strictly from Bazel's
   `PyCompile` action.

4. Run `app_custom_override` (**Layer 3**), which replaces
   `@py_interface//:py_library.bzl` with a custom rule that accepts `.pyi`
   files in `srcs` and attaches an aspect to `deps`, with zero
   `rules_python` dependency:

   ```bash
   cd examples/py_interface_demo/app_custom_override
   bazel mod graph
   bazel test //...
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

Removing implementation fields from `PyInfo` lets `py_library` consumers
avoid `rules_python`, but a custom rule such as `py_proto_library` does
not call `py_library`. To drop its `rules_python` dependency, `protobuf`
would load `PyInfo` from `py_interface` and either skip
`PyTypeCheckingInfo` or let an aspect handle generated `.pyi` files.

## Known limitations and open questions

- **Root-only overrides.** We declared `local_path_override` for
  `py_interface` and `single_version_override` for `protobuf` and
  `rules_pyrefly` in the root `MODULE.bazel`. Bzlmod ignores overrides in
  non-root modules, so downstream consumers would need published versions
  of `py_interface`, `protobuf`, and `rules_pyrefly` once this leaves the
  prototype stage.
- **Layer 2 contributions do not extend Layer 1 `rules_python` loads.**
  Because `python/private/py_library_rule.bzl` calls `make_py_library_rule`
  directly, a root module's `py.contribute` attribute appears on
  `@py_interface//:py_library.bzl`, not on
  `@rules_python//python:py_library.bzl`.
- **Non-root `py.contribute` scope.** Allowing non-root `py.contribute`
  tags lets `rules_python` auto-register with zero boilerplate in consumer
  `MODULE.bazel` files, and `py.disable` lets a root module drop a
  colliding or unwanted contribution before it loads. However, an
  unguarded caller that skips `if_feature` can still pick up a transitive
  attribute or break if that feature is disabled, and active non-root
  `deps_aspects` or `provider_hooks` still run on every
  `@py_interface//:py_library` target.
- **Singletons and `py.override` reflection.** Two active contributions
  cannot both supply `implementation`, `data_cfg`, or `doc`, and a
  `py.override` tag must self-declare its `features` list because Bazel
  `rule` objects are opaque.
- **Disabling `rules_python:precompile` vs. the runtime toolchain.**
  Calling `py.disable(features = ["rules_python:precompile"])` removes the
  `precompile*` attributes from `@py_interface//:py_library.bzl`. To also
  stop `precompile_feature` from running under `--precompile=force_enabled`,
  a root module removes `:precompile` from its `rules_python` feature
  toolchain.
- **Tooling for `optional_attrs` and `if_feature`.** `buildifier` accepts
  `optional_attrs` with no suppressions, though `buildozer` and Gazelle do
  not rewrite attributes nested inside `optional_attrs`. Also, a typo in a
  feature name string silently evaluates to absent.
- **Removed `python/api/libraries.bzl`.** We deleted the volatile
  `py_library_rule_builder` helper because `py_library` is now built with
  `make_py_library_rule`. Callers that customized `py_library` through
  that builder can write a feature, use `py.contribute`, or call
  `make_py_library_rule` directly. The snippet in `docs/extending.md`
  still references the old load path.
- **Stale wheel contents integration test.** The test in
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
  `run_library_features` from `//python/private:library_features.bzl`.
