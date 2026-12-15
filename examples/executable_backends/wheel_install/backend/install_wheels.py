"""Extract .whl archives into a single site-packages directory."""

import pathlib
import sys
import zipfile

_RESERVED = frozenset({"_bazel_site_init.py", "bazel.pth", "pyvenv.cfg"})


def _install_wheel(whl_path: pathlib.Path, out_dir: pathlib.Path) -> None:
    out_resolved = out_dir.resolve()
    with zipfile.ZipFile(whl_path) as zf:
        for info in zf.infolist():
            if info.is_dir():
                continue
            rel = pathlib.PurePosixPath(info.filename)
            if rel.is_absolute() or ".." in rel.parts or not rel.parts:
                raise ValueError(f"Unsafe path {info.filename!r} in {whl_path}")
            if len(rel.parts) == 1 and rel.parts[0] in _RESERVED:
                raise ValueError(f"Reserved venv file {info.filename!r} in {whl_path}")
            dest = (out_dir / pathlib.Path(*rel.parts)).resolve()
            dest.relative_to(out_resolved)
            data = zf.read(info)
            if dest.exists():
                if dest.read_bytes() != data:
                    raise ValueError(
                        f"Conflicting file {info.filename!r} from {whl_path}"
                    )
                continue
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        raise SystemExit("usage: install_wheels.py <out_dir> <whl> [<whl> ...]")
    out_dir = pathlib.Path(argv[1])
    out_dir.mkdir(parents=True, exist_ok=True)
    for whl in argv[2:]:
        _install_wheel(pathlib.Path(whl), out_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
