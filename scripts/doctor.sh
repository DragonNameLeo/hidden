#!/usr/bin/env bash
# doctor.sh - is this machine ready to work in this repo? (BLD-07)
#
#   bash scripts/doctor.sh          check, print one fix line per failure
#   bash scripts/doctor.sh --fix    also turn the git hooks on (core.hooksPath, exec bit)
#   bash scripts/doctor.sh --test-host [--lock PATH] [--require-network] [--net-url URL]
#   bash scripts/doctor.sh --help
#
# Checks: git, bash, gh installed; gh signed in; core.hooksPath is .githooks;
# every file in .githooks is executable. Only the hooks can be fixed here: the
# rest needs a tool installed or a sign-in, so the fix line names the command.
# --fix keeps a previous core.hooksPath (a global hooks folder, say) in the
# repo-local repokit.chainedHooksPath: the repokit hooks call it first, so a
# global hook is never silently dropped. When kit.toml resolves to
# agent_files = "local" and the local agent files are absent, it prints one
# "warn" line with the fix; a warning never changes the exit code. Exit 0 all
# clear, 1 at least one failure, 2 bad usage.
#
# --test-host is a read-only preflight before a verification run. It reports a
# blocked host as an "environment" problem, never as a product test failure, so a
# loop stops at once instead of spending fix rounds. It checks: the tools the repo
# declares (.tool-versions, plus git, bash and the stack binaries found in the
# checkout; presence only, no version match); the shared test lock through
# scripts/test-lock.sh --status (never taken, never broken; --lock PATH picks
# the lock folder); a writable temp folder; the network, only with
# --require-network or --net-url URL (default https://github.com); a macOS auth
# dialog that is open (a SecurityAgent process; "skipped" off macOS or without
# pgrep). Exit 0 ready, 1 environment blocked, 2 bad usage. Test seams:
# REPOKIT_DOCTOR_OS and REPOKIT_DOCTOR_DIALOG_PROCS.
set -uo pipefail

fix=0
test_host=0
require_net=0
net_url=""
lock_path=""
while [ "$#" -gt 0 ]; do
    case "$1" in
    -h | --help)
        awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
        exit 0
        ;;
    --fix) fix=1 ;;
    --test-host) test_host=1 ;;
    --require-network) require_net=1 ;;
    --net-url | --lock)
        if [ "$#" -lt 2 ] || [ -z "$2" ]; then
            echo "doctor: $1 needs a value" >&2
            exit 2
        fi
        case "$2" in
        -h | --*)
            echo "doctor: $1 needs a value" >&2
            exit 2
            ;;
        esac
        if [ "$1" = "--lock" ]; then lock_path="$2"; else net_url="$2"; fi
        shift
        ;;
    --net-url=* | --lock=*)
        if [ -z "${1#*=}" ]; then
            echo "doctor: ${1%%=*} needs a value" >&2
            exit 2
        fi
        if [ "${1%%=*}" = "--lock" ]; then lock_path="${1#*=}"; else net_url="${1#*=}"; fi
        ;;
    *)
        echo "doctor: unknown option $1" >&2
        exit 2
        ;;
    esac
    shift
done
if [ "$test_host" -eq 0 ] && { [ "$require_net" -eq 1 ] || [ -n "$net_url" ] || [ -n "$lock_path" ]; }; then
    echo "doctor: --lock, --net-url and --require-network go with --test-host" >&2
    exit 2
fi
if [ "$test_host" -eq 1 ] && [ "$fix" -eq 1 ]; then
    echo "doctor: --fix repairs hooks; it does not go with --test-host" >&2
    exit 2
fi
# The whole value is checked: a scheme, a host, no space or control character
# (a newline would forge a line of the report).
case "$net_url" in
"") ;;
*[[:space:]]* | *[[:cntrl:]]*)
    echo "doctor: --net-url must not hold a space or control character" >&2
    exit 2
    ;;
http://* | https://*)
    net_rest="${net_url#*://}"
    net_host="${net_rest%%[/?#]*}"
    net_host="${net_host##*@}"
    if [ -z "$net_host" ]; then
        echo "doctor: --net-url needs a host after the scheme" >&2
        exit 2
    fi
    ;;
