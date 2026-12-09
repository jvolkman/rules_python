"""Tiny exec-time planner invoked via executable_ctx.exec_tools.exec_runtime."""

import json
import sys


def main():
    payload = json.loads(sys.argv[1])
    output_path = sys.argv[2]
    payload["planned_by"] = "test_planner.py"
    with open(output_path, "w", encoding="utf-8") as fp:
        json.dump(payload, fp, sort_keys=True)
        fp.write("\n")


if __name__ == "__main__":
    main()
