#!/usr/bin/env bash
set -euo pipefail

plan_path="$1"
venv_root="$2"
runfiles_root="$3"
py_base="$4"
shift 4
if [[ "${1:-}" == "--" ]]; then
  shift
fi

export MOCK_PRE_EXEC_RAN=1
export MOCK_PRE_EXEC_PLAN="$plan_path"

if [[ -z "$plan_path" ]]; then
  exec "$venv_root/bin/$py_base" "$@"
fi

tmp_venv="$(mktemp -d)"
trap 'rm -rf "$tmp_venv"' EXIT

py_real="$(readlink -f "$venv_root/bin/$py_base")"
mkdir -p "$tmp_venv/bin"
ln -s "$py_real" "$tmp_venv/bin/$py_base"
if [[ -f "$venv_root/pyvenv.cfg" ]]; then
  cp "$venv_root/pyvenv.cfg" "$tmp_venv/pyvenv.cfg"
fi

# Link existing site-packages bootstrap files (bazel.pth, _bazel_site_init.py)
# into the private temp venv, then apply the planned symlinks.
for sp in "$venv_root"/lib/python*/site-packages; do
  if [[ -d "$sp" ]]; then
    rel_sp="${sp#"$venv_root/"}"
    mkdir -p "$tmp_venv/$rel_sp"
    for f in "$sp"/*; do
      if [[ -e "$f" ]]; then
        ln -s "$f" "$tmp_venv/$rel_sp/$(basename "$f")"
      fi
    done
  fi
done

while IFS='|' read -r venv_rel rf_src; do
  if [[ -z "$venv_rel" ]]; then
    continue
  fi
  dest="$tmp_venv/$venv_rel"
  mkdir -p "$(dirname "$dest")"
  ln -sf "$runfiles_root/$rf_src" "$dest"
done < "$plan_path"

"$tmp_venv/bin/$py_base" "$@"
