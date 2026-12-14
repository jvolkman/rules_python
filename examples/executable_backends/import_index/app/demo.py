"""Unmodified py_binary importing from multiple py_library(imports=...) roots."""

import json
import sys

import alpha_lib
import beta_lib
from ns_demo import part_a, part_b


def main() -> None:
    finder = next(
        (f for f in sys.meta_path if type(f).__name__ == "IndexFinder"),
        None,
    )
    lib_roots_on_sys_path = [p for p in sys.path if "/libs/" in p]
    print(
        json.dumps(
            {
                "alpha_double_21": alpha_lib.double(21),
                "beta_label": beta_lib.LABEL,
                "index_finder_active": finder is not None,
                "index_finder_hits": finder.hits if finder is not None else 0,
                "lib_roots_on_sys_path": lib_roots_on_sys_path,
                "ns_parts": [part_a.PART, part_b.PART],
            },
            indent=2,
            sort_keys=True,
        )
    )


if __name__ == "__main__":
    main()
