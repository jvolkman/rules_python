"""Unmodified py_binary using transitive wheel_dep dependencies."""

import json

from app import greeter


def main() -> None:
    print(json.dumps(greeter.summary(), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
