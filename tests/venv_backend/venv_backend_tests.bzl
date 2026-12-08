"""Starlark analysis tests for venv planner and custom launcher toolchains."""

load("@rules_testing//lib:analysis_test.bzl", "analysis_test")
load("@rules_testing//lib:test_suite.bzl", "test_suite")
load("@rules_testing//lib:truth.bzl", "matching")
load("@rules_testing//lib:util.bzl", rt_util = "util")
load("//python:py_binary.bzl", "py_binary")
load(
    "//python:py_launcher_toolchain.bzl",
    "PyLauncherInfo",
    "py_launcher_toolchain",
)
load(
    "//python:py_venv_planner_toolchain.bzl",
    "PyVenvPlannerInfo",
    "py_venv_planner_toolchain",
)
load("//tests/support:support.bzl", "NOT_WINDOWS")
load(":manifest_pkg.bzl", "manifest_tree_lib")

_tests = []

_BOOTSTRAP_IMPL = str(Label("//python/config_settings:bootstrap_impl"))

def _pkg_label(rel):
    return str(native.package_relative_label(rel))

def _actions_by_mnemonic(target, mnemonic):
    return [a for a in target.actions if a.mnemonic == mnemonic]

def _test_planner_toolchain_default_none(name):
    rt_util.helper_target(
        py_venv_planner_toolchain,
        name = name + "_subject",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_planner_toolchain_default_none_impl,
    )

def _test_planner_toolchain_default_none_impl(env, target):
    tc = target[platform_common.ToolchainInfo]
    env.expect.that_bool(tc.venv_planner.planner == None).equals(True)

_tests.append(_test_planner_toolchain_default_none)

def _test_planner_toolchain_with_planner(name):
    rt_util.helper_target(
        py_venv_planner_toolchain,
        name = name + "_subject",
        planner = ":mock_planner",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_planner_toolchain_with_planner_impl,
    )

def _test_planner_toolchain_with_planner_impl(env, target):
    tc = target[platform_common.ToolchainInfo]
    env.expect.that_bool(tc.venv_planner.planner != None).equals(True)

    # Exercise PyVenvPlannerInfo symbol export.
    info = PyVenvPlannerInfo(planner = tc.venv_planner.planner)
    env.expect.that_bool(info.planner != None).equals(True)

_tests.append(_test_planner_toolchain_with_planner)

def _test_launcher_toolchain_defaults_and_fields(name):
    rt_util.helper_target(
        py_launcher_toolchain,
        name = name + "_none",
    )
    rt_util.helper_target(
        py_launcher_toolchain,
        name = name + "_custom",
        launcher = ":mock_pre_exec_launcher",
        launcher_maker = ":mock_launcher_maker",
        mode = "pre_exec",
        always_run = True,
    )
    analysis_test(
        name = name,
        targets = {
            "none": name + "_none",
            "custom": name + "_custom",
        },
        impl = _test_launcher_toolchain_defaults_and_fields_impl,
    )

def _test_launcher_toolchain_defaults_and_fields_impl(env, targets):
    none_info = targets.none[platform_common.ToolchainInfo].launcher_info
    env.expect.that_bool(none_info.launcher == None).equals(True)
    env.expect.that_bool(none_info.launcher_maker == None).equals(True)
    env.expect.that_str(none_info.mode).equals("stage1")
    env.expect.that_bool(none_info.always_run).equals(False)

    custom_info = targets.custom[platform_common.ToolchainInfo].launcher_info
    env.expect.that_bool(custom_info.launcher != None).equals(True)
    env.expect.that_bool(custom_info.launcher_maker != None).equals(True)
    env.expect.that_str(custom_info.mode).equals("pre_exec")
    env.expect.that_bool(custom_info.always_run).equals(True)

    # Exercise PyLauncherInfo symbol export.
    copied = PyLauncherInfo(
        launcher = custom_info.launcher,
        launcher_maker = custom_info.launcher_maker,
        mode = custom_info.mode,
        always_run = custom_info.always_run,
    )
    env.expect.that_str(copied.mode).equals("pre_exec")

_tests.append(_test_launcher_toolchain_defaults_and_fields)

def _test_no_manifest_no_toolchains_no_extra_actions(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_no_manifest_no_toolchains_no_extra_actions_impl,
    )

def _test_no_manifest_no_toolchains_no_extra_actions_impl(env, target):
    env.expect.that_collection(
        _actions_by_mnemonic(target, "PyMakeVenvPlan"),
    ).has_size(0)
    env.expect.that_collection(
        _actions_by_mnemonic(target, "PyMakeVenvTar"),
    ).has_size(0)
    env.expect.that_collection(
        _actions_by_mnemonic(target, "PyBuildLauncher"),
    ).has_size(0)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "python_venv_plan")).equals(False)
    env.expect.that_bool(hasattr(og, "python_venv_symlinks_tar")).equals(False)

