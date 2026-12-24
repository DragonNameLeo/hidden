#!/usr/bin/env bash
# negative-control.sh (VER-03) - the negative control in one command: green, break one thing, red, restore, green.
#
#   bash scripts/negative-control.sh [--timeout <seconds>] "<test command>" "<mutate command>"
#   bash scripts/negative-control.sh --help
#
# Example:
#   bash scripts/negative-control.sh "make test" "sed -i.bak 's/>= 8/>= 0/' src/login.sh"
#
# Steps, all run through bash -c in the repo root:
#   1. refuse when a tracked file has uncommitted changes (the restore uses git)
#   2. run the test: it must exit 0
#   3. run the mutate command: it must change at least one tracked file
#   4. run the test: it must exit non-zero, else the test does not cover the break
#   5. restore: git checkout the changed files, remove the untracked files the
#      mutation created (proved by comparing the untracked list before and after;
#      a file that existed before the mutation is never removed)
#   6. run the test: it must exit 0 again
# A trap restores on any exit, Ctrl-C included. Progress goes to stderr. On
# success stdout holds a proof block (Command, Exit, the last 15 lines of the
# red run, Verdict) in the shape docs/verification/README.md asks for.
#
# The mutation must edit tracked files. A tracked file the mutation adds to
# git cannot be restored by checkout: it is named and left in place.
#
# Exit codes: 0 green, red, green; 1 a step failed; 2 refused (dirty tree,
# not a git work tree); 64 bad usage; 124 test command timed out (process group killed). bash 3.2 safe.
set -euo pipefail

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

timeout_secs="${NEGCTL_TIMEOUT:-0}"
while [ "$#" -gt 0 ]; do
    case "$1" in
    -h | --help)
        usage
        exit 0
        ;;
    --timeout)
        [ "$#" -ge 2 ] || { echo "negative-control: --timeout needs a positive integer" >&2; exit 64; }
        timeout_secs="$2"
        shift 2
        ;;
    --timeout=*)
        timeout_secs="${1#--timeout=}"
        shift
        ;;
    --)
        shift
        break
        ;;
    -*)
        echo "negative-control: unknown option: $1 (see --help)" >&2
        exit 64
        ;;
    *)
        break
        ;;
    esac
done

case "$timeout_secs" in
'' | *[!0-9]*)
    echo "negative-control: --timeout must be a non-negative integer in seconds (got \"$timeout_secs\")" >&2
    exit 64
    ;;
esac

if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
    echo "negative-control: need exactly two arguments, a test command and a mutate command (see --help)" >&2
    exit 64
fi
test_cmd="$1"
mutate_cmd="$2"

if ! top="$(git rev-parse --show-toplevel 2>/dev/null)" || ! git rev-parse --verify -q HEAD >/dev/null 2>&1; then
    echo "negative-control: REFUSED, this is not a git work tree with a commit" >&2
    exit 2
fi
cd "$top"
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "negative-control: REFUSED, tracked files have uncommitted changes; commit first, the restore uses git" >&2
    exit 2
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/negative-control.XXXXXX")"
out="$work/out"
created="$work/created"
: >"$created"
child=""
watchdog=""
mutating=0
created_known=0
restore_failed=0
main_subshell="${BASH_SUBSHELL:-0}"

tracked_changes() { git -c core.quotepath=off diff HEAD --no-renames --name-only; }
untracked_files() { git -c core.quotepath=off ls-files --others --exclude-standard | LC_ALL=C sort; }
show_tail() { tail -n 15 "$out" | sed 's/^/    /' >&2; }

# The test and the timeout watchdog each run in their own process group, so a
# signal or timeout stops the whole test tree. The watchdog is stopped with KILL:
# Bash 5.0-5.3.11 can drop a TERM sent to a subshell that was just forked, and the
# watchdog then reports a timeout for a test that ended long ago.
kill_child() {
    if [ -n "$watchdog" ]; then
        kill -KILL -- "-$watchdog" 2>/dev/null || kill -KILL "$watchdog" 2>/dev/null || true
        wait "$watchdog" 2>/dev/null || true
        watchdog=""
    fi
    [ -n "$child" ] || return 0
    kill -TERM -- "-$child" 2>/dev/null || kill -TERM "$child" 2>/dev/null || true
    kill -KILL -- "-$child" 2>/dev/null || kill -KILL "$child" 2>/dev/null || true
    wait "$child" 2>/dev/null || true
    child=""
}

run_test() {
    local timeout_flag="$work/timed_out"
    rm -f "$timeout_flag"
    set -m
    (
        trap - INT TERM HUP
        exec bash -c "$test_cmd"
    ) >"$out" 2>&1 </dev/null &
    child=$!
    if [ "$timeout_secs" -gt 0 ]; then
        (
            sleep "$timeout_secs" || exit 0
            # A test that already ended did not time out, even when a busy host
            # kept the parent from stopping this timer in time. Ask ps first: the
            # parent can reap the child meanwhile, and only kill -0 sees that.
            case "$(ps -o stat= -p "$child" 2>/dev/null || true)" in *Z*) exit 0 ;; esac
            kill -0 "$child" 2>/dev/null || exit 0
            : >"$timeout_flag"
            kill -TERM -- "-$child" 2>/dev/null || kill -TERM "$child" 2>/dev/null || true
            sleep 1 || true
            kill -KILL -- "-$child" 2>/dev/null || kill -KILL "$child" 2>/dev/null || true
        ) >/dev/null 2>&1 </dev/null &
        watchdog=$!
    fi
    set +m
    rc=0
    wait "$child" || rc=$?
    if [ -n "$watchdog" ]; then
        kill -KILL -- "-$watchdog" 2>/dev/null || kill -KILL "$watchdog" 2>/dev/null || true
        wait "$watchdog" 2>/dev/null || true
        watchdog=""
    fi
    if [ -f "$timeout_flag" ]; then
        # The test leader may exit on TERM and leave a child that ignores it.
        kill -KILL -- "-$child" 2>/dev/null || true
        echo "negative-control: timed out after ${timeout_secs}s (killed process group, exit 124)" >>"$out"
        rc=124
    fi
    child=""
}

