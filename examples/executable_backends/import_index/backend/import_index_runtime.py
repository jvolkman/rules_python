"""Runtime sys.meta_path finder backed by _bazel_import_index.json."""

import json
import os
import pathlib
import sys
from importlib.machinery import ModuleSpec, PathFinder, SourceFileLoader


class IndexFinder:
    """O(1) MetaPathFinder resolving indexed Bazel runfiles modules."""

    def __init__(
        self,
        runfiles_dir: str,
        modules: dict[str, list[str]],
        namespaces: dict[str, list[str]],
    ) -> None:
        self._runfiles_dir = runfiles_dir
        self._modules = modules
        self._namespaces = namespaces
        self.hits = 0

    def find_spec(self, fullname: str, path=None, target=None):
        del path, target
        entry = self._modules.get(fullname)
        if entry is not None:
            self.hits += 1
            file_path = os.path.join(self._runfiles_dir, entry[0])
            is_pkg = len(entry) == 2
            loader = SourceFileLoader(fullname, file_path)
            spec = ModuleSpec(
                fullname,
                loader,
                origin=file_path,
                is_package=is_pkg,
            )
            if is_pkg:
                spec.submodule_search_locations = [
                    os.path.join(self._runfiles_dir, entry[1])
                ]
            return spec

        ns_dirs = self._namespaces.get(fullname)
        if ns_dirs is not None:
            self.hits += 1
            spec = ModuleSpec(fullname, loader=None, is_package=True)
            spec.submodule_search_locations = [
                os.path.join(self._runfiles_dir, d) for d in ns_dirs
            ]
            return spec

        return None


def _find_runfiles_dir() -> str | None:
    rf = os.environ.get("RUNFILES_DIR")
    if rf and os.path.isdir(rf):
        return rf
    # Walk up from <runfiles>/<repo>/.../<target>.venv/lib/pythonX.Y/site-packages
    here = pathlib.Path(__file__).parent
    for parent in here.parents:
        if parent.name.endswith(".runfiles"):
            return str(parent)
    return None


def install() -> IndexFinder | None:
    """Install IndexFinder on sys.meta_path if not already present."""
    for finder in sys.meta_path:
        if isinstance(finder, IndexFinder):
            return finder

    index_path = pathlib.Path(__file__).parent / "_bazel_import_index.json"
    runfiles_dir = _find_runfiles_dir()
    if not index_path.is_file() or not runfiles_dir:
        return None

    data = json.loads(index_path.read_text(encoding="utf-8"))
    finder = IndexFinder(
        runfiles_dir=runfiles_dir,
        modules=data.get("modules", {}),
        namespaces=data.get("namespaces", {}),
    )
    # Place right before PathFinder so builtins/frozen modules keep precedence
    # while indexed runfiles modules resolve in O(1).
    try:
        idx = sys.meta_path.index(PathFinder)
    except ValueError:
        sys.meta_path.append(finder)
    else:
        sys.meta_path.insert(idx, finder)
    return finder
