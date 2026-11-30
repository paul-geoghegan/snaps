#!/usr/bin/env python3
"""Reject duplicate mapping keys in the Piper voice catalog."""

import sys
from pathlib import Path
from typing import Any

import yaml
from yaml.nodes import MappingNode


class DuplicateKeyError(ValueError):
    """Raised when a YAML mapping defines the same key more than once."""


class UniqueKeyLoader(yaml.SafeLoader):
    """Safe YAML loader that rejects duplicate mapping keys."""


def construct_unique_mapping(
    loader: UniqueKeyLoader, node: MappingNode, deep: bool = False
) -> dict[Any, Any]:
    mapping: dict[Any, Any] = {}
    first_key_lines: dict[Any, int] = {}

    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        try:
            first_line = first_key_lines.get(key)
        except TypeError as exc:
            raise yaml.constructor.ConstructorError(
                "while constructing a mapping",
                node.start_mark,
                "found an unhashable key",
                key_node.start_mark,
            ) from exc

        if first_line is not None:
            raise DuplicateKeyError(
                f"{key_node.start_mark.name}:{key_node.start_mark.line + 1}: "
                f"duplicate YAML key {key!r} (first defined at line {first_line})"
            )

        first_key_lines[key] = key_node.start_mark.line + 1
        mapping[key] = loader.construct_object(value_node, deep=deep)

    return mapping


UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, construct_unique_mapping
)


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {Path(sys.argv[0]).name} <yaml-file>", file=sys.stderr)
        return 2

    path = Path(sys.argv[1])
    try:
        with path.open(encoding="utf-8") as yaml_file:
            yaml.load(yaml_file, Loader=UniqueKeyLoader)
    except (OSError, yaml.YAMLError, DuplicateKeyError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
