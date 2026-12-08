"""Toolchain rule providing a customizable target-platform launcher."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":common_labels.bzl", "labels")
load(":sentinel_impl.bzl", "SentinelInfo")

PyLauncherInfo = provider(
    doc = """
Provider carrying the target-platform executable launcher for
`//python:launcher_toolchain_type`.
""",
    fields = {
        "always_run": """
:type: bool

Only applies when `mode == "pre_exec"`. If `False`, the launcher is only wired
when the binary has a generated venv plan; if `True`, stage-1 always hands off
to the launcher.
""",
        "launcher": """
:type: Target | None

Target-platform executable (`cfg = "target"`). `None` disables custom launching.
""",
        "launcher_maker": """
:type: Target | None

Optional `cfg = "exec"` tool used when `mode == "stage1"` to combine `launcher`
and a key=value `launch_info` file into a single standalone output executable:
`launcher_maker <launcher_path> <launch_info_path> <output_path>`.

When `None`, `py_binary` creates a zero-copy symlink from the output executable
to `launcher` and emits a sibling `<executable>.launch_info` file alongside it.
""",
        "mode": """
:type: str

Either `"stage1"` (replaces `rules_python`'s bash / `system_python` stage-1
bootstrap entirely using a `launch_info` file) or `"pre_exec"` (keeps stage-1
runfiles discovery and `exec`s `launcher` immediately before Python).
""",
    },
)

def _py_launcher_toolchain_impl(ctx):
    extra_kwargs = {}
    if ctx.attr._visible_for_testing[BuildSettingInfo].value:
        extra_kwargs["toolchain_label"] = ctx.label

    launcher = ctx.attr.launcher
    if launcher != None and SentinelInfo in launcher:
        launcher = None

    launcher_maker = ctx.attr.launcher_maker
    if launcher_maker != None and SentinelInfo in launcher_maker:
        launcher_maker = None

    return [
        platform_common.ToolchainInfo(
            launcher_info = PyLauncherInfo(
                always_run = ctx.attr.always_run,
                launcher = launcher,
                launcher_maker = launcher_maker,
                mode = ctx.attr.mode,
            ),
            **extra_kwargs
        ),
    ]

py_launcher_toolchain = rule(
    implementation = _py_launcher_toolchain_impl,
    doc = """
Defines a toolchain for `//python:launcher_toolchain_type`.

Provides `ToolchainInfo` with:
* `launcher_info`: {type}`PyLauncherInfo`
""",
    attrs = {
        "always_run": attr.bool(
            default = False,
            doc = """
In `mode = "pre_exec"`, invoke the launcher even for binaries without a venv
plan. Ignored in `mode = "stage1"` (which always handles non-zip binaries).
""",
        ),
        "launcher": attr.label(
            # allow_files rather than allow_single_file so py_binary targets
            # (whose DefaultInfo.files has multiple files) are accepted.
            allow_files = True,
            cfg = "target",
            default = "//python:none",
            doc = """
Target-platform launcher executable. Specify `//python:none` to disable.
""",
        ),
        "launcher_maker": attr.label(
            allow_files = True,
            cfg = "exec",
            default = "//python:none",
            doc = """
Optional exec-platform tool that combines `launcher` and `launch_info` into a
standalone binary when `mode = "stage1"`. Specify `//python:none` to use a
zero-copy symlink plus a sibling `<executable>.launch_info` file instead.
""",
        ),
        "mode": attr.string(
            default = "stage1",
            values = ["stage1", "pre_exec"],
            doc = """
Integration mode:
* `"stage1"`: replaces the stage-1 bootstrap script completely.
* `"pre_exec"`: keeps stage-1 bootstrap and `exec`s `launcher` right before
  invoking the Python interpreter.
""",
        ),
        "_visible_for_testing": attr.label(
            default = labels.VISIBLE_FOR_TESTING,
        ),
    },
)
