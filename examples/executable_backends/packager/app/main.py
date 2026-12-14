"""Script entry point (main = 'main.py') for the packager backend demo."""

import json
import sys

from app.greeter import describe_runtime


def main() -> None:
    print(json.dumps(describe_runtime("main", sys.argv[1:]), sort_keys=True))


if __name__ == "__main__":
    main()
