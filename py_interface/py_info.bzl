"""Core provider for the neutral Python interface."""

def _PyInfo_init(*, transitive_sources = depset(), imports = depset()):
    if type(transitive_sources) != "depset":
        fail("parameter 'transitive_sources' got value of type '{}', want 'depset'".format(
            type(transitive_sources),
        ))

    # Verify postorder compatibility while retaining original ordering.
    depset(transitive = [transitive_sources], order = "postorder")

    if type(imports) != "depset":
        fail("parameter 'imports' got value of type '{}', want 'depset'".format(
            type(imports),
        ))
    return {
        "imports": imports,
        "transitive_sources": transitive_sources,
    }

PyInfo, _unused_raw_py_info_ctor = provider(
    doc = "Minimal Python provider shared across rulesets.",
    fields = {
        "imports": "depset[str]: runfiles-root-relative import paths.",
        "transitive_sources": (
            "depset[File]: postorder-compatible Python source files required " +
            "by downstream targets."
        ),
    },
    init = _PyInfo_init,
)