_tests.append(_test_no_manifest_no_toolchains_no_extra_actions)

def _test_manifest_plan_inputs_and_output_groups(name):
    rt_util.helper_target(
        manifest_tree_lib,
        name = name + "_pkg_v1",
        package = "demo_pkg",
        version = "1.0.0",
        contents = {
            "demo_pkg/__init__.py": "VERSION = '1.0.0'\n",
        },
    )
    rt_util.helper_target(
        manifest_tree_lib,
        name = name + "_pkg_v2",
        package = "demo_pkg",
        version = "2.0.0",
        contents = {
            "demo_pkg/__init__.py": "VERSION = '2.0.0'\n",
        },
    )
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
        deps = [
            ":" + name + "_pkg_v1",
            ":" + name + "_pkg_v2",
        ],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_manifest_plan_inputs_and_output_groups_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_planner_toolchain"),
                _pkg_label(":mock_pre_exec_launcher_toolchain"),
            ],
            _BOOTSTRAP_IMPL: "script",
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_manifest_plan_inputs_and_output_groups_impl(env, target):
    plan_actions = _actions_by_mnemonic(target, "PyMakeVenvPlan")
    env.expect.that_collection(plan_actions).has_size(1)
    plan_inputs = [f.basename for f in plan_actions[0].inputs.to_list()]

    # Only v1's manifest file is an input (v2 is deduplicated by package name);
    # the TreeArtifact directory must NEVER be an input to PyMakeVenvPlan.
    env.expect.that_collection(plan_inputs).contains_predicate(
        matching.str_endswith("_pkg_v1.manifest"),
    )
    env.expect.that_collection(plan_inputs).not_contains_predicate(
        matching.str_endswith("_pkg_v2.manifest"),
    )
    env.expect.that_collection(plan_inputs).not_contains_predicate(
        matching.str_endswith("_tree"),
    )

    # Backing TreeArtifact for v1 must be staged into runfiles.
    env.expect.that_target(target).runfiles().contains_predicate(
        matching.str_endswith("_pkg_v1_tree"),
    )
    env.expect.that_target(target).runfiles().contains_predicate(
        matching.str_endswith("mock_pre_exec_launcher.sh"),
    )

    # Lazy PyMakeVenvTar action + OutputGroupInfo entries exist.
    tar_actions = _actions_by_mnemonic(target, "PyMakeVenvTar")
    env.expect.that_collection(tar_actions).has_size(1)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "python_venv_plan")).equals(True)
    env.expect.that_bool(hasattr(og, "python_venv_symlinks_tar")).equals(True)
    env.expect.that_depset_of_files(og.python_venv_plan).contains_predicate(
        matching.file_basename_equals("_bazel_venv_plan"),
    )
    env.expect.that_depset_of_files(
        og.python_venv_symlinks_tar,
    ).contains_predicate(
        matching.file_path_matches("*.venv_symlinks.tar"),
    )

_tests.append(_test_manifest_plan_inputs_and_output_groups)

