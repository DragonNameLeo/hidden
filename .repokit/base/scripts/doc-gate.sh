#!/usr/bin/env bash
# doc-gate.sh - the doc freshness gate of a PR. It has no check logic of its
# own: a trusted repokit binary runs `doc-check --changed` over the diff of the
# PR, which reads only the changed paths and spends no model tokens. The PR
# head is data here, so the script is the base sha copy in CI.
#
#   BASE_SHA=<sha> HEAD_SHA=<sha> [PR_BODY=<body>] bash scripts/doc-gate.sh
#
# Trusted means: an absolute path to a repokit outside this work tree, and
# `doc-check --help` prints `doc-check contract: 2`. No such repokit: the gate
# prints `skip` and exits 0, so a missing binary never blocks a PR. A present
# one is the gate: its exit code is this script's.
# PR_BODY is read by repokit for a `doc-sync-ok: <reason>` line.
# Exit 0 clear or skipped, 1 a blocking finding, 2 bad usage or config.
set -uo pipefail

if [ -z "${BASE_SHA-}" ] || [ -z "${HEAD_SHA-}" ]; then
    echo "doc-gate: set BASE_SHA and HEAD_SHA (and PR_BODY)" >&2
    exit 2
fi

if rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" doc-check --help </dev/null 2>/dev/null | grep -qx 'doc-check contract: 2'; then
    exec "$rk" doc-check --changed "$BASE_SHA..$HEAD_SHA"
fi

echo "skip  doc-gate: no trusted repokit with doc-check contract 2 on PATH"
exit 0
