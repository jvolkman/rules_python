"""Intentionally colliding contribution disabled in MODULE.bazel."""

load("@py_interface//:factory.bzl", "contribution", "py_attr")

# Collides with `rules_python:precompile` unless disabled via `py.disable`.
CONTRIBUTION = contribution(
    attrs = {
        "precompile": py_attr.string(default = "never"),
    },
)
