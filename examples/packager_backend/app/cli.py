"""Module entry point (main_module = 'app.cli') for the packager demo."""

import json
import sys

from app.greeter import describe_runtime


def main() -> None:
    print(json.dumps(describe_runtime("main_module", sys.argv[1:]), sort_keys=True))


if __name__ == "__main__":
    main()
