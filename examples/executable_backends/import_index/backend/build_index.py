"""Build a deterministic module-name -> runfiles-path JSON import index."""

import json
import pathlib
import sys

_SUFFIXES = (".py", ".pyc")


def _add_file(
    *,
    rel_parts: tuple[str, ...],
    rf_path: str,
    modules: dict[str, list[str]],
    namespaces: dict[str, list[str]],
) -> None:
    if not rel_parts or any(p == "__pycache__" for p in rel_parts):
        return
    filename = rel_parts[-1]
    if not filename.endswith(_SUFFIXES):
        return
    stem = filename.rsplit(".", 1)[0]
    if not stem.isidentifier():
        return
    pkg_parts = rel_parts[:-1]
    if any(not p.isidentifier() for p in pkg_parts):
        return

    # Record parent directories as namespace candidates (regular packages with
    # __init__.py will take precedence below).
    rf_parent = rf_path.rsplit("/", len(rel_parts))[0]
    for depth in range(1, len(pkg_parts) + 1):
        ns_name = ".".join(pkg_parts[:depth])
        ns_dir = "/".join((rf_parent, *pkg_parts[:depth]))
        dirs = namespaces.setdefault(ns_name, [])
        if ns_dir not in dirs:
            dirs.append(ns_dir)

    if stem == "__init__":
        if not pkg_parts:
            return
        mod_name = ".".join(pkg_parts)
        pkg_dir = rf_path.rsplit("/", 1)[0]
        # First import root wins, matching sys.path precedence.
        modules.setdefault(mod_name, [rf_path, pkg_dir])
    else:
        mod_name = ".".join((*pkg_parts, stem))
        modules.setdefault(mod_name, [rf_path])


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        raise SystemExit("usage: build_index.py <manifest.json> <out.json>")

    manifest = json.loads(pathlib.Path(argv[1]).read_text(encoding="utf-8"))
    import_roots: list[str] = manifest["import_roots"]
    files: list[dict[str, object]] = manifest["files"]

    # Map each import root prefix -> list of (rel_parts, rf_path) in root order.
    root_prefixes = [r.rstrip("/") + "/" for r in import_roots]
    per_root: list[list[tuple[tuple[str, ...], str]]] = [[] for _ in root_prefixes]

    for entry in files:
        rf_path = str(entry["rf_path"])
        exec_path = str(entry["exec_path"])
        is_dir = bool(entry["is_dir"])

        for idx, prefix in enumerate(root_prefixes):
            if is_dir:
                dir_rf = rf_path.rstrip("/")
                root_clean = prefix.rstrip("/")
                if dir_rf == root_clean or dir_rf.startswith(prefix):
                    base_parts = (
                        ()
                        if dir_rf == root_clean
                        else tuple(dir_rf[len(prefix) :].split("/"))
                    )
                    root_fs = pathlib.Path(exec_path)
                    for child in sorted(root_fs.rglob("*")):
                        if child.is_file():
                            sub_parts = child.relative_to(root_fs).parts
                            child_rf = "/".join((dir_rf, *sub_parts))
                            per_root[idx].append((base_parts + sub_parts, child_rf))
            elif rf_path.startswith(prefix):
                rel_parts = tuple(rf_path[len(prefix) :].split("/"))
                per_root[idx].append((rel_parts, rf_path))

    modules: dict[str, list[str]] = {}
    namespaces: dict[str, list[str]] = {}
    for entries in per_root:
        for rel_parts, rf_path in sorted(entries):
            _add_file(
                rel_parts=rel_parts,
                rf_path=rf_path,
                modules=modules,
                namespaces=namespaces,
            )

    # Drop namespace entries that turned out to be regular packages.
    for pkg in modules:
        namespaces.pop(pkg, None)

    index = {
        "modules": dict(sorted(modules.items())),
        "namespaces": dict(sorted(namespaces.items())),
    }
    pathlib.Path(argv[2]).write_text(
        json.dumps(index, sort_keys=True, separators=(",", ":")),
        encoding="utf-8",
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
