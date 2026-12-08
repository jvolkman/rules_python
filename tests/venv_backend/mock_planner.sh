#!/usr/bin/env bash
set -euo pipefail

# Expand @paramfile arguments (multiline format).
args=()
for arg in "$@"; do
  if [[ "$arg" == @* ]]; then
    while IFS= read -r line; do
      if [[ -n "$line" ]]; then
        args+=("$line")
      fi
    done < "${arg#@}"
  else
    args+=("$arg")
  fi
done

site_packages_rel=""
venv_runfiles_root=""
plan_output=""
from_plan=""
tar_output=""
entries=()

i=0
while [[ $i -lt ${#args[@]} ]]; do
  arg="${args[$i]}"
  case "$arg" in
    --site-packages-rel)
      i=$((i + 1))
      site_packages_rel="${args[$i]}"
      ;;
    --venv-runfiles-root)
      i=$((i + 1))
      venv_runfiles_root="${args[$i]}"
      ;;
    --plan-output)
      i=$((i + 1))
      plan_output="${args[$i]}"
      ;;
    --from-plan)
      i=$((i + 1))
      from_plan="${args[$i]}"
      ;;
    --tar-output)
      i=$((i + 1))
      tar_output="${args[$i]}"
      ;;
    --entry=*)
      entries+=("${arg#--entry=}")
      ;;
    *)
      echo "mock_planner: unexpected arg: $arg" >&2
      exit 2
      ;;
  esac
  i=$((i + 1))
done

if [[ -n "$plan_output" ]]; then
  {
    for entry in "${entries[@]}"; do
      IFS='|' read -r rf_root pkg ver manifest_path <<< "$entry"
      while IFS= read -r rel_path; do
        if [[ -n "$rel_path" ]]; then
          printf '%s/%s|%s/%s\n' \
            "$site_packages_rel" "$rel_path" "$rf_root" "$rel_path"
        fi
      done < "$manifest_path"
    done
  } | LC_ALL=C sort > "$plan_output"
  exit 0
fi

if [[ -n "$tar_output" ]]; then
  {
    printf 'venv_runfiles_root=%s\n' "$venv_runfiles_root"
    cat "$from_plan"
  } > "$tar_output"
  exit 0
fi

echo "mock_planner: expected --plan-output or --tar-output" >&2
exit 2
