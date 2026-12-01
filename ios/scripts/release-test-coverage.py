#!/usr/bin/env python3
# Confirm that XCTest actually ran each UI method selected by the release manifest.
# Xcode otherwise silently ignores filters referring to a renamed test method.
import json
from pathlib import Path
import sys


def passed_cases(nodes: list[dict]) -> set[str]:
    cases = set()
    for node in nodes:
        if node["nodeType"] == "Test Case" and node["result"] == "Passed":
            cases.add(node["nodeIdentifier"].removesuffix("()"))
        cases.update(passed_cases(node.get("children", [])))
    return cases


def main(manifest: Path, result: Path) -> None:
    selected = {line.split()[0] for line in manifest.read_text().splitlines()
                if line.strip() and not line.lstrip().startswith(("#", "skip "))}
    missed = selected - passed_cases(json.loads(result.read_text())["testNodes"])
    if missed:
        sys.exit("Missing passing release UI tests: " + ", ".join(sorted(missed)))


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
