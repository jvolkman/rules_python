"""Starlark analysis tests for PyExecutableBackendInfo toolchains."""

load("@rules_testing//lib:analysis_test.bzl", "analysis_test")
load("@rules_testing//lib:test_suite.bzl", "test_suite")
load("@rules_testing//lib:truth.bzl", "matching")
load("@rules_testing//lib:util.bzl", rt_util = "util")
load("//python:features.bzl", "features")
load("//python:py_binary.bzl", "py_binary")
load(
    "//python:py_executable_backend_info.bzl",
    "PyExecutableBackendInfo",
    "PyExecutableBackendResult",
)
load("//python:py_executable_info.bzl", "PyExecutableInfo")
load("//python/api:executable_backends.bzl", "executable_backends")
load("//python/private:common.bzl", "maybe_builtin_build_python_zip")  # buildifier: disable=bzl-visibility
load("//python/private:common_labels.bzl", "labels")  # buildifier: disable=bzl-visibility
load("//python/zipapp:py_zipapp_binary.bzl", "py_zipapp_binary")
load("//tests/support:support.bzl", "CC_TOOLCHAIN")
load("//tests/support/platforms:platforms.bzl", "platform_targets")

_CUSTOM_LAUNCHER_TC = str(
    Label("//tests/executable_backend:custom_launcher_backend_toolchain"),
)
_CUSTOM_VENV_DEFAULT_LAUNCHER_TC = str(
    Label("//tests/executable_backend:custom_venv_default_launcher_backend_toolchain"),
)
_ADDON_ONLY_TC = str(
    Label("//tests/executable_backend:addon_only_backend_toolchain"),
)
_FULL_REPLACEMENT_TC = str(
    Label("//tests/executable_backend:full_replacement_backend_toolchain"),
)
_GATED_PY_BINARY_TOOL_TC = str(
    Label("//tests/executable_backend:gated_py_binary_tool_backend_toolchain"),
)
_NOOP_TC = str(Label("//tests/executable_backend:noop_backend_toolchain"))
_LEGACY_CUSTOM_IMPORTS_TC = str(
    Label("//tests/executable_backend:legacy_custom_imports_backend_toolchain"),
)
_LEGACY_PY_RUNTIME_TC = str(
    Label("//tests/support:legacy_py_runtime_toolchain"),
)

_LINUX_CONFIG = {
    "//command_line_option:extra_execution_platforms": [
        platform_targets.LINUX_X86_64,
    ],
    "//command_line_option:platforms": [platform_targets.LINUX_X86_64],
}

_WINDOWS_CONFIG = {
    "//command_line_option:extra_execution_platforms": [
        platform_targets.WINDOWS_X86_64,
    ],
    "//command_line_option:platforms": [platform_targets.WINDOWS_X86_64],
}

_tests = []

def _test_feature_detection_and_providers(name):
    rt_util.helper_target(
        native.filegroup,
        name = name + "_files",
        srcs = ["fake_manifest.json"],
    )
    analysis_test(
        name = name,
        target = name + "_files",
        impl = _test_feature_detection_and_providers_impl,
    )

def _test_feature_detection_and_providers_impl(env, target):
    manifest = target[DefaultInfo].files.to_list()[0]

    env.expect.that_bool(
        "//python/api:executable_backends" in features.targets,
    ).equals(True)
    env.expect.that_bool(
        "//python/config_settings:is_target_config" in features.targets,
    ).equals(True)
    env.expect.that_bool(
        "//python:executable_backend_toolchain_type" in features.targets,
    ).equals(True)
    env.expect.that_bool(
        "//python:py_executable_backend_info" in features.targets,
    ).equals(True)
    env.expect.that_collection(
        features.loadable_symbols["//python/api:executable_backends.bzl"],
    ).contains_exactly(["executable_backends"])
    env.expect.that_collection(
        features.loadable_symbols["//python:py_executable_backend_info.bzl"],
    ).contains_exactly(["PyExecutableBackendInfo", "PyExecutableBackendResult"])
    for helper in [
        "create_default_executable",
        "create_default_launcher",
        "create_default_venv",
        "runfiles_root_path",
    ]:
        env.expect.that_bool(hasattr(executable_backends, helper)).equals(True)

    info = PyExecutableBackendInfo(data = struct(tag = "demo"))
    env.expect.that_str(info.data.tag).equals("demo")
    env.expect.that_bool(info.create_executable == None).equals(True)

    res = PyExecutableBackendResult(extra_default_outputs = depset([manifest]))
    env.expect.that_bool(res.venv == None).equals(True)
    env.expect.that_bool(res.launcher == None).equals(True)
    env.expect.that_depset_of_files(
        res.extra_default_outputs,
    ).contains_exactly([
        "tests/executable_backend/fake_manifest.json",
    ])

