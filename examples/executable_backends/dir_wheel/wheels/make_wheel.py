"""Build a small deterministic .whl archive from JSON file specs."""

import json
import sys
import zipfile

_FIXED_ZIP_TIME = (1980, 1, 1, 0, 0, 0)


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(f"usage: {argv[0]} <spec_json> <out_whl>", file=sys.stderr)
        return 2

    spec_path, out_whl = argv[1], argv[2]
    with open(spec_path, encoding="utf-8") as fp:
        spec = json.load(fp)

    with zipfile.ZipFile(out_whl, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for rel_path in sorted(spec):
            content = spec[rel_path].encode("utf-8")
            info = zipfile.ZipInfo(rel_path, date_time=_FIXED_ZIP_TIME)
            info.external_attr = 0o644 << 16
            zf.writestr(info, content)

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
