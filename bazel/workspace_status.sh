#!/usr/bin/env bash
# Workspace status command providing the git revision for `--config=release`
# builds; consumed by //src/util:version_cpp.

echo "STABLE_CBMC_GIT_INFO $(git describe --tags --always --dirty 2>/dev/null || echo n/a)"