_tests.append(_test_feature_detection_and_providers)

def _test_stock_without_backend_toolchain(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = [
            "//tests/executable_backend:top_lib",
            "//tests/executable_backend:unclaimed_dep",
        ],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [CC_TOOLCHAIN],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_stock_without_backend_toolchain_impl,
    )

def _test_stock_without_backend_toolchain_impl(env, target):
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(False)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)

    venv_symlink_paths = [
        s.path.split("/")[-1]
        for s in target[PyExecutableInfo].venv_runfiles.root_symlinks.to_list()
    ]
    env.expect.that_collection(venv_symlink_paths).contains_at_least([
        "fake_mod.py",
        "unclaimed_mod.py",
    ])

_tests.append(_test_stock_without_backend_toolchain)

def _test_fallback_default_executable(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = ["//tests/executable_backend:top_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [_NOOP_TC, CC_TOOLCHAIN],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_fallback_impl,
    )

def _test_fallback_no_matching_data(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["fallback_e2e_test.py"],
        main = "fallback_e2e_test.py",
        deps = ["//tests/executable_backend:mid_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _CUSTOM_LAUNCHER_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_fallback_impl,
    )

def _test_fallback_impl(env, target):
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(False)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)

    exe = target[DefaultInfo].files_to_run.executable
    env.expect.that_target(target).action_generating(
        exe.short_path,
    ).mnemonic().equals("TemplateExpand")

_tests.append(_test_fallback_default_executable)
_tests.append(_test_fallback_no_matching_data)

def _test_addon_only(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = ["//tests/executable_backend:top_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _ADDON_ONLY_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_addon_only_impl,
    )

def _test_addon_only_impl(env, target):
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_addon")).equals(True)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)
    env.expect.that_bool(
        target[PyExecutableInfo].stage2_bootstrap != None,
    ).equals(True)

    exe = target[DefaultInfo].files_to_run.executable
    env.expect.that_target(target).action_generating(
        exe.short_path,
    ).mnemonic().equals("TemplateExpand")

_tests.append(_test_addon_only)

def _test_custom_venv_with_default_launcher(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = [
            "//tests/executable_backend:top_lib",
            "//tests/executable_backend:unclaimed_dep",
        ],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _CUSTOM_VENV_DEFAULT_LAUNCHER_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_custom_venv_with_default_launcher_impl,
    )

def _test_custom_venv_with_default_launcher_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(True)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)

    plan_file = og.test_backend_plan.to_list()[0]
    zip_file = og.python_zip_file.to_list()[0]

    # extra_venv_runfiles flows into venv_runfiles, app_runfiles, and zip.
    venv_basenames = [
        f.basename
        for f in target[PyExecutableInfo].venv_runfiles.files.to_list()
    ]
    env.expect.that_collection(venv_basenames).contains(plan_file.basename)

    zip_action = t.action_generating(zip_file.short_path)
    zip_input_basenames = [
        f.basename
        for f in zip_action.actual.inputs.to_list()
    ]
    env.expect.that_collection(zip_input_basenames).contains(plan_file.basename)

    # Stock stage-1 launcher ran.
    exe = target[DefaultInfo].files_to_run.executable
    t.action_generating(exe.short_path).mnemonic().equals("TemplateExpand")

_tests.append(_test_custom_venv_with_default_launcher)

def _test_custom_launcher_with_default_venv_linux(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = [
            "//tests/executable_backend:top_lib",
            "//tests/executable_backend:unclaimed_dep",
        ],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _CUSTOM_LAUNCHER_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_custom_launcher_with_default_venv_linux_impl,
    )

def _test_custom_launcher_with_default_venv_linux_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(True)

    # Custom launcher did not call create_default_launcher, so no stale zip.
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(False)

    plan_files = og.test_backend_plan.to_list()
    env.expect.that_int(len(plan_files)).equals(1)
    env.expect.that_str(plan_files[0].basename).contains(".backend_plan.json")

    venv_symlink_names = [
        s.path.split("/")[-1]
        for s in target[PyExecutableInfo].venv_runfiles.root_symlinks.to_list()
    ]
    env.expect.that_collection(venv_symlink_names).contains("unclaimed_mod.py")
    env.expect.that_collection(venv_symlink_names).not_contains("fake_mod.py")

    site_init_files = [
        f
        for f in target[PyExecutableInfo].venv_runfiles.files.to_list()
        if f.basename == "_bazel_site_init.py"
    ]
    env.expect.that_int(len(site_init_files)).equals(1)
    site_imports_str = t.action_generating(
        site_init_files[0].short_path,
    ).actual.substitutions["%imports%"]
    env.expect.that_str(site_imports_str).contains("unclaimed_site_packages")
    env.expect.that_bool(
        "fake_pkg_site_packages" in site_imports_str,
    ).equals(False)

    stage2_imports_str = t.action_generating(
        target[PyExecutableInfo].stage2_bootstrap.short_path,
    ).actual.substitutions["%imports%"]
    env.expect.that_str(stage2_imports_str).contains("unclaimed_site_packages")
    env.expect.that_bool(
        "fake_pkg_site_packages" in stage2_imports_str,
    ).equals(False)

    exe = target[DefaultInfo].files_to_run.executable
    exe_action = t.action_generating(exe.short_path)
    exe_action.substitutions().keys().contains("%plan_rf%")

    marker_basename = exe.basename + ".backend_marker.txt"
    default_output_basenames = [
        f.basename
        for f in target[DefaultInfo].files.to_list()
    ]
    env.expect.that_collection(default_output_basenames).contains(
        marker_basename,
    )

    venv_runfile_basenames = [
        f.basename
        for f in target[PyExecutableInfo].venv_runfiles.files.to_list()
    ]
    env.expect.that_collection(venv_runfile_basenames).contains(
        plan_files[0].basename,
    )
    env.expect.that_collection(venv_runfile_basenames).not_contains(
        marker_basename,
    )

    runfile_basenames = [
        f.basename
        for f in target[DefaultInfo].default_runfiles.files.to_list()
    ]
    env.expect.that_collection(runfile_basenames).contains_at_least([
        plan_files[0].basename,
        marker_basename,
    ])

_tests.append(_test_custom_launcher_with_default_venv_linux)

def _test_custom_venv_with_default_launcher_windows(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = [
            "//tests/executable_backend:top_lib",
            "//tests/executable_backend:unclaimed_dep",
        ],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _WINDOWS_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _CUSTOM_VENV_DEFAULT_LAUNCHER_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_custom_venv_with_default_launcher_windows_impl,
    )

def _test_custom_venv_with_default_launcher_windows_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(True)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)

    exe = target[DefaultInfo].files_to_run.executable
    env.expect.that_str(exe.extension).equals("exe")
    t.action_generating(exe.short_path).mnemonic().equals("PyBuildLauncher")

    base_name = exe.basename[:-4]
    bootstrap_files = [
        f
        for f in target[DefaultInfo].files.to_list()
        if f.basename == base_name
    ]
    env.expect.that_int(len(bootstrap_files)).equals(1)

