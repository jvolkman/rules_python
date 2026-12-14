"""Assembles a merged site-packages TreeArtifact for PEX or shiv packaging."""

import json
import os
import pathlib
import shutil
import stat
import sys

_ZIP_EPOCH = 315532800  # 1980-01-01 00:00:00 UTC


def _norm_rel(path: str) -> str:
    parts = [p for p in path.replace("\\", "/").split("/") if p and p != "."]
    if any(p == ".." for p in parts):
        raise SystemExit(f"assemble_site: refusing escaping path: {path!r}")
    return "/".join(parts)


def _copy_file(src: pathlib.Path, dest: pathlib.Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)
    st = src.stat()
    mode = 0o755 if (st.st_mode & stat.S_IXUSR) else 0o644
    os.chmod(dest, mode)
    os.utime(dest, (_ZIP_EPOCH, _ZIP_EPOCH))


def _place_file(
    placed: dict[str, tuple[pathlib.Path, str]],
    out_dir: pathlib.Path,
    dest_rel: str,
    src: pathlib.Path,
    origin: str,
) -> None:
    rel = _norm_rel(dest_rel)
    if not rel:
        raise SystemExit(f"assemble_site: empty destination path from {origin}")
    resolved = src.resolve()
    if rel in placed:
        prev_src, prev_origin = placed[rel]
        if prev_src == resolved:
            return
        raise SystemExit(
            f"assemble_site: file collision at {rel!r}:\n"
            f"  first:  {prev_src} ({prev_origin})\n"
            f"  second: {resolved} ({origin})"
        )
    placed[rel] = (resolved, origin)
    _copy_file(src, out_dir / rel)


def _place_dir(
    placed: dict[str, tuple[pathlib.Path, str]],
    out_dir: pathlib.Path,
    dest_prefix: str,
    src_dir: pathlib.Path,
    origin: str,
) -> None:
    for root, dirs, files in os.walk(src_dir):
        dirs.sort()
        files.sort()
        root_path = pathlib.Path(root)
        rel_dir = root_path.relative_to(src_dir)
        for fname in files:
            src_file = root_path / fname
            sub = str(rel_dir / fname) if str(rel_dir) != "." else fname
            dest_rel = f"{dest_prefix}/{sub}" if dest_prefix else sub
            _place_file(placed, out_dir, dest_rel, src_file, origin)


def _process_venv_entries(
    entries: list[dict],
    placed: dict[str, tuple[pathlib.Path, str]],
    out_dir: pathlib.Path,
    claimed_rf: set[str],
) -> None:
    sorted_entries = sorted(
        entries,
        key=lambda e: (e["venv_path"], e.get("link_to_path") or ""),
    )
    for entry in sorted_entries:
        venv_path = _norm_rel(entry["venv_path"])
        link_to_file = entry.get("link_to_file")
        link_to_path = entry.get("link_to_path")
        files = sorted(
            entry.get("files", []),
            key=lambda f: (f["rf_path"], f["exec_path"]),
        )
        origin = f"venv_symlink:{venv_path}"

        if link_to_file is not None:
            src = pathlib.Path(link_to_file["exec_path"])
            claimed_rf.add(link_to_file["rf_path"])
            if link_to_file["is_dir"] or src.is_dir():
                _place_dir(placed, out_dir, venv_path, src, origin)
            else:
                _place_file(placed, out_dir, venv_path, src, origin)
            continue

        if link_to_path is None:
            continue

        prefix = link_to_path.rstrip("/")
        prefix_slash = prefix + "/"
        matched_any = False
        for f in files:
            rf = f["rf_path"]
            src = pathlib.Path(f["exec_path"])
            if f["is_dir"] or src.is_dir():
                rf_slash = rf.rstrip("/") + "/"
                if prefix == rf.rstrip("/"):
                    claimed_rf.add(rf)
                    _place_dir(placed, out_dir, venv_path, src, origin)
                    matched_any = True
                elif prefix.startswith(rf_slash):
                    sub = prefix[len(rf_slash) :]
                    target = src / sub
                    if not target.exists():
                        raise SystemExit(
                            f"assemble_site: {target} not found for "
                            f"venv_symlink {venv_path!r}"
                        )
                    claimed_rf.add(prefix)
                    if target.is_dir():
                        _place_dir(placed, out_dir, venv_path, target, origin)
                    else:
                        _place_file(placed, out_dir, venv_path, target, origin)
                    matched_any = True
            else:
                if rf == prefix:
                    claimed_rf.add(rf)
                    _place_file(placed, out_dir, venv_path, src, origin)
                    matched_any = True
                elif rf.startswith(prefix_slash):
                    rel = rf[len(prefix_slash) :]
                    claimed_rf.add(rf)
                    dest_rel = f"{venv_path}/{rel}" if venv_path else rel
                    _place_file(placed, out_dir, dest_rel, src, origin)
                    matched_any = True

        if not matched_any:
            raise SystemExit(
                f"assemble_site: no backing files matched venv_symlink "
                f"{venv_path!r} -> {link_to_path!r}"
            )


