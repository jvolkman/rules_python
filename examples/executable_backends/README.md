# Executable Backend Examples

Each subdirectory below is a standalone Bzlmod module built on the experimental
`PyExecutableBackendInfo`, `executable_backends`, and `PyInfo.extensions`
APIs with zero changes to `rules_python`.

| Example | Mode | Uses `PyInfo.extensions`? | What it demonstrates |
|---|---|---|---|
| [`wheel_install`](wheel_install/README.md) | Custom venv + default launcher | Yes | Minimal (~100 lines) plugin installing raw downloaded or action-built `.whl` files straight into one `site-packages` tree. |
| [`dir_wheel`](dir_wheel/README.md) | Custom venv + default launcher | Yes | Merging per-wheel opaque directory outputs (`declare_directory`) into one `site-packages` tree, fixing split packages that share `__init__.py`. |
| [`import_index`](import_index/README.md) | Custom venv + default launcher | No | Precomputing a build-time JSON module index + `sys.meta_path` finder for stock `py_library(imports = [...])` targets, stripping extra `sys.path` entries. |
| [`packager`](packager/README.md) | Add-on (primary) & full replacement | No | Building reproducible PEX and shiv archives using `cfg = "exec"` `py_binary` tools behind `target_settings = ["@rules_python//python/config_settings:is_target_config"]`. |
| [`native_launcher`](native_launcher/README.md) | Custom stage-1 + default venv | No | Replacing the POSIX stage-1 bootstrap script with a compiled C11 binary (including Linux private `tmpfs` venv recreation). |

## Running an example

Each example has its own `MODULE.bazel` and `README.md`:

```bash
cd examples/executable_backends/<example>
bazel test //...
bazel run //app:demo   # or see the example README for specific targets
```
