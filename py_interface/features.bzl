"""Load-time feature reflection for `@py_interface//:py_library.bzl`."""

load("@py_interface_impl//:features.bzl", _FEATURES = "FEATURES")

FEATURES = _FEATURES

def if_feature(name, **kwargs):
    """Returns `kwargs` when `name` is enabled in `FEATURES`, else `{}`.

    Values are returned untouched, so `select(...)` expressions pass through.
    Intended for `.bzl` macros (Bazel disallows `**kwargs` unpacking in
    `BUILD` files; use `optional_attrs` on `@py_interface//:py_library.bzl`
    there instead).

    Args:
        name: Canonical `<module>:<feature>` ID to check.
        **kwargs: Rule keyword arguments to emit when the feature is present.

    Returns:
        `kwargs` if `name in FEATURES`, otherwise `{}`.
    """
    return kwargs if name in FEATURES else {}
