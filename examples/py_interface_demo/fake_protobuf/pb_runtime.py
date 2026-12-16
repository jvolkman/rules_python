"""Stand-in for a third-party Python runtime library (such as protobuf)."""


def format_message(name: str) -> str:
    return f"proto:{name}"
