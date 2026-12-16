"""Minimal app library depending on fake_protobuf without rules_python."""

import pb_runtime

MESSAGE = pb_runtime.format_message("minimal")