*)
    echo "doctor: --net-url must start with http:// or https://" >&2
    exit 2
    ;;
esac

fails=0
ok() { printf 'ok    %s\n' "$1"; }
bad() { # bad <what is wrong> <fix command>
    printf 'FAIL  %s\n      Fix: %s\n' "$1" "$2"
    fails=$((fails + 1))
}
# canon_dir <dir> - canonical path of an existing directory (~ expanded), empty otherwise.
canon_dir() {
    local d="$1"
    # The literal ~/ is what we match; quoting it stops the case pattern
    # itself from tilde-expanding to $HOME.
    # shellcheck disable=SC2088 # match literal ~/ prefix without tilde-expanding the pattern
    case "$d" in "~/"*) d="$HOME/${d#\~/}" ;; esac
    if [ -d "$d" ]; then (cd "$d" && pwd -P); fi
}
# hooks_is_ours <dir> - the value is the .githooks folder of one of THIS
# repo's checkouts (main or a linked worktree): chaining it would loop. A
# global folder elsewhere, even one named .githooks, is not ours.
hooks_is_ours() {
    local d="$1" c line w
    c="$(canon_dir "$d")"
    [ -n "$c" ] || return 1
    while IFS= read -r line; do
        case "$line" in
        "worktree "*)
            w="${line#worktree }"
            if [ -d "$w/.githooks" ] && [ "$(cd "$w/.githooks" 2>/dev/null && pwd -P)" = "$c" ]; then
                return 0
            fi
            ;;
        esac
    done <<WTEOF
$(git -C "$root" worktree list --porcelain 2>/dev/null)
WTEOF
    return 1
}

# toml_str <file> <key> - a string key at the top level or in the [repo] table.
toml_str() {
    [ -f "$1" ] || return 0
    awk -v key="$2" '
        /^[[:space:]]*\[/ { table = $0; sub(/#.*/, "", table); gsub(/[^A-Za-z0-9_.-]/, "", table); next }
        (table == "" || table == "repo") && $0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
            sub(/^[^=]*=[[:space:]]*["\047]/, ""); sub(/["\047].*/, ""); print; exit
        }
    ' "$1"
}
# agent_files_mode <root> - "local" or "committed", resolved as repokit does:
# the key in kit.toml (or repokit.toml), else the profile default. A preset
# cannot set it.
agent_files_mode() {
    local cfg="$1/kit.toml" mode
    if [ -f "$1/repokit.toml" ] && ! grep -Eqs '^[[:space:]]*\[\[?repo[].]' "$cfg"; then
        cfg="$1/repokit.toml"
    fi
    mode="$(toml_str "$cfg" agent_files)"
    if [ -z "$mode" ]; then
        if [ "$(toml_str "$cfg" profile)" = "public-app" ]; then mode=local; else mode=committed; fi
    fi
    echo "$mode"
}

# --- --test-host: environment preflight (read-only) ---------------------------
th_fails=0
th_line() { printf '%-8s %s: %s\n' "$1" "$2" "$3"; }
th_block() { # th_block <id> <what is blocked> <fix>
    th_line blocked "$1" "$2"
    printf '         Fix: %s\n' "$3"
    th_fails=$((th_fails + 1))
}
# th_binary <declared tool name> - the binary that tool puts on PATH.
th_binary() {
    case "$1" in
    golang) echo go ;;
    nodejs) echo node ;;
    python) echo python3 ;;
    rust) echo cargo ;;
    *) echo "$1" ;;
    esac
}

