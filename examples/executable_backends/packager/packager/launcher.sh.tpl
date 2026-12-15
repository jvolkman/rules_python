#!/bin/sh
set -eu

RF=""
if [ -d "$0.runfiles" ] && [ -e "$0.runfiles/%artifact_rf%" ]; then
    RF="$0.runfiles"
elif [ -n "${RUNFILES_DIR:-}" ] && [ -e "$RUNFILES_DIR/%artifact_rf%" ]; then
    RF="$RUNFILES_DIR"
elif [ -n "${TEST_SRCDIR:-}" ] && [ -e "$TEST_SRCDIR/%artifact_rf%" ]; then
    RF="$TEST_SRCDIR"
else
    dir="$(cd "$(dirname "$0")" && pwd)"
    while [ "$dir" != "/" ]; do
        if [ -e "$dir/%artifact_rf%" ]; then
            RF="$dir"
            break
        fi
        dir="$(dirname "$dir")"
    done
fi

if [ -z "$RF" ]; then
    echo "packager launcher: unable to locate runfiles directory for %artifact_rf%" >&2
    exit 1
fi

if [ "%interpreter_is_runfile%" = "1" ]; then
    PYTHON_BIN="$RF/%interpreter_path%"
else
    PYTHON_BIN="%interpreter_path%"
fi

CACHE_BASE="${TEST_TMPDIR:-${TMPDIR:-/tmp}}"
if [ -z "${PEX_ROOT:-}" ]; then
    export PEX_ROOT="$CACHE_BASE/bazel_pex_root"
fi
if [ -z "${SHIV_ROOT:-}" ]; then
    export SHIV_ROOT="$CACHE_BASE/bazel_shiv_root"
fi
if [ "%packager%" = "pex" ] && [ -z "${PEX_PYTHON:-}" ]; then
    export PEX_PYTHON="$PYTHON_BIN"
fi

exec "$PYTHON_BIN"%interpreter_args% "$RF/%artifact_rf%" "$@"
