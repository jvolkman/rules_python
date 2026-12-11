"""Append a binary config trailer to a copy of the native stage-1 launcher."""

import json
import os
import shutil
import struct
import sys

TRAILER_MAGIC = b"RPEXCFG1"


def _encode_payload(config: dict) -> bytes:
    records: list[bytes] = []
    scalar_keys = (
        "STAGE2_BOOTSTRAP",
        "VENV_ROOT",
        "PYTHON_BINARY",
        "PYTHON_BINARY_ACTUAL",
        "VENV_REL_SITE_PACKAGES",
        "INTERPRETER_IS_RUNFILE",
        "RECREATE_VENV_AT_RUNTIME",
        "RESOLVE_PYTHON_BINARY_AT_RUNTIME",
    )
    for key in scalar_keys:
        value = config.get(key, "")
        if "\x00" in value:
            raise ValueError(f"NUL byte not allowed in {key}")
        records.append(f"{key}={value}".encode("utf-8") + b"\x00")

    for arg in config.get("INTERPRETER_ARGS", []):
        if "\x00" in arg:
            raise ValueError("NUL byte not allowed in INTERPRETER_ARG")
        records.append(f"INTERPRETER_ARG={arg}".encode("utf-8") + b"\x00")

    return b"".join(records)


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(
            f"usage: {argv[0]} <launcher_bin> <config_json> <output_exe>",
            file=sys.stderr,
        )
        return 2

    launcher_bin, config_json_path, output_exe = argv[1:4]
    with open(config_json_path, encoding="utf-8") as fp:
        config = json.load(fp)

    payload = _encode_payload(config)
    footer = struct.pack("<Q", len(payload)) + TRAILER_MAGIC

    with open(launcher_bin, "rb") as src, open(output_exe, "wb") as dst:
        shutil.copyfileobj(src, dst)
        dst.write(payload)
        dst.write(footer)

    os.chmod(output_exe, 0o755)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
