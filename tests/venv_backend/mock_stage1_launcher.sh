#!/usr/bin/env bash
set -euo pipefail

# Read launch_info either from embedded env var (launcher_maker mode) or
# sibling <argv0>.launch_info (symlink mode).
if [[ -n "${MOCK_EMBEDDED_LAUNCH_INFO:-}" ]]; then
  launch_info_data="$MOCK_EMBEDDED_LAUNCH_INFO"
else
  launch_info_file="${0}.launch_info"
  if [[ ! -f "$launch_info_file" ]]; then
    echo "mock_stage1_launcher: missing $launch_info_file" >&2
    exit 1
  fi
  launch_info_data="$(cat "$launch_info_file")"
fi

stage2_bootstrap=""
python_binary=""
venv_root=""
venv_rel_site_packages=""
venv_plan=""
interpreter_args=()

while IFS= read -r line; do
  case "$line" in
    stage2_bootstrap=*) stage2_bootstrap="${line#stage2_bootstrap=}" ;;
    python_binary=*) python_binary="${line#python_binary=}" ;;
    venv_root=*) venv_root="${line#venv_root=}" ;;
    venv_rel_site_packages=*)
      venv_rel_site_packages="${line#venv_rel_site_packages=}"
      ;;
    venv_plan=*) venv_plan="${line#venv_plan=}" ;;
    interpreter_arg=*) interpreter_args+=("${line#interpreter_arg=}") ;;
  esac
done <<< "$launch_info_data"

if [[ -z "${RUNFILES_DIR:-}" || ! -d "${RUNFILES_DIR:-}" ]]; then
  if [[ -d "${0}.runfiles" ]]; then
    RUNFILES_DIR="${0}.runfiles"
  elif [[ -n "${TEST_SRCDIR:-}" && -d "$TEST_SRCDIR" ]]; then
    RUNFILES_DIR="$TEST_SRCDIR"
  else
    echo "mock_stage1_launcher: unable to locate RUNFILES_DIR" >&2
    exit 1
  fi
fi
export RUNFILES_DIR
if [[ -z "${PYTHONSAFEPATH+x}" ]]; then
  export PYTHONSAFEPATH=1
fi
export MOCK_STAGE1_RAN=1

if [[ -n "$venv_plan" ]]; then
  tmp_venv="$(mktemp -d)"
  trap 'rm -rf "$tmp_venv"' EXIT
  py_base="$(basename "$python_binary")"
  py_real="$(readlink -f "$RUNFILES_DIR/$python_binary")"
  mkdir -p "$tmp_venv/bin" "$tmp_venv/$venv_rel_site_packages"
  ln -s "$py_real" "$tmp_venv/bin/$py_base"
  if [[ -f "$RUNFILES_DIR/$venv_root/pyvenv.cfg" ]]; then
    cp "$RUNFILES_DIR/$venv_root/pyvenv.cfg" "$tmp_venv/pyvenv.cfg"
  fi
  for f in "$RUNFILES_DIR/$venv_root/$venv_rel_site_packages"/*; do
    if [[ -e "$f" ]]; then
      ln -s "$f" "$tmp_venv/$venv_rel_site_packages/$(basename "$f")"
    fi
  done
  while IFS='|' read -r venv_rel rf_src; do
    if [[ -z "$venv_rel" ]]; then
      continue
    fi
    dest="$tmp_venv/$venv_rel"
    mkdir -p "$(dirname "$dest")"
    ln -sf "$RUNFILES_DIR/$rf_src" "$dest"
  done < "$RUNFILES_DIR/$venv_plan"

  "$tmp_venv/bin/$py_base" \
    "${interpreter_args[@]}" \
    "$RUNFILES_DIR/$stage2_bootstrap" \
    "$@"
  exit $?
fi

exec "$RUNFILES_DIR/$python_binary" \
  "${interpreter_args[@]}" \
  "$RUNFILES_DIR/$stage2_bootstrap" \
  "$@"
