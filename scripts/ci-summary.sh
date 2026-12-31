#!/usr/bin/env bash
# ci-summary.sh - the verdict of one CI run: the job "Build and test both schemes" of
# .github/workflows/ci.yml. Exit 0 pass, 1 fail. It fails closed: a result it does not know or a
# missing answer is a fail.
#
#   CHANGES  result of the job "Changed paths" (success, failure, cancelled, skipped)
#   CODE     its answer: "true" when a file changed that the app or its tests can read
#   TEST     result of the two builds together
#
# ci-summary.sh --changed: that answer, as a line for the job output. It reads HEAD^1..HEAD (the
# merge commit of a pull request, or the squash commit on develop). A run by hand (EVENT is
# workflow_dispatch) or a commit with no parent counts as code.
set -uo pipefail

pass() { echo "CI: pass ($1)"; exit 0; }
fail() { echo "CI: $1" >&2; exit 1; }

if [ "${1-}" = --changed ]; then
    code=false
    # --no-renames: a file moved into docs/ also names the place it left.
    if [ "${EVENT-}" = workflow_dispatch ] || ! files="$(git diff --no-renames --name-only HEAD^1 HEAD)"; then
        code=true
    else
        while IFS= read -r f; do
            case "$f" in
            "" | docs/* | img/* | *.md | LICENSE) ;; # nothing in the project reads them at build or test time
            site/* | .github/workflows/site-*.yml) ;; # the website, with a workflow of its own
            *) code=true ;;
            esac
        done <<<"$files"
    fi
    echo "code=$code"
    exit 0
fi

echo "changes=${CHANGES-} code=${CODE-} builds=${TEST-}"
[ "${CHANGES-}" = success ] || fail "the job that reads the changed paths ended '${CHANGES-}'"
case "${CODE-}/${TEST-}" in
true/success) pass "both schemes are green" ;;
false/skipped) pass "nothing of the app changed: no build is needed" ;;
true/*) fail "the builds ended '${TEST-}'" ;;
*) fail "no clear answer: changed code '${CODE-}', builds '${TEST-}'" ;;
esac
