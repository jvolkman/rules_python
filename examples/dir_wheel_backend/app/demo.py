"""Demo py_binary consuming directory wheels through an intermediate py_library."""

import json

from app import greeter


def main() -> int:
    print(json.dumps(greeter.summary(), indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
