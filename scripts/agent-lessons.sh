#!/usr/bin/env bash
# agent-lessons.sh - print the repo lesson index for a coding agent.
# The SessionStart hook of Claude Code (.claude/settings.json), Codex CLI
# (.codex/hooks.json), Gemini CLI (.gemini/settings.json) and Antigravity runs
# it with --agent claude|codex|gemini|antigravity. Any agent can run it by hand.
#
#   claude, codex  the index as plain stdout (Claude Code and Codex add it as context)
#   gemini         {"hookSpecificOutput":{"additionalContext":"<index>"}}
#   antigravity    {"injectSteps":[{"systemMessage":{"systemMessage":"<index>"}}]}
#   gemini, antigravity with no index: {}   (stdout must hold exactly one JSON object)
#
# Always exits 0: a missing index must never block a session. The index text is
# escaped by repokit, or by jq or python3; with neither the JSON paths print {}
# and a note on stderr, never unescaped text.

# Dual mode: a trusted repokit binary does this job in Go. It must live outside
# the physical repo root and print exactly this script's contract number;
# REPOKIT_FORCE_BASH=1 keeps the Bash body below for tests and hosts without it.
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ] && rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" agent-lessons --help </dev/null 2>/dev/null | grep -qx 'agent-lessons contract: 1'; then
    exec "$rk" agent-lessons "$@"
fi

agent=""
agent_set=0 # --agent was given, even with an empty value
raw=" $* "
case "$raw" in
*" --agent gemini "* | *" --agent=gemini "*) raw="gemini" ;;
*" --agent antigravity "* | *" --agent=antigravity "*) raw="antigravity" ;;
*) raw="" ;;
esac

usage_error() { # usage_error <problem>: a session is never blocked, so exit 0
    echo "agent-lessons: $1" >&2
    case "$raw" in gemini | antigravity) printf '{}\n' ;; esac
    exit 0
}

while [ "$#" -gt 0 ]; do
    case "$1" in
    --agent)
        case "${2-}" in "" | --* | -h) usage_error "--agent needs a value" ;; esac
        agent="$2"
        agent_set=1
        shift
        ;;
    --agent=*)
        agent="${1#--agent=}"
        agent_set=1
        ;;
    -*) usage_error "unknown flag $1" ;;
    *) usage_error "unknown argument $1" ;;
    esac
    shift
done
# An empty --agent is not the unflagged wiring: it is a usage error.
if [ "$agent_set" -eq 1 ] && [ -z "$agent" ]; then usage_error "--agent needs a value"; fi
case "$agent" in
"" | claude | codex | gemini | antigravity) ;;
*) usage_error "unknown --agent \"$agent\"" ;;
esac

here="$(cd "$(dirname "$0")/.." && pwd)"
case "$agent" in
gemini) root="${GEMINI_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || echo "$here")}" ;;
codex | antigravity) root="$(git rev-parse --show-toplevel 2>/dev/null || echo "$here")" ;;
*) root="${CLAUDE_PROJECT_DIR:-$here}" ;;
esac
index="$root/.claude/memory/MEMORY.md"

have_index=0
[ -f "$index" ] && grep -q '[^[:space:]]' "$index" 2>/dev/null && have_index=1

case "$agent" in
gemini | antigravity)
    if [ "$have_index" -eq 0 ]; then
        printf '{}\n'
        exit 0
    fi
    if command -v jq >/dev/null 2>&1; then
        if [ "$agent" = gemini ]; then
            jq -Rsc '{hookSpecificOutput: {additionalContext: .}}' "$index" || printf '{}\n'
        else
            jq -Rsc '{injectSteps: [{systemMessage: {systemMessage: .}}]}' "$index" || printf '{}\n'
        fi
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c 'import json, sys
text = open(sys.argv[2], encoding="utf-8", errors="replace").read()
if sys.argv[1] == "gemini":
    obj = {"hookSpecificOutput": {"additionalContext": text}}
else:
    obj = {"injectSteps": [{"systemMessage": {"systemMessage": text}}]}
print(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))' "$agent" "$index" || printf '{}\n'
    else
        echo "agent-lessons: neither jq nor python3 is installed, so the lessons are not added" >&2
        printf '{}\n'
    fi
    ;;
*)
    [ "$have_index" -eq 0 ] || cat "$index"
    ;;
esac
exit 0
