:::{default-domain} bzl
:::

# Customizing Python Executables with a Backend Toolchain

:::{include} /_includes/experimental_api.md
:::

This guide explains how ruleset authors and build infrastructure teams can
customize how unmodified `py_binary` and `py_test` targets build their virtual
environments and launch Python.

## Who this guide is for

Most users do not need an executable backend. This API is aimed at ruleset
maintainers and platform teams who want to change executable behavior across an
existing repository without asking developers to replace `py_binary` or
`py_test` in their `BUILD` files.

Common use cases include:

* **Alternative package and venv managers:** Merging wheels that are unpacked
  into opaque directory outputs (`ctx.actions.declare_directory`) into a single
  virtual environment.
* **Sidecar packagers:** Producing standalone PEX or shiv archives from
  existing `py_binary` targets on demand (via an output group) without wrapper
  macros.
* **Custom stage-1 launchers:** Replacing the default shell or Python entry
  script with a compiled native launcher for faster startup or custom runtime
  materialization.

If you only want a dedicated new rule with custom attributes, use the loading
phase rule builders in {doc}`/extending` instead. If you only need to inject an
extra runtime dependency such as a debugger, see {doc}`/howto/debuggers`.

## How a `py_binary` executable starts

Understanding the stock `rules_python` boot sequence makes it clear which part
of an executable you want to customize and which parts you want to keep:

```text
Bazel runs executable
  -> [1. Stage-1 launcher]  Finds runfiles and execs the venv Python interpreter
  -> [2. Venv + site init]  pyvenv.cfg and bazel.pth run _bazel_site_init.py
  -> [3. Stage-2 bootstrap] Wires up coverage, stamping, --debugger, and runpy
  -> [4. Your entry point]  Executes main or main_module
```

`rules_python` splits analysis of an executable into two composable helpers in
{obj}`executable_backends` (`@rules_python//python/api:executable_backends.bzl`):

* {obj}`executable_backends.create_default_venv` builds steps 2 and 3 (the
  skeleton virtual environment, `_bazel_site_init.py`, and stage-2 bootstrap).
* {obj}`executable_backends.create_default_launcher` builds step 1 (the
  stage-1 script, legacy zipapp, or Windows `.exe` wrapper).
* {obj}`executable_backends.create_default_executable` calls both and returns
  the stock result unchanged.

When a repository registers a toolchain for
{obj}`//python:executable_backend_toolchain_type`, `py_binary` and `py_test`
call that toolchain's `create_executable` callback instead of calling
`create_default_executable` directly. Your callback can keep both helpers,
customize one of them, or replace both.

## Minimal end-to-end example

The example below adds a build manifest file to every `py_binary` and `py_test`
in a repository without changing how those targets run.

First, write the backend callback and toolchain rule in `backend.bzl`:

```starlark
load(
    "@rules_python//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load(
    "@rules_python//python/api:executable_backends.bzl",
    "executable_backends",
)

def _create_executable(*, ctx, backend, executable_ctx):
    # Keep the stock venv and launcher.
    default = executable_backends.create_default_executable(executable_ctx)

    # Emit an extra manifest file on demand via an output group.
    manifest = ctx.actions.declare_file(
        executable_ctx.base_executable_name + ".manifest.json",
        sibling = executable_ctx.executable,
    )
    ctx.actions.write(
        output = manifest,
        content = json.encode({
            "imports": sorted(executable_ctx.imports.to_list()),
            "label": str(ctx.label),
            "tag": backend.data.tag,
        }),
    )
    return PyExecutableBackendResult(
        venv = default.venv,
        launcher = default.launcher,
        output_groups = {"py_manifest": depset([manifest])},
    )

def _manifest_backend_toolchain_impl(ctx):
    return [
        platform_common.ToolchainInfo(
            executable_backend = PyExecutableBackendInfo(
                create_executable = _create_executable,
                data = struct(tag = ctx.attr.tag),
            ),
        ),
    ]

manifest_backend_toolchain = rule(
    implementation = _manifest_backend_toolchain_impl,
    attrs = {
        "tag": attr.string(default = "example"),
    },
)
```