def _is_claimed(rf: str, claimed_rf: set[str]) -> bool:
    if rf in claimed_rf:
        return True
    parts = rf.split("/")
    for i in range(1, len(parts)):
        if "/".join(parts[:i]) in claimed_rf:
            return True
    return False


def _place_entry_under_root(
    f: dict,
    root: str,
    placed: dict[str, tuple[pathlib.Path, str]],
    out_dir: pathlib.Path,
    origin: str,
) -> bool:
    rf = f["rf_path"]
    root_slash = root.rstrip("/") + "/"
    if not rf.startswith(root_slash):
        return False
    dest_rel = rf[len(root_slash) :]
    src = pathlib.Path(f["exec_path"])
    if f["is_dir"] or src.is_dir():
        _place_dir(placed, out_dir, dest_rel, src, origin)
    else:
        _place_file(placed, out_dir, dest_rel, src, origin)
    return True


def _write_shiv_entry(
    out_dir: pathlib.Path,
    placed: dict[str, tuple[pathlib.Path, str]],
    shiv_entry: dict,
) -> None:
    entry_name = "_bazel_shiv_entry.py"
    if entry_name in placed:
        prev_src, prev_origin = placed[entry_name]
        raise SystemExit(
            f"assemble_site: reserved shiv entry {entry_name!r} collides "
            f"with {prev_src} ({prev_origin})"
        )
    mode = shiv_entry["mode"]
    target = shiv_entry["target"]
    if mode == "module":
        body = (
            "import runpy\n\n\n"
            "def main():\n"
            f"    runpy.run_module({target!r}, run_name='__main__', alter_sys=True)\n"
        )
    elif mode == "script":
        body = (
            "import os\n"
            "import runpy\n\n\n"
            "def main():\n"
            "    root = os.path.dirname(os.path.abspath(__file__))\n"
            f"    runpy.run_path(os.path.join(root, {target!r}), run_name='__main__')\n"
        )
    else:
        raise SystemExit(f"assemble_site: unknown shiv_entry mode {mode!r}")

    dest = out_dir / entry_name
    dest.write_text(body, encoding="utf-8")
    os.chmod(dest, 0o644)
    os.utime(dest, (_ZIP_EPOCH, _ZIP_EPOCH))


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(f"usage: {sys.argv[0]} <manifest.json> <out_dir>")

    manifest_path = pathlib.Path(sys.argv[1])
    out_dir = pathlib.Path(sys.argv[2])
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))

    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    placed: dict[str, tuple[pathlib.Path, str]] = {}
    claimed_rf: set[str] = set()

    # 1. Third-party / venv_symlinks entries (kind == "lib").
    _process_venv_entries(
        manifest.get("venv_entries", []),
        placed,
        out_dir,
        claimed_rf,
    )

    import_roots = sorted(set(manifest.get("import_roots", [])))
    workspace_name = manifest["workspace_name"]

    # 2. Runfiles under explicit `imports` roots (e.g. non-venv pip or custom imports).
    import_runfiles = sorted(
        manifest.get("import_runfiles", []),
        key=lambda f: (f["rf_path"], f["exec_path"]),
    )
    for root in import_roots:
        for f in import_runfiles:
            if _is_claimed(f["rf_path"], claimed_rf):
                continue
            _place_entry_under_root(
                f,
                root,
                placed,
                out_dir,
                f"import_root:{root}",
            )

    # 3. First-party Python sources under the workspace root (and any matching import roots).
    source_files = sorted(
        manifest.get("source_files", []),
        key=lambda f: (f["rf_path"], f["exec_path"]),
    )
    for f in source_files:
        if _is_claimed(f["rf_path"], claimed_rf):
            continue
        _place_entry_under_root(
            f,
            workspace_name,
            placed,
            out_dir,
            f"source:{workspace_name}",
        )
        for root in import_roots:
            _place_entry_under_root(
                f,
                root,
                placed,
                out_dir,
                f"source_import:{root}",
            )

    # 4. Optional shiv entry-point shim.
    shiv_entry = manifest.get("shiv_entry")
    if shiv_entry is not None:
        _write_shiv_entry(out_dir, placed, shiv_entry)


if __name__ == "__main__":
    main()
