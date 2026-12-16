"""Providers for static analysis and type-checking metadata."""

PyTypeCheckingDepsInfo = provider(
    doc = (
        "Additional Python metadata contributed by type-checking-only " +
        "dependencies (such as `pyi_deps`), excluded from runtime outputs."
    ),
    fields = {
        "imports": (
            "depset[str]: runfiles-root-relative import paths from " +
            "type-checking-only dependencies."
        ),
        "transitive_original_sources": (
            "depset[File]: transitive original input sources from " +
            "type-checking-only dependencies."
        ),
        "transitive_pyi_files": (
            "depset[File]: transitive type-definition files from " +
            "type-checking-only dependencies."
        ),
        "transitive_sources": (
            "depset[File]: transitive runtime sources from " +
            "type-checking-only dependencies."
        ),
    },
)

_EMPTY_TYPE_CHECKING_DEPS = PyTypeCheckingDepsInfo(
    imports = depset(),
    transitive_original_sources = depset(),
    transitive_pyi_files = depset(),
    transitive_sources = depset(),
)

def _PyTypeCheckingInfo_init(
        *,
        direct_original_sources = depset(),
        direct_pyi_files = depset(),
        transitive_original_sources = depset(),
        transitive_pyi_files = depset(),
        type_checking_info = None):
    return {
        "direct_original_sources": direct_original_sources,
        "direct_pyi_files": direct_pyi_files,
        "transitive_original_sources": transitive_original_sources,
        "transitive_pyi_files": transitive_pyi_files,
        "type_checking_info": (
            _EMPTY_TYPE_CHECKING_DEPS if type_checking_info == None else type_checking_info
        ),
    }

# buildifier: disable=name-conventions
PyTypeCheckingInfo, _unused_raw_py_type_checking_info_ctor = provider(
    doc = "Static analysis and type-checking metadata emitted by type_checking.",
    init = _PyTypeCheckingInfo_init,
    fields = {
        "direct_original_sources": (
            "depset[File]: direct input sources from `srcs` before any " +
            "precompilation source omission."
        ),
        "direct_pyi_files": (
            "depset[File]: direct type-definition files (typically `.pyi`) " +
            "from `pyi_srcs`."
        ),
        "transitive_original_sources": (
            "depset[File]: transitive original input sources from this " +
            "target and its runtime `deps`."
        ),
        "transitive_pyi_files": (
            "depset[File]: transitive type-definition files from `pyi_srcs`, " +
            "runtime `deps`, and `pyi_deps`."
        ),
        "type_checking_info": (
            "PyTypeCheckingDepsInfo: transitive metadata collected only from " +
            "`pyi_deps` (excluded from runtime outputs)."
        ),
    },
)