Next, declare the toolchain target in `BUILD.bazel`:

```starlark
load(":backend.bzl", "manifest_backend_toolchain")

manifest_backend_toolchain(
    name = "manifest_backend_impl",
)

toolchain(
    name = "manifest_backend_toolchain",
    toolchain = ":manifest_backend_impl",
    toolchain_type = "@rules_python//python:executable_backend_toolchain_type",
)
```

Then register the toolchain in `MODULE.bazel`:

```starlark
register_toolchains("//path/to:manifest_backend_toolchain")
```

You can also enable a backend for a single invocation without editing
`MODULE.bazel`:

```bash
bazel build //app:my_bin \
    --extra_toolchains=//path/to:manifest_backend_toolchain \
    --output_groups=+py_manifest
```

Every `create_executable(*, ctx, backend, executable_ctx)` callback receives:

* `ctx`: the rule context of the `py_binary` or `py_test` being analyzed.
* `backend`: the {obj}`PyExecutableBackendInfo` from your toolchain (access
  your resolved tools and flags through `backend.data`).
* `executable_ctx`: a plain-data {obj}`ExecutableContext` describing the
  target, runtime, imports, runfiles, and transitive dependency metadata.

Your callback must always return a {obj}`PyExecutableBackendResult`. Returning
`None`, calling a venv or launcher helper more than once, or returning handles
that do not match the helpers you called fails analysis with an explicit error.

## Choosing a customization mode

Pick the lightest mode that covers your use case. Keeping `create_default_venv`
preserves stock Python coverage, `--stamp` build data, `--debugger`, and
`py_zipapp` compatibility automatically.

| Mode | Helpers called | Replaces | Keeps automatically | Typical use case |
|---|---|---|---|---|
| **Fallback** | `create_default_executable` | Nothing | Everything | Declining targets your backend does not handle |
| **Add-on** | `create_default_executable` | Nothing | Everything | Sidecar PEX/shiv archives, manifests, reports |
| **Custom venv** | `create_default_venv` + `create_default_launcher` | `imports`, `venv_symlinks`, extra venv files | Stage-1, Windows `.exe`, coverage, stamping, `py_zipapp` | Merging directory wheels or custom venv files |
| **Custom stage-1** | `create_default_venv` only | Stage-1 executable (POSIX) | Venv, stage-2, coverage, stamping, `--debugger` | Native launchers, launch-time symlink materializers |
| **Full replacement** | Neither (`venv = None`) | Venv, stage-2, and stage-1 | Base runfiles only (degraded mode; see below) | Self-contained executable replacing stock boot |

### Fallback to stock behavior

When a target does not match your backend (for example, it has no custom
dependencies, or `--build_python_zip` is enabled), delegate directly to
{obj}`executable_backends.create_default_executable`:

```starlark
def _create_executable(*, ctx, backend, executable_ctx):
    if executable_ctx.build_zip_enabled or executable_ctx.is_legacy_runtime:
        return executable_backends.create_default_executable(executable_ctx)
    entries = executable_ctx.extensions.get(MyWheelDirInfo, depset()).to_list()
    if not entries:
        return executable_backends.create_default_executable(executable_ctx)
    ...
```

To opt out of an entire platform (such as Windows) at toolchain selection time,
register a matching `toolchain()` that returns
`ToolchainInfo(executable_backend = None)` or
`PyExecutableBackendInfo(create_executable = None)`.

### Add-on outputs on stock executables

Call `executable_backends.create_default_executable(executable_ctx)` and pass
its `venv` and `launcher` handles into a new `PyExecutableBackendResult` along
with your extra runfiles or lazy output groups:

```starlark
default = executable_backends.create_default_executable(executable_ctx)
return PyExecutableBackendResult(
    venv = default.venv,
    launcher = default.launcher,
    extra_runfiles = ctx.runfiles([report]),
    output_groups = {"my_report": depset([report])},
)
```

Because `output_groups` are lazy, Bazel only runs your packaging or reporting
actions when a user requests `--output_groups=+my_report`.