th_tools() {
    local root="$1" want=" git bash " line name bin pat missing="" have=""
    if [ -f "$root/.tool-versions" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line//$'\r'/}"
            line="${line%%#*}"
            read -r name _ <<<"$line"
            [ -n "$name" ] || continue
            bin="$(th_binary "$name")"
            pat=" $bin "
            case "$want" in *"$pat"*) ;; *) want="$want$bin " ;; esac
        done <"$root/.tool-versions"
    fi
    [ -f "$root/go.mod" ] && case "$want" in *" go "*) ;; *) want="${want}go " ;; esac
    [ -f "$root/package.json" ] && case "$want" in *" node "*) ;; *) want="${want}node " ;; esac
    [ -f "$root/Cargo.toml" ] && case "$want" in *" cargo "*) ;; *) want="${want}cargo " ;; esac
    if [ -f "$root/pyproject.toml" ] || [ -f "$root/requirements.txt" ]; then
        case "$want" in *" python3 "*) ;; *) want="${want}python3 " ;; esac
    fi
    set -f # a name from .tool-versions is never a pathname pattern
    for bin in $want; do
        if command -v "$bin" >/dev/null 2>&1; then have="$have $bin"; else missing="$missing $bin"; fi
    done
    set +f
    if [ -n "$missing" ]; then
        th_block tools "missing:$missing" "install${missing} (the repo declares or builds with them), then run this again"
    else
        th_line ok tools "${have# }"
    fi
}

th_lock() {
    local root="$1" self_dir script out rc detail
    self_dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd -P)"
    script=""
    if [ -f "$root/scripts/test-lock.sh" ]; then
        script="$root/scripts/test-lock.sh"
    elif [ -f "$self_dir/test-lock.sh" ]; then
        script="$self_dir/test-lock.sh"
    fi
    if [ -z "$script" ]; then
        th_line skipped lock "no scripts/test-lock.sh in this checkout"
        return
    fi
    if [ -n "$lock_path" ]; then
        out="$("${BASH:-bash}" "$script" --lock "$lock_path" --status 2>&1)"
    else
        out="$("${BASH:-bash}" "$script" --status 2>&1)"
    fi
    rc=$?
    detail="$(printf '%s\n' "$out" | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
    case "$rc" in
    0) th_line ok lock "$(printf '%s\n' "$out" | head -n 1)" ;;
    75) th_block lock "$detail" "wait for the holder to finish, or queue with: bash scripts/test-lock.sh --wait 600 -- <command>. Never kill the holder or delete the lock folder" ;;
    *) th_block lock "test-lock.sh --status exited $rc: $detail" "run: bash scripts/test-lock.sh --status" ;;
    esac
}

th_tmpdir() {
    local tmp="${TMPDIR:-/tmp}" probe
    tmp="${tmp%/}"
    [ -n "$tmp" ] || tmp="/"
    if [ ! -d "$tmp" ]; then
        th_block tmpdir "$tmp is not a folder" "set TMPDIR to a writable folder"
    elif probe="$(mktemp -d "$tmp/repokit-doctor.XXXXXX" 2>/dev/null)"; then
        rmdir "$probe" 2>/dev/null
        th_line ok tmpdir "$tmp is writable"
    else
        th_block tmpdir "$tmp is not writable" "set TMPDIR to a writable folder, or fix the permissions of $tmp"
    fi
}

th_network() {
    local url="${net_url:-https://github.com}"
    if [ "$require_net" -eq 0 ] && [ -z "$net_url" ]; then
        th_line skipped network "not requested (pass --require-network or --net-url URL)"
    elif ! command -v curl >/dev/null 2>&1; then
        th_block network "curl is not installed, so $url cannot be probed" "install curl, or drop the network request"
    elif curl -sS -I -g -o /dev/null -m 5 -- "$url" 2>/dev/null; then
        th_line ok network "$url answered"
    else
        th_block network "$url did not answer (5 second limit)" "check the network, proxy or VPN of this host, then run this again"
    fi
}

th_dialogs() {
    local os="${REPOKIT_DOCTOR_OS:-$(uname -s 2>/dev/null)}" procs found="" p
    if [ "$os" != "Darwin" ]; then
        th_line skipped dialogs "not macOS"
    elif ! command -v pgrep >/dev/null 2>&1; then
        th_line skipped dialogs "pgrep is not installed"
    else
        procs="${REPOKIT_DOCTOR_DIALOG_PROCS:-SecurityAgent}"
        set -f
        for p in $procs; do
            if pgrep -x -- "$p" >/dev/null 2>&1; then found="$found $p"; fi
        done
        set +f
        if [ -n "$found" ]; then
            th_block dialogs "a system dialog is open (process:$found)" "answer or dismiss the dialog on this host's screen, then run this again"
        else
            th_line ok dialogs "no auth dialog process"
        fi
    fi
}

