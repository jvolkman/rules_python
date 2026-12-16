# Copyright 2022 The Bazel Authors. All rights reserved.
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
"""Implementation of py_library rule built via @py_interface's factory."""

load(
    "@py_interface//:factory.bzl",
    "make_py_library_rule",
    "merge_contributions",
)
load(":attributes.bzl", "COMMON_ATTRS")
load(
    ":library_contribution.bzl",
    "CORE",
    "PRECOMPILE",
    "TYPE_CHECKING",
    "VENV_SYMLINKS",
)

_MERGED = merge_contributions([
    ("rules_python:core", CORE),
    ("rules_python:precompile", PRECOMPILE),
    ("rules_python:type_checking", TYPE_CHECKING),
    ("rules_python:venv_symlinks", VENV_SYMLINKS),
])
_MERGED["extra_attrs"]["licenses"] = COMMON_ATTRS["licenses"]

py_library = make_py_library_rule(**_MERGED)
