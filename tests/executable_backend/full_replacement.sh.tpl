#!/bin/sh
set -eu
if [ -n "${RUNFILES_DIR:-}" ]; then
  RF="$RUNFILES_DIR"
elif [ -d "$0.runfiles" ]; then
  RF="$0.runfiles"
else
  RF="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
fi
export TEST_FULL_REPLACEMENT=1
export PYTHONPATH="$RF/%workspace_name%${PYTHONPATH:+:$PYTHONPATH}"
exec %py_cmd% "$RF/%main_rf%" ${1+"$@"}