def _test_stage1_symlink_mode_without_manifest(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
        interpreter_args = ["-O", "-u"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_stage1_symlink_mode_without_manifest_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_stage1_launcher_toolchain"),
            ],
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_stage1_symlink_mode_without_manifest_impl(env, target):
    env.expect.that_collection(
        _actions_by_mnemonic(target, "PyBuildLauncher"),
    ).has_size(0)
    env.expect.that_collection(
        _actions_by_mnemonic(target, "PyMakeVenvPlan"),
    ).has_size(0)

    # Sibling <name>.launch_info is emitted in default outputs and runfiles.
    env.expect.that_target(target).default_outputs().contains_predicate(
        matching.file_path_matches("*_subject.launch_info"),
    )
    env.expect.that_target(target).runfiles().contains_predicate(
        matching.str_endswith("_subject.launch_info"),
    )

    # Verify launch_info FileWrite action content.
    launch_info_actions = [
        a
        for a in target.actions
        if a.mnemonic == "FileWrite" and any([
            o.basename.endswith(".launch_info")
            for o in a.outputs.to_list()
        ])
    ]
    env.expect.that_collection(launch_info_actions).has_size(1)
    content = launch_info_actions[0].content
    env.expect.that_str(content).contains("workspace_name=")
    env.expect.that_str(content).contains("stage2_bootstrap=")
    env.expect.that_str(content).contains("python_binary=")
    env.expect.that_str(content).contains("venv_root=")
    env.expect.that_str(content).contains("venv_plan=\n")
    env.expect.that_str(content).contains("interpreter_arg=-O\n")
    env.expect.that_str(content).contains("interpreter_arg=-u\n")

    # Executable itself is created via Symlink (not TemplateExpand).
    exe = target[DefaultInfo].files_to_run.executable
    exe_actions = [
        a
        for a in target.actions
        if exe in a.outputs.to_list()
    ]
    env.expect.that_collection(exe_actions).has_size(1)
    env.expect.that_str(exe_actions[0].mnemonic).equals("ExecutableSymlink")

_tests.append(_test_stage1_symlink_mode_without_manifest)

def _test_stage1_symlink_mode_with_manifest(name):
    rt_util.helper_target(
        manifest_tree_lib,
        name = name + "_pkg",
        package = "demo_pkg",
        version = "1.0.0",
        contents = {
            "demo_pkg/__init__.py": "VALUE = 1\n",
        },
    )
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
        deps = [":" + name + "_pkg"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_stage1_symlink_mode_with_manifest_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_planner_toolchain"),
                _pkg_label(":mock_stage1_launcher_toolchain"),
            ],
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_stage1_symlink_mode_with_manifest_impl(env, target):
    launch_info_actions = [
        a
        for a in target.actions
        if a.mnemonic == "FileWrite" and any([
            o.basename.endswith(".launch_info")
            for o in a.outputs.to_list()
        ])
    ]
    env.expect.that_collection(launch_info_actions).has_size(1)
    env.expect.that_str(launch_info_actions[0].content).contains(
        "_bazel_venv_plan\n",
    )

_tests.append(_test_stage1_symlink_mode_with_manifest)

def _test_stage1_launcher_maker_mode(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_stage1_launcher_maker_mode_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_stage1_maker_launcher_toolchain"),
            ],
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_stage1_launcher_maker_mode_impl(env, target):
    maker_actions = _actions_by_mnemonic(target, "PyBuildLauncher")
    env.expect.that_collection(maker_actions).has_size(1)
    exe = target[DefaultInfo].files_to_run.executable
    env.expect.that_collection(maker_actions[0].outputs.to_list()).contains(exe)
    env.expect.that_target(target).default_outputs().not_contains_predicate(
        matching.file_path_matches("*.launch_info"),
    )

_tests.append(_test_stage1_launcher_maker_mode)

def _test_pre_exec_always_run_default_off(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_pre_exec_always_run_off_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_pre_exec_launcher_toolchain"),
            ],
            _BOOTSTRAP_IMPL: "script",
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_pre_exec_always_run_off_impl(env, target):
    env.expect.that_target(target).runfiles().not_contains_predicate(
        matching.str_endswith("mock_pre_exec_launcher.sh"),
    )

_tests.append(_test_pre_exec_always_run_default_off)

def _test_pre_exec_always_run_enabled(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_pre_exec_always_run_on_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_pre_exec_always_launcher_toolchain"),
            ],
            _BOOTSTRAP_IMPL: "script",
        },
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_pre_exec_always_run_on_impl(env, target):
    env.expect.that_target(target).runfiles().contains_predicate(
        matching.str_endswith("mock_pre_exec_launcher.sh"),
    )

_tests.append(_test_pre_exec_always_run_enabled)

def _test_manifest_missing_planner_fails(name):
    rt_util.helper_target(
        manifest_tree_lib,
        name = name + "_pkg",
        package = "demo_pkg",
        version = "1.0.0",
        contents = {"demo_pkg/__init__.py": ""},
    )
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
        deps = [":" + name + "_pkg"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_manifest_missing_planner_fails_impl,
        expect_failure = True,
    )

def _test_manifest_missing_planner_fails_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches("*venv_planner_toolchain_type*"),
    )

_tests.append(_test_manifest_missing_planner_fails)

def _test_manifest_missing_launcher_fails(name):
    rt_util.helper_target(
        manifest_tree_lib,
        name = name + "_pkg",
        package = "demo_pkg",
        version = "1.0.0",
        contents = {"demo_pkg/__init__.py": ""},
    )
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["dummy_main.py"],
        main = "dummy_main.py",
        deps = [":" + name + "_pkg"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        impl = _test_manifest_missing_launcher_fails_impl,
        config_settings = {
            "//command_line_option:extra_toolchains": [
                _pkg_label(":mock_planner_toolchain"),
            ],
        },
        expect_failure = True,
        attr_values = {"target_compatible_with": NOT_WINDOWS},
    )

def _test_manifest_missing_launcher_fails_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches("*launcher_toolchain_type*"),
    )

_tests.append(_test_manifest_missing_launcher_fails)

def venv_backend_test_suite(name):
    test_suite(name = name, tests = _tests)
