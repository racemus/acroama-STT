#!/usr/bin/env python3
"""Read and write manifest.json for the module-build workflow (see README.md).

Usage:
  update_manifest.py <file> --checked-only
  update_manifest.py <file> --version-of --module <id> --target <triple>
  update_manifest.py <file> --module <id> --version <v> --target <triple>
                     --url <https url> --sha256 <64 hex> --size <bytes>
  update_manifest.py <file> --module <id> --version <v> --target <triple>
                     --file <name> <https url> <64 hex> <bytes> [--file ...]

--version-of prints the version of that build, or an empty line, and writes
nothing. The others set checkedAt to the current UTC time. Exits 2 and writes
nothing when an argument or the file is not valid.
"""

import argparse
import json
import os
import re
import stat
import sys
import tempfile
from datetime import datetime, timezone
from urllib.parse import urlsplit

SHA256_RE = re.compile(r"[0-9a-fA-F]{64}")
SIZE_RE = re.compile(r"[0-9]+")
BUILD_ARGS = ("module", "version", "target")
SINGLE_ARGS = ("url", "sha256", "size")
APPLE_SILICON = "aarch64-apple-darwin"


class Refusal(Exception):
    pass


def parse_args(argv):
    parser = argparse.ArgumentParser(prog="update_manifest.py", allow_abbrev=False)
    parser.add_argument("manifest", metavar="file")
    parser.add_argument("--checked-only", action="store_true")
    parser.add_argument("--version-of", action="store_true")
    for name in BUILD_ARGS + SINGLE_ARGS:
        parser.add_argument(f"--{name}")
    parser.add_argument("--file", dest="files", action="append", nargs=4, metavar=("NAME", "URL", "SHA256", "SIZE"))
    args = parser.parse_args(argv)

    given = {name for name in BUILD_ARGS + SINGLE_ARGS + ("files",) if getattr(args, name) is not None}
    if args.checked_only:
        needed = set()
        if args.version_of:
            parser.error("--checked-only and --version-of do not stand together")
    elif args.version_of:
        needed = {"module", "target"}
    elif "files" in given:
        needed = {*BUILD_ARGS, "files"}
    else:
        needed = {*BUILD_ARGS, *SINGLE_ARGS}
    if given != needed:
        missing = ", ".join(sorted(needed - given)) or "none"
        surplus = ", ".join(sorted(given - needed)) or "none"
        parser.error(f"wrong set of options: missing {missing}; not allowed here {surplus}")
    return args


def refuse_empty(args, names):
    for name in names:
        if getattr(args, name) == "":
            raise Refusal(f"{name} is empty")


def program(url, sha256, size):
    parts = urlsplit(url)
    if parts.scheme != "https" or not parts.netloc:
        raise Refusal(f"url is not https://: {url!r}")
    if not SHA256_RE.fullmatch(sha256):
        raise Refusal("sha256 is not 64 hex characters")
    if not SIZE_RE.fullmatch(size) or int(size) <= 0:
        raise Refusal(f"size is not a positive integer: {size!r}")
    return {"url": url, "sha256": sha256, "size": int(size)}


def build_entry(args):
    refuse_empty(args, BUILD_ARGS)
    if args.files is None:
        return {"version": args.version, **program(args.url, args.sha256, args.size)}
    files = []
    for name, url, sha256, size in args.files:
        if name == "":
            raise Refusal("a file's name is empty")
        if any(file["name"] == name for file in files):
            raise Refusal(f"two files are named {name!r}")
        files.append({"name": name, **program(url, sha256, size)})
    return {"version": args.version, "files": files}


def read_manifest(path):
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError) as err:
        raise Refusal(f"cannot read {path}: {err}") from err
    if not isinstance(data, dict):
        raise Refusal(f"{path} is not a manifest")
    version = data.get("version")
    # bool is an int in Python, so `true` would otherwise pass as version 1.
    if type(version) is not int or version != 1:
        raise Refusal(f"{path} is not a manifest of \"version\": 1")
    if not isinstance(data.get("modules"), dict):
        raise Refusal(f"{path} has no \"modules\" object")
    return data


def builds_of(data, module):
    """The builds of a module, target -> build, each with a version of its own."""
    entry = data["modules"].get(module, {"builds": {}})
    builds = entry.get("builds") if isinstance(entry, dict) else None
    if not isinstance(builds, dict) or not all(isinstance(build, dict) for build in builds.values()):
        raise Refusal(f"module {module!r} has no \"builds\" of the known form")
    result = {}
    for target, build in builds.items():
        version = build.get("version", entry.get("version"))
        if not isinstance(version, str) or version == "":
            raise Refusal(f"the build of {module!r} for {target} has no version")
        result[target] = {"version": version, **build}
    return result


def with_build(data, module, target, build):
    """The modules with this build added; the module's version is that of its Apple Silicon build."""
    builds = builds_of(data, module)
    builds[target] = build
    entry = {**data["modules"].get(module, {}), "version": builds.get(APPLE_SILICON, build)["version"], "builds": builds}
    return {**data["modules"], module: entry}


def updated(data, modules):
    checked_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    result = {"version": 1, "checkedAt": checked_at, "modules": modules}
    for key, value in data.items():
        result.setdefault(key, value)
    return result


def write_atomically(path, data):
    text = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    folder = os.path.dirname(os.path.abspath(path))
    mode = stat.S_IMODE(os.stat(path).st_mode)
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".manifest-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def main(argv):
    args = parse_args(argv)
    try:
        if args.version_of:
            refuse_empty(args, ("module", "target"))
            build = builds_of(read_manifest(args.manifest), args.module).get(args.target)
            print(build["version"] if build else "")
            return 0
        build = None if args.checked_only else build_entry(args)
        data = read_manifest(args.manifest)
        modules = data["modules"] if build is None else with_build(data, args.module, args.target, build)
    except Refusal as err:
        print(f"update_manifest.py: {err}", file=sys.stderr)
        return 2
    write_atomically(args.manifest, updated(data, modules))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
