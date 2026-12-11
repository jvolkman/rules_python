#!/bin/sh
set -eu
if [ -n "${RUNFILES_DIR:-}" ]; then
  RF="$RUNFILES_DIR"
elif [ -d "$0.runfiles" ]; then
  RF="$0.runfiles"
else
  RF="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
fi
export TEST_BACKEND_ACTIVE=1
export TEST_BACKEND_PLAN="$RF/%plan_rf%"
exec %py_cmd% "$RF/%stage2_rf%" ${1+"$@"}
