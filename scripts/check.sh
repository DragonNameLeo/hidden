#!/usr/bin/env bash
# The commands of this repo. Repokit runs its own checks, then calls this file back.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
case "${REPOKIT_PART-}" in static | tests) ;; *) exec .repokit/run --or-stop check local "$@" ;; esac
repokit_part=$REPOKIT_PART fails=0
unset REPOKIT_PART
step() { echo "== $1"; "${@:2}" || { echo "== $1: FAILED"; fails=$((fails + 1)); }; }
if [ "$repokit_part" = static ]; then
    # Quick checks before each push, one line each: step "lint" make lint
    :
fi
if [ "$repokit_part" = tests ]; then
    # The commands that CI runs, one line each: step "tests" make test
    # The app is built and tested by scripts/test.sh (see AGENTS.md) and in CI, not here.
    step "self-test of the proof check" bash scripts/test-pr-proof-check.sh
    step "self-test of the CI verdict" bash scripts/test-ci-summary.sh
fi
[ "$fails" -eq 0 ] || exit 1
