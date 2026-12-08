"""Public entry point for py_venv_planner_toolchain."""

load(
    "//python/private:py_venv_planner_toolchain.bzl",
    _PyVenvPlannerInfo = "PyVenvPlannerInfo",
    _py_venv_planner_toolchain = "py_venv_planner_toolchain",
)

PyVenvPlannerInfo = _PyVenvPlannerInfo
py_venv_planner_toolchain = _py_venv_planner_toolchain
