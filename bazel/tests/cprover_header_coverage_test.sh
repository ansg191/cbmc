#!/usr/bin/env bash
# Usage: cprover_header_coverage_test.sh <cprover.h> <type checker source>...
#
# Checks that <cprover.h> mentions every primitive that CBMC's type checker
# handles by name. Those are not declared in cprover_builtin_headers.h, from
# which the rest of the header is generated, so they are declared by hand and
# would otherwise go missing when a CBMC release adds one.

set -uo pipefail

header=$1
shift

# Not usable from C sources.
ignored=" __CPROVER_constant_infinity "

status=0
for name in $(grep -oh 'CPROVER_PREFIX *"[A-Za-z_0-9]*"' "$@" |
              sed 's/CPROVER_PREFIX *"\(.*\)"/__CPROVER_\1/' | sort -u); do
  case "$ignored" in
    *" $name "*) continue ;;
  esac
  if ! grep -q "\b$name\b" "$header"; then
    echo "$name is handled by the type checker but missing from cprover.h" >&2
    status=1
  fi
done

exit "$status"