### Custom venv with default launcher

Filter `executable_ctx.imports` and `executable_ctx.venv_symlinks`, attach
extra venv files through `extra_venv_runfiles`, and delegate launching to
{obj}`executable_backends.create_default_launcher`:

```starlark
venv = executable_backends.create_default_venv(
    executable_ctx,
    imports = filtered_imports,
    venv_symlinks = filtered_symlinks,
    extra_venv_runfiles = ctx.runfiles([merged_site]),
)
return PyExecutableBackendResult(
    venv = venv,
    launcher = executable_backends.create_default_launcher(
        executable_ctx,
        venv = venv,
        imports = filtered_imports,
    ),
    output_groups = {"merged_site": depset([merged_site])},
)
```

Passing `imports` explicitly to `create_default_launcher` ensures that your
filtered imports are also honored on legacy runtimes (such as Bazel's old
autodetecting runtime, where `create_default_venv` returns `None`).

### Custom stage-1 launcher with default venv

Write `executable_ctx.executable` directly on POSIX and leave
`launcher = None`. Because the backend still creates the default venv and
executes `venv.stage2_bootstrap`, Python coverage, `--stamp` build data, and
`--debugger` continue to work.

Custom stage-1 launchers are currently POSIX-only. On Windows, keep
`create_default_launcher`, fall back to `create_default_executable`, or
register a Windows opt-out toolchain.

```starlark
if executable_ctx.is_windows:
    return executable_backends.create_default_executable(executable_ctx)

plan_file = ctx.actions.declare_file(
    executable_ctx.base_executable_name + ".plan",
    sibling = executable_ctx.executable,
)
venv = executable_backends.create_default_venv(
    executable_ctx,
    imports = filtered_imports,
    venv_symlinks = filtered_symlinks,
    extra_venv_runfiles = ctx.runfiles([plan_file]),
)
# Register the action writing plan_file here if it needs venv.root or
# venv.site_packages_rel.
ctx.actions.expand_template(
    output = executable_ctx.executable,
    template = backend.data.launcher_tpl,
    substitutions = {
        "%plan_rf%": executable_backends.runfiles_root_path(
            executable_ctx,
            plan_file.short_path,
        ),
        "%stage2_rf%": executable_backends.runfiles_root_path(
            executable_ctx,
            venv.stage2_bootstrap.short_path,
        ),
    },
    is_executable = True,
)

return PyExecutableBackendResult(
    venv = venv,
    extra_runfiles = ctx.runfiles([launch_info]),
    extra_default_outputs = depset([launch_info]),
    output_groups = {"my_plan": depset([plan_file])},
)
```

### Full replacement (skipping the default venv)

Omit both `create_default_venv` and `create_default_launcher` when you want to
build a self-contained executable directly from `executable_ctx.app_runfiles`.
Leaving `venv = None` skips creating `_bazel_site_init.py`, `pyvenv.cfg`,
`stage2_bootstrap`, and `.zip` actions:

```starlark
# Write executable_ctx.executable directly.
return PyExecutableBackendResult(
    extra_runfiles = my_runfiles,
    output_groups = {"my_package": depset([artifact])},
)
```

:::{note}
Full replacement is a degraded mode compared to keeping `create_default_venv`.
Because `_bazel_site_init.py` and `stage2_bootstrap` are not generated, targets
using `venv = None` lose:

* Python coverage collection (a backend can check
  `ctx.configuration.coverage_enabled` and fall back to
  `create_default_executable` when coverage is enabled);
* automatic wiring of the `--stamp` build-data path;
* `py_zipapp_binary` and `py_zipapp_test` wrapping;
* the venv fields on `PyExecutableInfo` (`stage2_bootstrap`, `venv_runfiles`,
  `venv_python_exe`, and symlink lists).
:::

## Passing metadata from custom dependency rules

Many backends pair with a custom dependency rule (for example, a rule that
unpacks a wheel into a directory output). Often that dependency does not sit
directly in a binary's `deps` — it sits behind ordinary `py_library` targets:

```text
my_wheel_dep  --->  py_library  --->  py_binary (your backend runs here)
```

