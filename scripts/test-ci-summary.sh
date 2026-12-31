#!/usr/bin/env bash
# test-ci-summary.sh - every kind of run against scripts/ci-summary.sh. No network. bash 3.2 safe.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
SCRIPT="$PWD/scripts/ci-summary.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/ci-summary-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
say() { # say <label> <want> <got>
    if [ "$2" = "$3" ]; then echo "PASS  $1"; else
        echo "FAIL  $1: want $2, got $3"
        fails=$((fails + 1))
    fi
}

judge() { # judge <pass|fail> <changes> <code> <builds> <label>
    local got=pass
    CHANGES="$2" CODE="$3" TEST="$4" /bin/bash "$SCRIPT" >/dev/null 2>&1 || got=fail
    say "verdict, $5" "$1" "$got"
}
judge pass success true success "code changed, both builds green"
judge fail success true failure "code changed, a build is red"
judge fail success true cancelled "code changed, a build was cancelled"
judge fail success true skipped "code changed, but the builds were skipped"
judge pass success false skipped "no code changed, the builds were rightly skipped"
judge fail success false failure "no code changed, but a build is red"
judge fail failure "" skipped "the first job failed"
judge fail cancelled "" skipped "the first job was cancelled"
judge fail success "" skipped "the first job gave no answer"
judge fail "" "" "" "nothing is known"

# The filter, on real commits: the last commit of a small repo is what changed.
R="$T/repo"
git init -q --template= "$R"
g() { git -C "$R" -c user.name=t -c user.email=t@example.com "$@"; }
filter() { # filter <true|false> <label> [EVENT]: judges the newest commit
    say "filter, $2" "code=$1" "$(cd "$R" && EVENT="${3-pull_request}" /bin/bash "$SCRIPT" --changed 2>/dev/null)"
}
change() { # change <file>...: one commit that changes them
    local f
    for f in "$@"; do mkdir -p "$R/$(dirname "$f")" && echo "$RANDOM$f" >>"$R/$f"; done
    g add -A && g commit -q -m change
}
change hidden/App.swift
filter true "a commit with no parent"
change docs/a.md img/a.png README.md hidden/notes.md LICENSE
filter false "documentation and pictures only"
filter true "documentation only, run by hand" workflow_dispatch
change site/pages.js site/deploy/package.json .github/workflows/site-test.yml
filter false "the website only"
change site/pages.js hidden/App.swift
filter true "the website and the app"
change .github/workflows/ci.yml
filter true "this workflow"
change scripts/test.sh
filter true "a script"
change "Hidden Bar.xcodeproj/project.pbxproj"
filter true "a path with a space"
seq 50 >"$R/hidden/Long.swift" && g add -A && g commit -q -m long
mkdir -p "$R/docs/old" && g mv hidden/Long.swift docs/old/Long.swift && g commit -q -m move
filter true "code moved into docs/"

echo "failures: $fails"
[ "$fails" -eq 0 ]
