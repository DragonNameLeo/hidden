#!/usr/bin/env bash
# check-no-tenant-leak.sh - the older name of check-no-private-data.sh. It
# prints one warning on stderr, then runs check-no-private-data.sh with the same
# arguments and environment, so a hand-edited workflow that still calls this
# name keeps working.
#
#   bash scripts/check-no-private-data.sh [repo-root]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "check-no-tenant-leak.sh: this name is deprecated, call scripts/check-no-private-data.sh instead" >&2
exec bash "$here/check-no-private-data.sh" "$@"