To carry backend-specific metadata across unmodified `py_library` targets,
define a Starlark `provider()` owned by your ruleset and attach instances to
`PyInfo` with {obj}`PyInfoBuilder.add_extension`:

```starlark
MyWheelDirInfo = provider(
    fields = ["import_root", "wheel_dir"],
)

builder.add_extension(
    MyWheelDirInfo,
    MyWheelDirInfo(import_root = root_path, wheel_dir = unpacked_dir),
)
```

`PyInfo.extensions` is a `dict[Provider, depset]` that propagates automatically
through intermediate `py_library` targets and `PyInfoBuilder.merge()`, and
arrives in your callback as `executable_ctx.extensions`. Because each key is an
exported `Provider` symbol, multiple rulesets coexist without string naming
collisions and look up only their own depset via
`executable_ctx.extensions.get(MyWheelDirInfo, depset())`.

:::{note}
`rules_python` does **not** automatically add files referenced inside extension
entries to `DefaultInfo.default_runfiles`. Consume those files explicitly as
action inputs or merge them into runfiles if your executable needs them at
runtime.
:::

If you want your dependency rule to still work when the backend is disabled,
also emit stock-valid `imports` on `PyInfo`. Your backend can then claim those
entries and drop their redundant `imports` before calling
`create_default_venv`.

## Using build tools without dependency cycles

If your backend runs a build action (for example, to merge directories or build
a package), you need to be careful when that build tool is itself a
`py_binary`.

Because Bazel resolves the executable backend toolchain for every `py_binary`
that matches it, an ungated backend toolchain that depends on a `py_binary`
build tool (`cfg = "exec"`) creates a dependency cycle: analyzing the build
tool resolves the backend toolchain, which depends on the build tool.

You have two ways to avoid the cycle:

* **Gate the toolchain to target builds (recommended when your tools are
  `py_binary` targets):** Add
  `target_settings = ["@rules_python//python/config_settings:is_target_config"]`
  to your `toolchain()` declaration. Bazel then skips your backend when
  analyzing `cfg = "exec"` build tools, so those tools fall back to stock
  `rules_python` and the cycle disappears. Dependencies used by those exec
  tools must remain valid under stock `rules_python`.
* **Keep the toolchain ungated (needed if exec-configured `py_binary` tools
  also rely on your backend):** Omit `target_settings`, and do not depend on
  `py_binary` targets from your toolchain rule. Instead, run raw Python scripts
  using `executable_ctx.exec_tools.exec_runtime` or use compiled native tools
  (such as `cc_binary`).

When calling `ctx.actions.run` inside `create_executable`, pass the matching
`toolchain` argument so Bazel selects the right execution platform under
automatic execution groups:

* Pass `toolchain = executable_ctx.exec_tools_toolchain_type` when running an
  interpreter or tool from `executable_ctx.exec_tools`.
* Pass `toolchain = executable_ctx.executable_backend_toolchain_type` when
  running a `cfg = "exec"` tool carried in `backend.data`.

## Zipapp and legacy runtime compatibility

* **`--build_python_zip`:** This deprecated flag bundles a `py_binary` into a
  self-extracting zip file. Backends that rely on a custom stage-1 launcher
  should delegate to `executable_backends.create_default_executable(executable_ctx)`
  when `executable_ctx.build_zip_enabled` is `True`.
* **`py_zipapp_binary` and `py_zipapp_test`:** These rules package
  `PyExecutableInfo.app_runfiles` and `PyExecutableInfo.stage2_bootstrap`
  directly without running the stage-1 executable. Wrapping a full-replacement
  binary (`venv = None`) fails analysis with an explicit error.
* **Legacy runtimes:** Older non-venv runtimes (such as Bazel's deprecated
  autodetecting toolchain) lack a `stage2_bootstrap_template`, so
  `executable_ctx.is_legacy_runtime` is `True` and `create_default_venv`
  returns `None`. Check `executable_ctx.is_legacy_runtime` and delegate to
  `create_default_executable` unless you specifically support legacy runtimes.