_tests.append(_test_custom_venv_with_default_launcher_windows)

def _test_full_replacement_linux(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["full_replacement_e2e_test.py"],
        main = "full_replacement_e2e_test.py",
        deps = ["//tests/executable_backend:top_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _FULL_REPLACEMENT_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_full_replacement_linux_impl,
    )

def _test_full_replacement_linux_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_full_replacement")).equals(True)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(False)

    py_exe = target[PyExecutableInfo]
    env.expect.that_bool(py_exe.stage2_bootstrap == None).equals(True)
    env.expect.that_bool(py_exe.venv_runfiles == None).equals(True)
    env.expect.that_bool(py_exe.venv_python_exe == None).equals(True)

    output_basenames = []
    for action in target.actions:
        for out in action.outputs.to_list():
            output_basenames.append(out.basename)
    env.expect.that_collection(output_basenames).not_contains(
        "_bazel_site_init.py",
    )
    env.expect.that_collection(output_basenames).not_contains("bazel.pth")
    env.expect.that_collection(output_basenames).not_contains("pyvenv.cfg")

    info_file = og.test_full_replacement.to_list()[0]
    info_content = t.action_generating(info_file.short_path).content()
    info_content.contains('"has_app_runfiles":true')

_tests.append(_test_full_replacement_linux)

def _test_build_zip_bails_out(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["backend_e2e_test.py"],
        main = "backend_e2e_test.py",
        deps = ["//tests/executable_backend:top_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _CUSTOM_LAUNCHER_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: True,
        } | maybe_builtin_build_python_zip("true"),
        impl = _test_build_zip_bails_out_impl,
    )

def _test_build_zip_bails_out_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_backend_plan")).equals(False)
    env.expect.that_bool(hasattr(og, "python_zip_file")).equals(True)

    venv_symlink_names = [
        s.path.split("/")[-1]
        for s in target[PyExecutableInfo].venv_runfiles.root_symlinks.to_list()
    ]
    env.expect.that_collection(venv_symlink_names).contains("fake_mod.py")

    site_init_files = [
        f
        for f in target[PyExecutableInfo].venv_runfiles.files.to_list()
        if f.basename == "_bazel_site_init.py"
    ]
    env.expect.that_int(len(site_init_files)).equals(1)
    site_imports_str = t.action_generating(
        site_init_files[0].short_path,
    ).actual.substitutions["%imports%"]
    env.expect.that_str(site_imports_str).contains("fake_pkg_site_packages")

    default_exts = [f.extension for f in target[DefaultInfo].files.to_list()]
    env.expect.that_collection(default_exts).contains("zip")

_tests.append(_test_build_zip_bails_out)

def _test_legacy_runtime_custom_imports(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["fallback_e2e_test.py"],
        main = "fallback_e2e_test.py",
        deps = ["//tests/executable_backend:mid_lib"],
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _LEGACY_PY_RUNTIME_TC,
                _LEGACY_CUSTOM_IMPORTS_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_legacy_runtime_custom_imports_impl,
    )

def _test_legacy_runtime_custom_imports_impl(env, target):
    t = env.expect.that_target(target)
    env.expect.that_bool(
        target[PyExecutableInfo].stage2_bootstrap == None,
    ).equals(True)

    exe = target[DefaultInfo].files_to_run.executable
    exe_subs = t.action_generating(exe.short_path).actual.substitutions
    env.expect.that_str(exe_subs["%imports%"]).equals(
        "custom_legacy_import_root",
    )

    temp_path = exe.short_path + ".temp"
    temp_subs = t.action_generating(temp_path).actual.substitutions
    env.expect.that_str(temp_subs["%imports%"]).equals(
        "custom_legacy_import_root",
    )

_tests.append(_test_legacy_runtime_custom_imports)

def _test_gated_py_binary_tool(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["gated_tool_e2e_test.py"],
        main = "gated_tool_e2e_test.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _GATED_PY_BINARY_TOOL_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_gated_py_binary_tool_impl,
    )

def _test_gated_py_binary_tool_impl(env, target):
    t = env.expect.that_target(target)
    og = target[OutputGroupInfo]
    env.expect.that_bool(hasattr(og, "test_gated_marker")).equals(True)
    marker = og.test_gated_marker.to_list()[0]
    t.action_generating(marker.short_path).mnemonic().equals(
        "TestGatedPyBinaryTool",
    )

_tests.append(_test_gated_py_binary_tool)

def _test_zipapp_full_replacement_fails_clearly(name):
    rt_util.helper_target(
        py_binary,
        name = name + "_bin",
        srcs = ["full_replacement_e2e_test.py"],
        main = "full_replacement_e2e_test.py",
        deps = ["//tests/executable_backend:top_lib"],
    )
    rt_util.helper_target(
        py_zipapp_binary,
        name = name + "_subject",
        binary = name + "_bin",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        expect_failure = True,
        config_settings = _LINUX_CONFIG | {
            "//command_line_option:extra_toolchains": [
                _FULL_REPLACEMENT_TC,
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = _test_zipapp_full_replacement_fails_clearly_impl,
    )

def _test_zipapp_full_replacement_fails_clearly_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*test_zipapp_full_replacement_fails_clearly_subject*" +
            "test_zipapp_full_replacement_fails_clearly_bin*" +
            "binary provides no stage2_bootstrap*",
        ),
    )

_tests.append(_test_zipapp_full_replacement_fails_clearly)

def _make_error_analysis_test(
        name,
        *,
        toolchain_label,
        impl,
        platform_config = _LINUX_CONFIG):
    rt_util.helper_target(
        py_binary,
        name = name + "_subject",
        srcs = ["fallback_e2e_test.py"],
        main = "fallback_e2e_test.py",
    )
    analysis_test(
        name = name,
        target = name + "_subject",
        expect_failure = True,
        config_settings = platform_config | {
            "//command_line_option:extra_toolchains": [
                str(Label(toolchain_label)),
                CC_TOOLCHAIN,
            ],
            labels.BUILD_PYTHON_ZIP: False,
        } | maybe_builtin_build_python_zip("false"),
        impl = impl,
    )

def _test_fail_return_none(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_return_none_toolchain",
        impl = _test_fail_return_none_impl,
    )

def _test_fail_return_none_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*must return PyExecutableBackendResult(...), got NoneType*",
        ),
    )

