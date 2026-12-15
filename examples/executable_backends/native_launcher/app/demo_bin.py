"""Sample binary emitting runtime introspection JSON."""

import json
import os
import sys

from app import greeter


def main() -> int:
    proc_exe = None
    if os.path.exists("/proc/self/exe"):
        proc_exe = os.path.realpath("/proc/self/exe")

    payload = {
        "additional_args_env": os.environ.get(
            "RULES_PYTHON_ADDITIONAL_INTERPRETER_ARGS"
        ),
        "argv": sys.argv[1:],
        "debug": __debug__,
        "dont_write_bytecode": sys.dont_write_bytecode,
        "greeter": greeter.package_info(),
        "pid": os.getpid(),
        "ppid": os.getppid(),
        "proc_exe": proc_exe,
        "python_safe_path": os.environ.get("PYTHONSAFEPATH"),
        "runfiles_dir": os.environ.get("RUNFILES_DIR"),
        "sys_base_prefix": sys.base_prefix,
        "sys_executable": sys.executable,
        "sys_prefix": sys.prefix,
        "testing_runfiles_root": os.environ.get("RULES_PYTHON_TESTING_RUNFILES_ROOT"),
    }
    print(json.dumps(payload))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
