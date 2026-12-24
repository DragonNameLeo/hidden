#!/usr/bin/env bash
# negctl.sh - the older name of negative-control.sh. It prints one warning on
# stderr, then runs negative-control.sh with the same arguments, so a hook, a
# doc or a hand-edited workflow that still calls negctl.sh keeps working.
#
#   bash scripts/negative-control.sh [--timeout <seconds>] "<test command>" "<mutate command>"
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "negctl.sh: this name is deprecated, call scripts/negative-control.sh with the same arguments" >&2
exec bash "$here/negative-control.sh" "$@"
