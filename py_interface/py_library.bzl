"""Active `py_library` rule configured by `@py_interface`'s Bzlmod extension."""

load("@py_interface_impl//:features.bzl", "FEATURES")
load("@py_interface_impl//:py_library.bzl", _py_library = "py_library")

def py_library(*, name, optional_attrs = None, **kwargs):
    """Defines a `py_library` using the active rule from `@py_interface_impl`.

    Args:
        name: Name of the target.
        optional_attrs: Optional dict mapping `<module>:<feature>` IDs to dicts
            of keyword arguments applied only when that feature is in
            `FEATURES`. Allows `BUILD` files to gate feature-specific arguments
            without `**kwargs` unpacking (which Bazel disallows in `BUILD`
            files). Values may include `select(...)`.
        **kwargs: Attributes forwarded directly to the active `py_library` rule.
    """
    if not optional_attrs:
        _py_library(name = name, **kwargs)
        return

    merged = dict(kwargs)
    for feature_id, extra in optional_attrs.items():
        if feature_id not in FEATURES:
            continue
        for attr_name, value in extra.items():
            if attr_name in merged:
                fail(
                    "Attribute '{}' passed both directly and via optional_attrs[{}]".format(
                        attr_name,
                        repr(feature_id),
                    ),
                )
            merged[attr_name] = value
    _py_library(name = name, **merged)