_tests.append(_test_fail_return_none)

def _test_fail_bad_result_type(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_bad_result_type_toolchain",
        impl = _test_fail_bad_result_type_impl,
    )

def _test_fail_bad_result_type_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*must return PyExecutableBackendResult(...), got string*",
        ),
    )

_tests.append(_test_fail_bad_result_type)

def _test_fail_lookalike_result_struct(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_lookalike_result_struct_toolchain",
        impl = _test_fail_lookalike_result_struct_impl,
    )

def _test_fail_lookalike_result_struct_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*must return PyExecutableBackendResult(...), got struct*",
        ),
    )

_tests.append(_test_fail_lookalike_result_struct)

def _test_fail_unknown_result_field(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_unknown_result_field_toolchain",
        impl = _test_fail_unknown_result_field_impl,
    )

def _test_fail_unknown_result_field_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches("*unexpected keyword argument*extra_runfile*"),
    )

_tests.append(_test_fail_unknown_result_field)

def _test_fail_bad_extra_default_outputs(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_bad_extra_default_outputs_toolchain",
        impl = _test_fail_bad_extra_default_outputs_impl,
    )

def _test_fail_bad_extra_default_outputs_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*extra_default_outputs must be a depset or None, got list*",
        ),
    )

_tests.append(_test_fail_bad_extra_default_outputs)

