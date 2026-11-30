#!/usr/bin/env bash
# Prints the contents of version.cpp.
#
# Usage: generate_version.sh <config.inc> <stable-status.txt>
#
# The release number is taken from config.inc. The git revision is read from
# Bazel's workspace status file, where it is only present when
# bazel/workspace_status.sh is in use (`--config=release`).

set -euo pipefail

release=$(sed -n 's/^CBMC_VERSION *= *\([0-9.]*\).*/\1/p' "$1")
git_info=$(sed -n 's/^STABLE_CBMC_GIT_INFO //p' "$2")

echo "const char *CBMC_VERSION=\"${release} (${git_info:-n/a})\";"
