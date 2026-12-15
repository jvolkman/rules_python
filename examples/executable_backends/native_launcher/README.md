# Native C Stage-1 Launcher Executable Backend Example

This example demonstrates a `PyExecutableBackendInfo` toolchain that keeps
`rules_python`'s default virtual environment (`create_default_venv()`) and
stage-2 bootstrap while replacing only the POSIX stage-1 launcher
(`stage1_bootstrap_template.sh` / `python_bootstrap_template.txt`) with a
compiled C11 launcher.

## How it works

1. `//launcher:native_launcher` compiles `launcher/native_launcher.c` once for
   the target platform as a `cc_binary` (no Python dependency cycle).
2. For each `py_binary` or `py_test`, the backend calls
   `executable_backends.create_default_venv(executable_ctx)` and appends a
   small NUL-delimited config trailer (`[payload][uint64_le len]["RPEXCFG1"]`)
   to a copy of the compiled launcher binary at `executable_ctx.executable`,
   returning `PyExecutableBackendResult(venv = venv, launcher = None)`.
3. At runtime, the launcher reads its own trailer via `/proc/self/exe` (or
   `_NSGetExecutablePath` on macOS), locates the runfiles root, exports
   `RUNFILES_DIR` and default `PYTHONSAFEPATH=1`, and directly `execv`s the
   venv Python interpreter without spawning bash.
4. When `venv.recreate_at_runtime` is `True` (for example under
   `--@rules_python//python/config_settings:venvs_use_declare_symlink=no`),
   the Linux launcher snapshots the small set of Bazel-managed files under
   `<venv_root>`, mounts a private in-memory `tmpfs` over `<venv_root>` via
   `unshare(CLONE_NEWUSER | CLONE_NEWNS)`, recreates `bin/<python>`, and
   `execv`s Python directly. No temporary directory is written to disk and no
   wrapper parent remains in the process tree. When `RULES_PYTHON_EXTRACT_ROOT`
   is set, or when `RULES_PYTHON_VENV_MOUNT=never` / `unshare` returns `EPERM`
   / non-Linux, the launcher falls back to disk materialization.

## Running the example

```bash
cd examples/executable_backends/native_launcher
bazel run //app:demo
bazel test //...
```

Toggle back to stock bash stage-1 per build or per target via
`config_settings`:

```bash
bazel run //app:demo --//launcher:mode=stock
```

## Stage-1 parity vs deliberate omissions

Replicated from `python/private/stage1_bootstrap_template.sh`:

- Runfiles discovery (`RUNFILES_DIR`, `RUNFILES_MANIFEST_FILE`, `argv[0]`
  symlink-walking `.runfiles` discovery, and `/proc/self/exe` fallback),
  always verified against `<root>/<stage2_bootstrap>`.
- Exporting `RUNFILES_DIR` and `RULES_PYTHON_TESTING_RUNFILES_ROOT`.
- Defaulting `PYTHONSAFEPATH=1` only when unset (preserving `PYTHONSAFEPATH=""`
  opt-out) and unsetting `__PYVENV_LAUNCHER__`.
- Target `interpreter_args` and `RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS`
  (whitespace-split, prepended, and unset before exec).
- `RULES_PYTHON_BOOTSTRAP_VERBOSE` stderr logging.
- `recreate_venv_at_runtime` (private Linux `tmpfs` + `execv`,
  `RULES_PYTHON_EXTRACT_ROOT`, and `mkdtemp` + signal-forwarding fallback) and
  `resolve_python_binary_at_runtime` (`sys.executable` resolution).
- Both `--bootstrap_impl=script` and `--bootstrap_impl=system_python`
  (`create_default_venv()` already configures `_bazel_site_init.py` for each).

Deliberately omitted (falls back to stock via
`executable_backends.create_default_executable(executable_ctx)` or toolchain
constraints):

- `--build_python_zip` / self-extracting zipapp (`IS_ZIPFILE=1`).
- Windows targets (toolchains match Linux and macOS only; Windows falls back to
  stock).
- Legacy runtimes (`is_legacy_runtime`) and exec/tool targets
  (`is_tool_config`).
- Manifest-only runfiles lookup without a runfiles directory tree on disk.
- Legacy `python_zip_file` output group (only produced by
  `create_default_launcher()`).
- macOS Apple Silicon ad-hoc re-signing after appending the binary trailer:
  appending bytes after EOF is valid for Linux ELF binaries, whereas signed
  Mach-O arm64 binaries require re-signing (`codesign -s - -f`) or a Mach-O
  section.