def _test_fail_reserved_output_group(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_reserved_output_group_toolchain",
        impl = _test_fail_reserved_output_group_impl,
    )

def _test_fail_reserved_output_group_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*cannot override reserved output group*compilation_outputs*",
        ),
    )

_tests.append(_test_fail_reserved_output_group)

def _test_fail_default_launcher_none_venv(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_default_launcher_none_venv_toolchain",
        impl = _test_fail_default_launcher_none_venv_impl,
    )

def _test_fail_default_launcher_none_venv_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*create_default_launcher requires venv from " +
            "executable_backends.create_default_venv()*",
        ),
    )

_tests.append(_test_fail_default_launcher_none_venv)

def _test_fail_missing_toolchain_field(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_missing_toolchain_field_toolchain",
        impl = _test_fail_missing_toolchain_field_impl,
    )

def _test_fail_missing_toolchain_field_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*must provide ToolchainInfo(executable_backend = ...)*",
        ),
    )

_tests.append(_test_fail_missing_toolchain_field)

def _test_fail_launcher_venv_mismatch(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_launcher_venv_mismatch_toolchain",
        impl = _test_fail_launcher_venv_mismatch_impl,
    )

def _test_fail_launcher_venv_mismatch_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*PyExecutableBackendResult.venv must match the venv passed to " +
            "executable_backends.create_default_launcher()*",
        ),
    )

_tests.append(_test_fail_launcher_venv_mismatch)

def _test_fail_double_create_venv(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_double_create_venv_toolchain",
        impl = _test_fail_double_create_venv_impl,
    )

def _test_fail_double_create_venv_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*executable_backends.create_default_venv() may only be called once*",
        ),
    )

_tests.append(_test_fail_double_create_venv)

def _test_fail_double_create_launcher(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_double_create_launcher_toolchain",
        impl = _test_fail_double_create_launcher_impl,
    )

def _test_fail_double_create_launcher_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*executable_backends.create_default_launcher() may only be " +
            "called once*",
        ),
    )

_tests.append(_test_fail_double_create_launcher)

def _test_fail_dropped_created_venv(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_dropped_created_venv_toolchain",
        impl = _test_fail_dropped_created_venv_impl,
    )

def _test_fail_dropped_created_venv_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*create_executable called create_default_venv() but returned " +
            "PyExecutableBackendResult with venv = None*",
        ),
    )

_tests.append(_test_fail_dropped_created_venv)

def _test_fail_dropped_created_launcher(name):
    _make_error_analysis_test(
        name,
        toolchain_label = "//tests/executable_backend:error_dropped_created_launcher_toolchain",
        impl = _test_fail_dropped_created_launcher_impl,
    )

def _test_fail_dropped_created_launcher_impl(env, target):
    env.expect.that_target(target).failures().contains_predicate(
        matching.str_matches(
            "*create_executable called create_default_launcher() but returned " +
            "PyExecutableBackendResult with launcher = None*",
        ),
    )

_tests.append(_test_fail_dropped_created_launcher)

def executable_backend_test_suite(name):
    test_suite(
        name = name,
        tests = _tests,
    )
