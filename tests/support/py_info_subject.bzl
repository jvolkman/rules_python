# Copyright 2023 The Bazel Authors. All rights reserved.
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""PyInfo testing subject."""

load("@rules_testing//lib:truth.bzl", "subjects")

def _new_py_info_subject(info, *, meta):
    # buildifier: disable=uninitialized
    public = struct(
        # go/keep-sorted start
        has_py2_only_sources = lambda *a, **k: _py_info_subject_has_py2_only_sources(self, *a, **k),
        has_py3_only_sources = lambda *a, **k: _py_info_subject_has_py3_only_sources(self, *a, **k),
        imports = lambda *a, **k: _py_info_subject_imports(self, *a, **k),
        transitive_sources = lambda *a, **k: _py_info_subject_transitive_sources(self, *a, **k),
        uses_shared_libraries = lambda *a, **k: _py_info_subject_uses_shared_libraries(self, *a, **k),
        # go/keep-sorted end
    )
    self = struct(
        actual = info,
        meta = meta,
    )
    return public

def py_info_subject(info, *, meta):
    """Creates a new `PyInfoSubject` for a PyInfo provider instance.

    Method: PyInfoSubject.new

    Args:
        info: The PyInfo object
        meta: ExpectMeta object.

    Returns:
        A `PyInfoSubject` struct
    """
    return _new_py_info_subject(info, meta = meta)

def py_precompile_info_subject(info, *, meta):
    """Creates a subject for a PyPrecompileInfo provider instance."""
    return struct(
        direct_implicit_pyc_files = lambda: subjects.depset_file(
            info.direct_implicit_pyc_files,
            meta = meta.derive("direct_implicit_pyc_files()"),
        ),
        direct_pyc_files = lambda: subjects.depset_file(
            info.direct_pyc_files,
            meta = meta.derive("direct_pyc_files()"),
        ),
        transitive_implicit_pyc_files = lambda: subjects.depset_file(
            info.transitive_implicit_pyc_files,
            meta = meta.derive("transitive_implicit_pyc_files()"),
        ),
        transitive_implicit_pyc_source_files = lambda: subjects.depset_file(
            info.transitive_implicit_pyc_source_files,
            meta = meta.derive("transitive_implicit_pyc_source_files()"),
        ),
        transitive_pyc_files = lambda: subjects.depset_file(
            info.transitive_pyc_files,
            meta = meta.derive("transitive_pyc_files()"),
        ),
    )

def _py_type_checking_deps_info_subject(info, *, meta):
    return struct(
        imports = lambda: subjects.collection(
            info.imports.to_list(),
            meta = meta.derive("imports()"),
        ),
        transitive_original_sources = lambda: subjects.depset_file(
            info.transitive_original_sources,
            meta = meta.derive("transitive_original_sources()"),
        ),
        transitive_pyi_files = lambda: subjects.depset_file(
            info.transitive_pyi_files,
            meta = meta.derive("transitive_pyi_files()"),
        ),
        transitive_sources = lambda: subjects.depset_file(
            info.transitive_sources,
            meta = meta.derive("transitive_sources()"),
        ),
    )

def py_type_checking_info_subject(info, *, meta):
    """Creates a subject for a PyTypeCheckingInfo provider instance."""
    return struct(
        direct_original_sources = lambda: subjects.depset_file(
            info.direct_original_sources,
            meta = meta.derive("direct_original_sources()"),
        ),
        direct_pyi_files = lambda: subjects.depset_file(
            info.direct_pyi_files,
            meta = meta.derive("direct_pyi_files()"),
        ),
        transitive_original_sources = lambda: subjects.depset_file(
            info.transitive_original_sources,
            meta = meta.derive("transitive_original_sources()"),
        ),
        transitive_pyi_files = lambda: subjects.depset_file(
            info.transitive_pyi_files,
            meta = meta.derive("transitive_pyi_files()"),
        ),
        type_checking_info = lambda: _py_type_checking_deps_info_subject(
            info.type_checking_info,
            meta = meta.derive("type_checking_info()"),
        ),
    )

def _py_info_subject_has_py2_only_sources(self):
    """Returns a `BoolSubject` for the `has_py2_only_sources` attribute.

    Method: PyInfoSubject.has_py2_only_sources
    """
    return subjects.bool(
        self.actual.has_py2_only_sources,
        meta = self.meta.derive("has_py2_only_sources()"),
    )

def _py_info_subject_has_py3_only_sources(self):
    """Returns a `BoolSubject` for the `has_py3_only_sources` attribute.

    Method: PyInfoSubject.has_py3_only_sources
    """
    return subjects.bool(
        self.actual.has_py3_only_sources,
        meta = self.meta.derive("has_py3_only_sources()"),
    )

def _py_info_subject_imports(self):
    """Returns a `CollectionSubject` for the `imports` attribute.

    Method: PyInfoSubject.imports
    """
    return subjects.collection(
        self.actual.imports.to_list(),
        meta = self.meta.derive("imports()"),
    )

def _py_info_subject_transitive_sources(self):
    """Returns a `DepsetFileSubject` for the `transitive_sources` attribute.

    Method: PyInfoSubject.transitive_sources
    """
    return subjects.depset_file(
        self.actual.transitive_sources,
        meta = self.meta.derive("transitive_sources()"),
    )

def _py_info_subject_uses_shared_libraries(self):
    """Returns a `BoolSubject` for the `uses_shared_libraries` attribute.

    Method: PyInfoSubject.uses_shared_libraries
    """
    return subjects.bool(
        self.actual.uses_shared_libraries,
        meta = self.meta.derive("uses_shared_libraries()"),
    )
