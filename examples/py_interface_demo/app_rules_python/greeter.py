"""App library wrapping the py_interface-only fake_protobuf target."""

import pb_runtime


def greet(name: str) -> str:
    return f"hello ({pb_runtime.format_message(name)})"