if [ "$test_host" -eq 1 ]; then
    th_root="$(git rev-parse --show-toplevel 2>/dev/null || pwd -P)"
    th_tools "$th_root"
    th_lock "$th_root"
    th_tmpdir
    th_network
    th_dialogs
    if [ "$th_fails" -ne 0 ]; then
        echo "doctor: environment blocked ($th_fails): a host problem, not a product test failure; fix it before running tests"
        exit 1
    fi
    echo "doctor: test host ready"
    exit 0
fi

if command -v git >/dev/null 2>&1; then
    ok "git $(git --version | awk '{print $3}')"
else
    bad "git is not installed" "install git (macOS: xcode-select --install; Debian: sudo apt install git)"
fi

ok "bash ${BASH_VERSION%%(*}"

if command -v gh >/dev/null 2>&1; then
    ok "gh $(gh --version | awk 'NR==1 {print $3}')"
    if gh auth status >/dev/null 2>&1; then
        ok "gh is signed in"
    else
        bad "gh is not signed in" "gh auth login"
    fi
else
    bad "gh is not installed" "install the GitHub CLI (macOS: brew install gh; other systems: https://cli.github.com)"
fi

if ! command -v git >/dev/null 2>&1 || ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    bad "this folder is not inside a git repo, so the hooks cannot be checked" "cd into the repo, then run this again"
elif [ ! -d "$root/.githooks" ]; then
    bad "$root/.githooks does not exist, so there are no git hooks (BLD-07)" "repokit init, or copy .githooks/ from the Repokit harness"
else
    path="$(git -C "$root" config --get core.hooksPath 2>/dev/null || true)"
    if [ "$path" != ".githooks" ] && [ "$fix" -eq 1 ]; then
        if [ -n "$path" ] && ! hooks_is_ours "$path"; then
            # Keep the previous hooksPath for the repokit hooks to call first.
            # This repo's own .githooks is never chained, and a chained path
            # already recorded is kept.
            chained="$(git -C "$root" config --local --get repokit.chainedHooksPath 2>/dev/null || true)"
            if [ -z "$chained" ] || hooks_is_ours "$chained"; then
                git -C "$root" config --local repokit.chainedHooksPath "$path"
                chained="$path"
            fi
            printf 'note  global hooks at %s still run: recorded in repokit.chainedHooksPath, each .githooks hook calls them first\n' "$chained"
        fi
        git -C "$root" config core.hooksPath .githooks && path=".githooks"
    fi
    if [ "$path" = ".githooks" ]; then
        ok "core.hooksPath is .githooks"
    else
        bad "core.hooksPath is '${path:-unset}', not .githooks, so git runs no hooks here (BLD-07)" "bash scripts/doctor.sh --fix   (or: git config core.hooksPath .githooks)"
    fi
    for hook in "$root"/.githooks/*; do
        [ -f "$hook" ] || continue
        if [ ! -x "$hook" ] && [ "$fix" -eq 1 ]; then chmod +x "$hook"; fi
        if [ -x "$hook" ]; then
            ok "hook $(basename "$hook") is executable"
        else
            bad "hook $(basename "$hook") is not executable, so git skips it (BLD-07)" "bash scripts/doctor.sh --fix   (or: chmod +x .githooks/$(basename "$hook"))"
        fi
    done
fi

# A clone of a local-mode repo has no skills or command guard until repokit
# writes them. A warning only: a contributor without repokit still passes.
if [ -n "${root:-}" ] && [ ! -e "$root/.claude/settings.json" ] &&
    [ ! -e "$root/.claude/skills/ship-pr/SKILL.md" ] && [ ! -e "$root/.gemini/settings.json" ] &&
    [ "$(agent_files_mode "$root")" = "local" ]; then
    printf 'warn  %s\n      Fix: %s\n' "the local agent files (skills, command guard, Gemini settings) are absent: git does not carry them" "brew install consolelabs/tap/repokit && repokit sync"
fi

if [ "$fails" -ne 0 ]; then
    echo "doctor: $fails failed"
    exit 1
fi
echo "doctor: all clear"
