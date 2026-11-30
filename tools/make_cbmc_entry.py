#!/usr/bin/env python3
"""Generates the Bazel registry entry for a CBMC release.

The Bazel build files are developed on a branch of a CBMC checkout that is
based on the release tag. Every file that branch adds on top of the tag
becomes an overlay file of the registry entry; the sources themselves are
fetched from the upstream release archive.

Usage:
  make_cbmc_entry.py --checkout <cbmc checkout> --version 6.11.0 \
      [--ref bazel-6.11.0] [--registry <registry root>]
"""

import argparse
import base64
import hashlib
import json
import pathlib
import subprocess
import urllib.request

# Files of the development branch that only matter when building CBMC itself
# as the root module.
NOT_OVERLAID = {
    ".bazelignore",
    ".bazelrc",
    ".bazelversion",
    "MODULE.bazel.lock",
}

ARCHIVE_URL = "https://github.com/diffblue/cbmc/archive/refs/tags/cbmc-{v}.tar.gz"


def integrity(data):
    digest = hashlib.sha256(data).digest()
    return "sha256-" + base64.b64encode(digest).decode()


def git(checkout, *args):
    return subprocess.run(
        ["git", "-C", str(checkout), *args],
        check=True,
        capture_output=True,
    ).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--checkout", required=True, type=pathlib.Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--ref", help="branch holding the Bazel files")
    parser.add_argument(
        "--registry",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent,
    )
    parser.add_argument(
        "--archive",
        type=pathlib.Path,
        help="already downloaded release archive (otherwise fetched)",
    )
    args = parser.parse_args()

    version = args.version
    tag = "cbmc-" + version
    ref = args.ref or "bazel-" + version
    url = ARCHIVE_URL.format(v=version)

    added = git(
        args.checkout, "diff", "--name-only", "--diff-filter=A", tag, ref
    ).decode().split()
    overlay_files = sorted(set(added) - NOT_OVERLAID)
    if "MODULE.bazel" not in overlay_files:
        raise SystemExit(f"{ref} does not add a MODULE.bazel on top of {tag}")

    if args.archive:
        archive = args.archive.read_bytes()
    else:
        with urllib.request.urlopen(url) as response:
            archive = response.read()

    module_dir = args.registry / "modules" / "cbmc"
    version_dir = module_dir / version
    overlay_dir = version_dir / "overlay"

    overlay = {}
    for name in overlay_files:
        data = git(args.checkout, "show", f"{ref}:{name}")
        target = overlay_dir / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        overlay[name] = integrity(data)

    # The registry serves MODULE.bazel for dependency resolution; it has to be
    # identical to the one overlaid onto the sources.
    module_bazel = (overlay_dir / "MODULE.bazel").read_bytes()
    (version_dir / "MODULE.bazel").write_bytes(module_bazel)

    source = {
        "url": url,
        "integrity": integrity(archive),
        "strip_prefix": f"cbmc-{tag}",
        "overlay": overlay,
    }
    (version_dir / "source.json").write_text(json.dumps(source, indent=4) + "\n")

    metadata_path = module_dir / "metadata.json"
    if metadata_path.exists():
        metadata = json.loads(metadata_path.read_text())
    else:
        metadata = {
            "homepage": "https://www.cprover.org/cbmc/",
            "maintainers": [],
            "repository": ["github:diffblue/cbmc"],
            "versions": [],
            "yanked_versions": {},
        }
    if version not in metadata["versions"]:
        metadata["versions"].append(version)
    metadata_path.write_text(json.dumps(metadata, indent=4) + "\n")

    print(f"wrote {version_dir} ({len(overlay)} overlay files)")


if __name__ == "__main__":
    main()
