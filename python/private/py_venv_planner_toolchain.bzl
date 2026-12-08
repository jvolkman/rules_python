"""Toolchain rule providing a build-time venv planner executable."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":common_labels.bzl", "labels")
load(":sentinel_impl.bzl", "SentinelInfo")

PyVenvPlannerInfo = provider(
    doc = """
Provider carrying the build-time venv planner executable for
`//python:venv_planner_toolchain_type`.
""",
    fields = {
        "planner": """
:type: Target | None

Executable target (`cfg = "exec"`) invoked by `py_binary` / `py_test` when
dependencies provide {obj}`VenvSymlinkKind.MANIFEST` entries.

CLI contract for `PyMakeVenvPlan`:
  `planner --site-packages-rel <rel> --venv-runfiles-root <rf_root>
           --plan-output <plan_file> @<entries_param_file>`
  where each param-file line is
  `--entry=<wheel_rf_root>|<package>|<version>|<manifest_path>`.

CLI contract for lazy `PyMakeVenvTar` (`python_venv_symlinks_tar` output group):
  `planner --from-plan <plan_file> --venv-runfiles-root <rf_root>
           --tar-output <tar_file>`
""",
    },
)

def _py_venv_planner_toolchain_impl(ctx):
    extra_kwargs = {}
    if ctx.attr._visible_for_testing[BuildSettingInfo].value:
        extra_kwargs["toolchain_label"] = ctx.label

    planner = ctx.attr.planner
    if planner != None and SentinelInfo in planner:
        planner = None

    return [
        platform_common.ToolchainInfo(
            venv_planner = PyVenvPlannerInfo(
                planner = planner,
            ),
            **extra_kwargs
        ),
    ]

py_venv_planner_toolchain = rule(
    implementation = _py_venv_planner_toolchain_impl,
    doc = """
Defines a toolchain for `//python:venv_planner_toolchain_type`.

Provides `ToolchainInfo` with:
* `venv_planner`: {type}`PyVenvPlannerInfo`
""",
    attrs = {
        "planner": attr.label(
            # allow_files rather than allow_single_file so py_binary targets
            # (whose DefaultInfo.files has multiple files) are accepted.
            allow_files = True,
            cfg = "exec",
            default = "//python:none",
            doc = """
Build-time executable that merges per-package manifests into a venv plan and
optional symlink tar layer. Specify `//python:none` to disable.
""",
        ),
        "_visible_for_testing": attr.label(
            default = labels.VISIBLE_FOR_TESTING,
        ),
    },
)
