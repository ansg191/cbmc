#!/usr/bin/env bash
# Usage: cbmc_smoke_test.sh <cbmc> <program.c> [header]
#
# Checks that cbmc reports exactly the expected failing assertion. If a header
# is given, its directory is added to the include path.

set -uo pipefail

cbmc=$1
program=$2

options=()
if [ "$#" -ge 3 ]; then
  options+=(-I "$(dirname "$3")")
fi

output=$("$cbmc" ${options[@]+"${options[@]}"} "$program" 2>&1)
status=$?

echo "$output"

# 10 is cbmc's exit code for "verification failed".
if [ "$status" -ne 10 ]; then
  echo "expected exit code 10, got $status" >&2
  exit 1
fi

echo "$output" | grep -q "holds: x is positive: SUCCESS" || exit 1
echo "$output" | grep -q "fails: x may be 42: FAILURE" || exit 1
echo "$output" | grep -q "^VERIFICATION FAILED$" || exit 1