on_signal() {
    echo "negative-control: interrupted, restoring" >&2
    exit "$1"
}

# Idempotent: a second call finds nothing left to do. Signals are ignored while
# it runs so a second Ctrl-C cannot leave the break in place.
restore() {
    trap '' INT TERM HUP
    kill_child
    local f
    local to_restore=() stuck=()
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        if git cat-file -e "HEAD:$f" 2>/dev/null; then
            to_restore+=("$f")
        else
            stuck+=("$f")
        fi
    done <<EOF
$(tracked_changes)
EOF
    if [ "${#to_restore[@]}" -gt 0 ]; then
        git checkout -q HEAD -- "${to_restore[@]}" || {
            echo "negative-control: git checkout failed for: ${to_restore[*]}" >&2
            restore_failed=1
        }
    fi
    if [ "${#stuck[@]}" -gt 0 ]; then
        echo "negative-control: not in HEAD, left in place: ${stuck[*]}" >&2
        restore_failed=1
    fi
    if [ "$mutating" -eq 1 ] && [ "$created_known" -eq 0 ]; then
        echo "negative-control: stopped while the mutation ran; untracked files it may have created were left alone" >&2
        mutating=0
    fi
    if [ -s "$created" ]; then
        untracked_files >"$work/now"
        LC_ALL=C comm -12 "$created" "$work/now" >"$work/remove"
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            rm -f -- "$f"
        done <"$work/remove"
        : >"$created"
    fi
    trap 'on_signal 130' INT
    trap 'on_signal 143' TERM
    trap 'on_signal 129' HUP
}

cleanup() {
    local status=$?
    if [ -n "${BASHPID:-}" ] && [ "$BASHPID" != "$$" ]; then
        return 0
    fi
    if [ "${BASH_SUBSHELL:-0}" -ne "$main_subshell" ]; then
        return 0
    fi
    restore
    case "$work" in
    */negative-control.*) rm -rf "$work" ;;
    esac
    if [ "$status" -eq 0 ] && [ "$restore_failed" -ne 0 ]; then
        status=1
    fi
    exit "$status"
}

die() {
    echo "negative-control: $1" >&2
    exit 1
}

# Register signal traps before EXIT so bash records SIG_DFL (not
# termsig_sighandler) as their original disposition; unpatched bash 5.0-5.3.11
# (Savannah bug 67745 / bash53-012) otherwise runs cleanup in a killed subshell.
trap 'on_signal 130' INT
trap 'on_signal 143' TERM
trap 'on_signal 129' HUP
trap cleanup EXIT

echo "negative-control: 1/4 test before the change" >&2
run_test
if [ "$rc" -eq 124 ]; then
    show_tail
    echo "negative-control: timed out after ${timeout_secs}s before the change, nothing was mutated" >&2
    exit 124
fi
if [ "$rc" -ne 0 ]; then
    show_tail
    die "the test is not green before the change, nothing was mutated"
fi
if [ -n "$(tracked_changes)" ]; then
    die "the test changed tracked files by itself, so a mutation cannot be told apart; restored"
fi

untracked_files >"$work/before"
mutating=1
mutate_rc=0
(bash -c "$mutate_cmd") >"$work/mutate-out" 2>&1 || mutate_rc=$?
untracked_files >"$work/after"
LC_ALL=C comm -13 "$work/before" "$work/after" >"$created"
created_known=1
if [ "$mutate_rc" -ne 0 ]; then
    tail -n 15 "$work/mutate-out" | sed 's/^/    /' >&2
    die "the mutate command failed with exit $mutate_rc; restored"
fi
changed="$(tracked_changes)"
if [ -z "$changed" ]; then
    die "the mutation changed nothing"
fi
changed_line="$(printf '%s\n' "$changed" | paste -sd, - | sed 's/,/, /g')"

echo "negative-control: 2/4 test with the break in place (changed: $changed_line)" >&2
run_test
red_rc="$rc"
if [ "$red_rc" -eq 0 ]; then
    show_tail
    die "the test stayed green with the break in place: the test does not cover it; restored"
fi
tail -n 15 "$out" >"$work/red-tail"

echo "negative-control: 3/4 restore" >&2
restore
if [ -n "$(tracked_changes)" ] || [ "$restore_failed" -ne 0 ]; then
    die "the tree is not restored"
fi

echo "negative-control: 4/4 test after the restore" >&2
run_test
if [ "$rc" -eq 124 ]; then
    show_tail
    echo "negative-control: timed out after ${timeout_secs}s after the restore" >&2
    exit 124
fi
if [ "$rc" -ne 0 ]; then
    show_tail
    die "the test is not green after the restore"
fi
restore
if [ "$restore_failed" -ne 0 ]; then
    die "the tree is not restored"
fi

echo "Command: $test_cmd"
echo "Exit: $red_rc"
echo "Output:"
cat "$work/red-tail"
echo "Verdict: RED, as expected"
echo
echo "Broke: $mutate_cmd (changed: $changed_line). Restored with git checkout; the tree is clean and the test is green again (exit 0)."
