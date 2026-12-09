"""Build-time py_binary tool used by a target-config-gated backend toolchain."""

import sys


def main(argv):
    if len(argv) != 3:
        print(f"usage: {argv[0]} <payload> <output>", file=sys.stderr)
        return 2
    with open(argv[2], "w", encoding="utf-8") as fp:
        fp.write(argv[1] + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
