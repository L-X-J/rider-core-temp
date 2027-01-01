"""Decide whether a push changed both a product version and its build inputs."""

import argparse
import os
from pathlib import Path, PurePosixPath
import re
import subprocess


APP_VERSION = ("mobile/pubspec.yaml", re.compile(r"^version:[ \t]+(\d+\.\d+\.\d+\+\d+)[ \t]*(?:#.*)?$", re.M))
FIRMWARE = "apps/rider_core_temp/include/rider_core_temp.h"
VERSIONS = {
    "android": APP_VERSION,
    "ios": APP_VERSION,
    "firmware": (FIRMWARE, re.compile(
        r'^#define RIDER_CORE_TEMP_FIRMWARE_VERSION "(\d+\.\d+\.\d+)"[ \t]*$', re.M
    )),
}


def is_build_input(product, name):
    path = PurePosixPath(name)
    if path.suffix.lower() in {".md", ".rst"} or "docs" in path.parts:
        return False
    if product in ("android", "ios"):
        tests = {"test", "androidTest"} if product == "android" else {"test", "RunnerTests", "RunnerUITests"}
        return (name.startswith(("mobile/lib/", "mobile/assets/", f"mobile/{product}/"))
                and not tests.intersection(path.parts)
                and path.name != ".gitignore") or name in {"mobile/pubspec.lock", "mobile/.fvmrc"}

    if name in {"scripts/firmware.mk", "scripts/build-firmware.sh", "scripts/setup-jieli.sh"}:
        return True
    if not name.startswith(("apps/rider_core_temp/", "apps/common/", "cpu/bd19/", "include_lib/")):
        return False
    if {"hardware", "AC632N_config_tool"}.intersection(path.parts):
        return False
    return path.name in {"Makefile", "lz4_packet"} or path.suffix.lower() in {
        ".c", ".h", ".cpp", ".hpp", ".inc", ".s", ".asm", ".ld", ".lds", ".mk",
        ".a", ".bin", ".boot", ".cfg", ".ver",
    }


def read_version(product, commit):
    path, pattern = VERSIONS[product]
    contents = subprocess.check_output(["git", "show", f"{commit}:{path}"]).decode("utf-8")
    matches = pattern.findall(contents)
    if len(matches) != 1:
        raise SystemExit(f"Expected one valid {product} version in {path} at {commit}")
    # This file can also contain dependencies or C definitions. A version edit
    # alone must not count a second time as a source change.
    comments = "//" if product == "firmware" else "#"
    other = [line.strip() for line in pattern.sub("", contents).splitlines()
             if line.strip() and not line.lstrip().startswith(comments)]
    return matches[0], other


def decide(product, before, after):
    if not all(re.fullmatch(r"[0-9a-f]{40}", ref) for ref in (before, after)):
        raise SystemExit("Expected the two full commit IDs of a push.")
    if "0" * 40 in (before, after):
        return False, "Branch creation or deletion has no pair of versions to compare."

    # Compare both ends of the push, including multi-commit pushes and merges.
    diff = subprocess.check_output(["git", "diff", "--no-renames", "--name-only", "-z", before, after])
    paths = set(os.fsdecode(diff).split("\0"))
    version_path = VERSIONS[product][0]
    if version_path not in paths:
        return False, "Version file unchanged."

    old, old_inputs = read_version(product, before)
    new, new_inputs = read_version(product, after)
    if old == new:
        return False, f"Version unchanged ({new})."
    if old_inputs == new_inputs and not any(is_build_input(product, p) for p in paths - {version_path}):
        return False, f"Version {old} -> {new}, but no product inputs changed."
    return True, f"Build inputs changed and version changed from {old} to {new}."


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", choices=VERSIONS)
    args = parser.parse_args()
    build, reason = decide(args.product, os.environ["BEFORE_SHA"], os.environ["GITHUB_SHA"])
    message = f"{args.product}: {'build' if build else 'skip'} — {reason}"
    print(message)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        print(f"build={str(build).lower()}", file=output)
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        print(message, file=summary)
