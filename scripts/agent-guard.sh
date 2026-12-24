#!/usr/bin/env bash
# agent-guard.sh - PreToolUse hook for the shell tool of Claude Code, Codex CLI,
# Gemini CLI and Antigravity. It stops three wrong actions at the moment they
# happen and says what to do instead.
#
#   1. a bare `gh pr merge`            -> merge with: bash scripts/pr-merge.sh <number>
#   2. `git push` that targets main    -> push a branch and open a PR
#      (also --all, --mirror, --branches or a prefix of one, the : refspec,
#      a * refspec that can match main, and a push with no refspec from a
#      branch whose upstream is main)
#   3. `git commit` while on main      -> create a branch first
# (main means main or master; rule BLD-03 in AGENTS.md)
#
# Wired per agent: .claude/settings.json, .codex/hooks.json, .gemini/settings.json
# pass --agent claude|codex|gemini. The agent sends the hook JSON on stdin
# (command, cwd) and treats exit 2 as "block", with stderr shown to the agent.
# Antigravity fails open on every non-zero exit, so --agent antigravity refuses
# with exit 0 and {"decision":"deny","reason":"..."} on stdout. Gemini CLI and
# Antigravity read stdout as one JSON object ({} to allow). Exit 0 allows.
#
# Explicit wiring (--agent) fails closed: unreadable input, a payload that lost
# its command field, or no JSON parser is a refusal. The legacy unflagged wiring
# of an adopter's .claude/settings.json keeps failing open: any such failure
# allows, so a broken guard never traps a session.
#
# JSON is read with jq when present, else python3 (neither: legacy wiring allows
# with a note, explicit wiring refuses). Nothing else is needed: no network, and
# no git call unless the command contains the word commit or push. Payloads over
# 4 MiB are unreadable input.
#
# A branch change earlier in the same command counts for the later parts, per work
# tree: `git switch main && git commit` is blocked, a file restore such as
# `git checkout main README.md` changes nothing, and `git -C other switch feat`
# says nothing about this work tree.
#
# Limits: this is text matching on the command line, not a shell parser. It
# splits on && || ; | and newlines outside quotes, skips heredoc bodies, and
# judges the first word of each part, so `echo "gh pr merge"` and `rg 'git push'`
# pass. It also looks inside `bash -c` and `eval`. It cannot see a command built
# from variables or a script that runs git itself. CI (`pr-shape`) is the second
# line; a check on the PR catches what a text match misses.

# Dual mode: a trusted repokit binary does this job in Go (stdlib JSON, no jq or
# python3). REPOKIT_FORCE_BASH=1 keeps the Bash fallback below for tests and
# hosts without repokit. The binary must live outside the physical repo root and
# print exactly the contract number of this script; any other repokit (older,
# newer, or inside the repo) is never run, and this body handles every adapter
# this bundle wires.
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ] && rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" agent-guard --help </dev/null 2>/dev/null | grep -qx 'agent-guard contract: 1'; then
    exec "$rk" agent-guard "$@"
fi

set -o pipefail

# ---- output shapes ----

agent="" # the --agent flag; empty is the legacy wiring
eff="claude" # the adapter whose output shape is used
want_json=0
agent_set=0 # --agent was given, even with an empty value
raw_antigravity=0

json_str() { # json_str <text>: the text as one JSON string literal
    local t="$1"
    t="$(printf '%s' "$t" | tr -d '\000-\011\013-\037')"
    t="${t//\\/\\\\}"
    t="${t//\"/\\\"}"
    t="${t//$'\n'/\\n}"
    printf '"%s"' "$t"
}

json_deny() { # json_deny <reason>: the refusal Antigravity enforces (exit 0)
    printf '{"decision":"deny","reason":%s}\n' "$(json_str "$1")"
    exit 0
}

allow_out() { # the allow shape of the adapter: Gemini CLI and Antigravity need one JSON object
    case "$eff" in gemini | antigravity) printf '{}\n' ;; esac
}

block() { # block <rule> <fix>: refuse a command
    if [ "$eff" = antigravity ]; then json_deny "$1 Fix: $2"; fi
    printf 'agent-guard: %s\nFix: %s\n' "$1" "$2" >&2
    exit 2
}

deny_fault() { # deny_fault <reason> [<fix>]: refuse on explicit wiring
    if [ "$eff" = antigravity ]; then
        if [ -n "${2:-}" ]; then json_deny "$1 Fix: $2"; fi
        json_deny "$1"
    fi
    printf '%s\n' "$1" >&2
    [ -z "${2:-}" ] || printf 'Fix: %s\n' "$2" >&2
    exit 2
}

note_allow() { # note_allow <stderr note>: legacy wiring could not judge, so allow
    printf '%s\n' "$1" >&2
    allow_out
    exit 0
}

usage_error() { # usage_error <problem>
    if [ "$raw_antigravity" -eq 1 ]; then json_deny "agent-guard: $1"; fi
    echo "agent-guard: $1" >&2
    exit 2
}

# ---- FLAGS (read before stdin) ----

prev=""
for a in "$@"; do
    if [ "$a" = "--agent=antigravity" ] || { [ "$prev" = "--agent" ] && [ "$a" = "antigravity" ]; }; then
        raw_antigravity=1
    fi
    prev="$a"
done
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
    --json) want_json=1 ;;
    -*) usage_error "unknown flag $1" ;;
    *) usage_error "agent-guard takes no argument, got \"$1\"" ;;
    esac
    shift
done
# An empty --agent is not the legacy wiring: it is a usage error.
if [ "$agent_set" -eq 1 ] && [ -z "$agent" ]; then usage_error "--agent needs a value"; fi
if [ -n "$agent" ]; then
    case "$agent" in
    claude | codex | gemini | antigravity) eff="$agent" ;;
    *) usage_error "unknown --agent \"$agent\" (agents: claude, codex, gemini, antigravity)" ;;
    esac
    if [ "$want_json" -eq 1 ]; then
        case "$agent" in
        gemini | antigravity) usage_error "--json is not allowed with --agent $agent: its stdout holds one JSON object" ;;
        esac
    fi
fi

# ---- READ_STDIN (4 MiB cap) ----

input="$(head -c 4194305; printf x)"
input="${input%x}"
too_big=0
# Characters never outnumber bytes and a character is at most 4 bytes, so count
# bytes only when the character count is already past a quarter of the cap.
if [ "${#input}" -gt 4194304 ]; then
    too_big=1
elif [ "${#input}" -gt 1048576 ] && [ "$(printf '%s' "$input" | wc -c | tr -d ' ')" -gt 4194304 ]; then
    too_big=1
fi

fault() { # fault <reason>: INPUT_FAULT
    if [ -n "$agent" ]; then deny_fault "agent-guard: $1"; fi
    note_allow "agent-guard: $1, allowing"
}

[ "$too_big" -eq 0 ] || fault "could not read the hook input"

# ---- PARSE_JSON, DETECT_ADAPTER, EXTRACT_COMMAND ----
# One answer of up to four lines: STATUS, adapter, directory or field, command
# (the rest of the text). STATUS is FAULT, UNKNOWN, DRIFT, ALLOW or RUN.

# shellcheck disable=SC2016 # the jq program uses $names that the shell must not expand
jq_program='
def s: if type == "string" then . else "" end;
def obj: type == "object";
def esc: gsub("\\\\"; "\\\\") | gsub("\n"; "\\n") | gsub("\r"; "\\r");
def out($st; $ag; $x; $c): [$st, $ag, ($x | esc), $c] | join("\n");
def gdir($dp; $cwd; $proj):
    if $dp == "" then $cwd
    elif ($dp | startswith("/")) then $dp
    else ((if $proj != "" then $proj else $cwd end) as $b | if $b == "" then $dp else $b + "/" + $dp end) end;
if (length != 1) or (.[0] | obj | not) then "FAULT"
else .[0] as $d
| (if $agent != "" then $agent
   elif ($d.toolCall | obj) then "antigravity"
   elif ($d.hook_event_name | s) == "BeforeTool" then "gemini"
   elif ($d.tool_input | obj) then "claude"
   else "" end) as $ag
| if $ag == "" then "UNKNOWN"
  else
    (if $agent == "" then ""
     elif $ag == "antigravity" then
       (if ($d.hookEventName | s) != "PreToolUse" then "hookEventName"
        elif ($d.toolCall | obj | not) then "toolCall"
        elif ($d.toolCall.name | type) != "string" then "toolCall.name"
        else "" end)
     elif $ag == "gemini" and ($d.hook_event_name | s) != "BeforeTool" then "hook_event_name"
     elif ($d.tool_input | obj | not) then "tool_input"
     else "" end) as $mis
    | if $mis != "" then out("DRIFT"; $ag; $mis; "")
      elif $ag == "antigravity" then
        $d.toolCall as $c
        | (if ($c.args | obj) then $c.args else {} end) as $a
        | if ($c.name | s) != "run_command" then out("ALLOW"; $ag; ""; "")
          elif ($a.CommandLine | type) != "string" then out("DRIFT"; $ag; "toolCall.args.CommandLine"; "")
          elif $a.CommandLine == "" then out("ALLOW"; $ag; ""; "")
          else out("RUN"; $ag; (if ($a.Cwd | s) != "" then $a.Cwd else ($d.cwd | s) end); $a.CommandLine) end
      else
        (if ($d.tool_input | obj) then $d.tool_input else {} end) as $in
        | (if ($d | has("tool_name")) then
             (if ($d.tool_name | type) != "string" then "DRIFT"
              elif $d.tool_name != (if $ag == "gemini" then "run_shell_command" else "Bash" end) then "ALLOW"
              else "" end)
           else "" end) as $tn
        | if $tn == "DRIFT" then out("DRIFT"; $ag; "tool_name"; "")
          elif $tn == "ALLOW" then out("ALLOW"; $ag; ""; "")
          elif ($in.command | type) != "string" then out("DRIFT"; $ag; "tool_input.command"; "")
          elif $in.command == "" then out("ALLOW"; $ag; ""; "")
          else out("RUN"; $ag; (if $ag == "gemini" then gdir(($in.dir_path | s); ($d.cwd | s); $proj) else ($d.cwd | s) end); $in.command) end
      end
  end
end'

py_program='import json, sys
agent, proj = sys.argv[1], sys.argv[2]
def s(v): return v if isinstance(v, str) else ""
def obj(v): return isinstance(v, dict)
def esc(v): return v.replace("\\", "\\\\").replace("\n", "\\n").replace("\r", "\\r")
def out(st, ag="", x="", c=""): sys.stdout.write("\n".join([st, ag, esc(x), c]))
def gdir(dp, cwd):
    if dp == "": return cwd
    if dp.startswith("/"): return dp
    b = proj if proj != "" else cwd
    return dp if b == "" else b + "/" + dp
try:
    d = json.loads(sys.stdin.read())
except Exception:
    d = None
if not obj(d):
    sys.exit(out("FAULT"))
if agent != "": ag = agent
elif obj(d.get("toolCall")): ag = "antigravity"
elif s(d.get("hook_event_name")) == "BeforeTool": ag = "gemini"
elif obj(d.get("tool_input")): ag = "claude"
else: ag = ""
if ag == "": sys.exit(out("UNKNOWN"))
mis = ""
if agent != "":
    if ag == "antigravity":
        if s(d.get("hookEventName")) != "PreToolUse": mis = "hookEventName"
        elif not obj(d.get("toolCall")): mis = "toolCall"
        elif not isinstance(d["toolCall"].get("name"), str): mis = "toolCall.name"
    elif ag == "gemini" and s(d.get("hook_event_name")) != "BeforeTool": mis = "hook_event_name"
    elif not obj(d.get("tool_input")): mis = "tool_input"
if mis != "": sys.exit(out("DRIFT", ag, mis))
if ag == "antigravity":
    c = d["toolCall"]
    a = c.get("args") if obj(c.get("args")) else {}
    if s(c.get("name")) != "run_command": sys.exit(out("ALLOW", ag))
    cl = a.get("CommandLine")
    if not isinstance(cl, str): sys.exit(out("DRIFT", ag, "toolCall.args.CommandLine"))
    if cl == "": sys.exit(out("ALLOW", ag))
    cwd = s(a.get("Cwd")) or s(d.get("cwd"))
    sys.exit(out("RUN", ag, cwd, cl))
inp = d["tool_input"] if obj(d.get("tool_input")) else {}
if "tool_name" in d:
    if not isinstance(d["tool_name"], str): sys.exit(out("DRIFT", ag, "tool_name"))
    if d["tool_name"] != ("run_shell_command" if ag == "gemini" else "Bash"): sys.exit(out("ALLOW", ag))
cmd = inp.get("command")
if not isinstance(cmd, str): sys.exit(out("DRIFT", ag, "tool_input.command"))
if cmd == "": sys.exit(out("ALLOW", ag))
cwd = s(d.get("cwd"))
if ag == "gemini": cwd = gdir(s(inp.get("dir_path")), cwd)
sys.exit(out("RUN", ag, cwd, cmd))'

parsed=""
if command -v jq >/dev/null 2>&1; then
    parsed="$(printf '%s' "$input" | jq -rs --arg agent "$agent" --arg proj "${GEMINI_PROJECT_DIR:-}" "$jq_program" 2>/dev/null)" || parsed="FAULT"
elif command -v python3 >/dev/null 2>&1; then
    parsed="$(printf '%s' "$input" | python3 -c "$py_program" "$agent" "${GEMINI_PROJECT_DIR:-}" 2>/dev/null)" || parsed="FAULT"
elif [ -n "$agent" ]; then
    deny_fault "agent-guard: neither jq nor python3 is installed, so the guard cannot read the hook input" "install jq, or put repokit on PATH"
else
    echo "agent-guard: neither jq nor python3 is installed, so the guard is off" >&2
    exit 0
fi
[ -n "$parsed" ] || parsed="FAULT"

status="${parsed%%
*}"
cwd="" cmd="" field=""
if [ "$status" != "$parsed" ]; then
    rest="${parsed#*
}"
    [ -z "$agent" ] && eff="${rest%%
*}"
    rest="${rest#*
}"
    field="${rest%%
*}"
    cmd="${rest#*
}"
    # The directory travels escaped (\\, \n, \r), so a newline in it cannot become
    # part of the command; decode it here, keeping a trailing newline.
    cwd="$(printf '%b' "$field"; printf x)"
    cwd="${cwd%x}"
fi

case "$status" in
FAULT) fault "could not read the hook input" ;;
UNKNOWN) note_allow "agent-guard: unknown hook payload, allowing" ;;
ALLOW)
    allow_out
    exit 0
    ;;
DRIFT)
    if [ -n "$agent" ]; then deny_fault "agent-guard: $eff payload has no $field (schema changed?)"; fi
    note_allow "agent-guard: payload has no $field, allowing"
    ;;
RUN) ;;
*) fault "could not read the hook input" ;;
esac

# Fast path: most commands never mention gh, git or a shell string.
case "$cmd" in
*gh* | *git* | *" -c"* | *eval*) ;;
*)
    allow_out
    exit 0
    ;;
esac

eff_dir="${cwd:-$PWD}"
switches="" # one line per branch change in this command: <git dir><tab><branch>
depth=0

# One part per line; separators inside quotes become control characters, so a
# quoted `;` or `&&` does not split. Heredoc bodies are dropped.
split_parts() {
    awk '
    BEGIN { inq = ""; hd = "" }
    function flush() { if (seg ~ /[^ \t]/) print seg; seg = "" }
    {
        if (hd != "") {
            t = $0
            gsub(/^[ \t]+|[ \t]+$/, "", t)
            if (t == hd) hd = ""
            next
        }
        line = $0
        n = length(line)
        pending = ""
        for (i = 1; i <= n; i++) {
            c = substr(line, i, 1)
            if (inq != "") {
                if (c == inq) { inq = ""; seg = seg c }
                else if (inq == "\"" && c == "\\") { seg = seg c substr(line, i + 1, 1); i++ }
                else if (c == ";") seg = seg "\001"
                else if (c == "&") seg = seg "\002"
                else if (c == "|") seg = seg "\003"
                else seg = seg c
                continue
            }
            if (c == "\\") { seg = seg c substr(line, i + 1, 1); i++; continue }
            if (c == "\"" || c == "\047") { inq = c; seg = seg c; continue }
            if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t]/)) break
            if (c == ";" || c == "&" || c == "|") { flush(); continue }
            if (c == "<" && substr(line, i, 2) == "<<" && substr(line, i, 3) != "<<<") {
                j = i + 2
                if (substr(line, j, 1) == "-") j++
                while (substr(line, j, 1) == " ") j++
                q = substr(line, j, 1)
                if (q == "\"" || q == "\047") j++
                w = ""
                while (j <= n && substr(line, j, 1) ~ /[A-Za-z0-9_]/) { w = w substr(line, j, 1); j++ }
                if (w != "") pending = w
                seg = seg "<<"
                i++
                continue
            }
            seg = seg c
        }
        if (inq != "") seg = seg "\004"
        else flush()
        if (pending != "") hd = pending
    }
    END { flush() }'
}

is_main() { [ "$1" = "main" ] || [ "$1" = "master" ]; }

may_match_main() { # may_match_main <refspec destination with a *>
    local m
    for m in main master heads/main heads/master refs/heads/main refs/heads/master; do
        # shellcheck disable=SC2254 # $1 is an intentional refspec glob pattern
        case "$m" in $1) return 0 ;; esac
    done
    return 1
}

tree_key() { # tree_key <dir>: the git dir, one per work tree, else the folder itself
    git -C "$1" rev-parse --absolute-git-dir 2>/dev/null || printf '%s' "$1"
}

switched_to() { # switched_to <dir>: the branches this command moved <dir> to, in order
    local key line
    [ -n "$switches" ] || return 0
    key="$(tree_key "$1")"
    while IFS= read -r line; do
        [ "${line%%$'\t'*}" != "$key" ] || printf '%s\n' "${line#*$'\t'}"
    done <<<"$switches"
}

branch_of() { # branch_of <dir>
    local moved
    moved="$(switched_to "$1")"
    if [ -n "$moved" ]; then
        printf '%s' "${moved##*$'\n'}"
        return
    fi
    git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null || true
}

# earlier_branch <dir> <n>: what @{-n} is when git gets there. The moves of this
# command come first, then the branch of now, then git's own record. A name that
# cannot be found counts as main, so a guess never opens the door.
earlier_branch() {
    local n="$2" ref moved count=0
    moved="$(switched_to "$1")"
    [ -z "$moved" ] || count="$(printf '%s\n' "$moved" | wc -l | tr -d ' ')"
    if [ "$n" -lt "$count" ]; then
        printf '%s\n' "$moved" | sed -n "$((count - n))p"
        return
    elif [ "$count" -gt 0 ] && [ "$n" -eq "$count" ]; then
        ref="$(git -C "$1" symbolic-ref -q HEAD 2>/dev/null)" || ref=""
    else
        ref="$(git -C "$1" rev-parse --symbolic-full-name "@{-$((n - count))}" 2>/dev/null)" || ref=""
    fi
    case "$ref" in
    refs/heads/*) printf '%s' "${ref#refs/heads/}" ;;
    *) printf 'main' ;;
    esac
}

# switch_target <dir> <switch|checkout> <words...>: print the branch the command
# moves to, (detached) for a commit, or nothing when the branch stays: a file
# restore, or no target at all.
switch_target() {
    local dir="$1" sub="$2" a letters letter new="" take="" track=0 detach=0 restore=0 dashes=0 after=0
    shift 2
    local -a ops=()
    for a in "$@"; do
        if [ -n "$take" ]; then
            [ "$take" = "skip" ] || new="$a"
            take=""
            continue
        fi
        if [ "$dashes" -eq 1 ]; then
            after=1
            continue
        fi
        case "$a" in
        --) dashes=1 ;;
        --create=* | --force-create=* | --orphan=*) new="${a#*=}" ;;
        --c | --cr* | --force-c* | --or*) take="new" ;;
        --conflict) take="skip" ;;
        --track | --track=*) track=1 ;;
        --detach) detach=1 ;;
        --patch | --ours | --theirs | --pathspec-from-file*) restore=1 ;;
        --*) ;;
        -) ops+=("$a") ;;
        -*)
            # A group of short flags: the letter that takes a name ends the group.
            letters="${a#-}"
            while [ -n "$letters" ]; do
                letter="${letters%"${letters#?}"}"
                letters="${letters#?}"
                case "$sub$letter" in
                switchc | switchC | checkoutb | checkoutB)
                    if [ -n "$letters" ]; then new="$letters"; else take="new"; fi
                    break
                    ;;
                switcht | checkoutt) track=1 ;;
                switchd | checkoutd) detach=1 ;;
                checkoutp) restore=1 ;;
                esac
            done
            ;;
        *) ops+=("$a") ;;
        esac
    done
    if [ -n "$new" ]; then
        printf '%s' "$new"
        return
    fi
    if [ "$restore" -eq 1 ] || [ "$after" -eq 1 ] || [ "${#ops[@]}" -gt 1 ]; then return; fi
    if [ "${#ops[@]}" -eq 0 ]; then
        [ "$detach" -eq 0 ] || printf '(detached)'
        return
    fi
    local op="${ops[0]}"
    if [ "$detach" -eq 1 ]; then
        printf '(detached)'
    elif [ "$op" = "-" ]; then
        earlier_branch "$dir" 1
    elif [[ "$op" =~ ^@\{-([0-9]+)\}$ ]]; then
        earlier_branch "$dir" "${BASH_REMATCH[1]}"
    elif [ "$track" -eq 1 ]; then
        op="${op#refs/}"
        op="${op#remotes/}"
        printf '%s' "${op#*/}"
    elif [ "$op" = "HEAD" ] || [ "$op" = "@" ]; then
        return
    elif [ "$sub" = "checkout" ] && [ "$dashes" -eq 0 ] &&
        ! git -C "$dir" show-ref --verify -q "refs/heads/$op" 2>/dev/null &&
        git -C "$dir" ls-files --error-unmatch -- "$op" >/dev/null 2>&1; then
        return
    else
        printf '%s' "$op"
    fi
}

resolve_dir() { # resolve_dir <path>: relative to the current effective dir
    local d="$1"
    case "$d" in
    "~"*) d="$HOME${d#\~}" ;;
    esac
    case "$d" in
    /*) printf '%s' "$d" ;;
    *) printf '%s/%s' "$eff_dir" "$d" ;;
    esac
}

check_git() { # check_git <words...>, the words after `git`
    local dir="$eff_dir" sub="" i=0 word skip_next=0
    local -a w=()
    # A redirection is not an operand: `git switch feat 2>/dev/null` names one branch.
    for word in "$@"; do
        if [ "$skip_next" -eq 1 ]; then
            skip_next=0
        elif [[ "$word" =~ ^[0-9]*[\<\>]+$ ]]; then
            skip_next=1
        elif ! [[ "$word" =~ ^[0-9]*[\<\>] ]]; then
            w+=("$word")
        fi
    done
    while [ "$i" -lt "${#w[@]}" ]; do
        case "${w[$i]}" in
        -C)
            dir="$(resolve_dir "${w[$((i + 1))]:-.}")"
            i=$((i + 2))
            ;;
        -c)
            i=$((i + 2))
            ;;
        -*) i=$((i + 1)) ;;
        *)
            sub="${w[$i]}"
            i=$((i + 1))
            break
            ;;
        esac
    done
    local -a rest=(${w[@]+"${w[@]:$i}"})

    case "$sub" in
    switch | checkout)
        # A branch change decides the later parts, so it matters only before one of these.
        case "$cmd" in
        *commit* | *push*) ;;
        *) return 0 ;;
        esac
        local target
        target="$(switch_target "$dir" "$sub" ${rest[@]+"${rest[@]}"})"
        [ -z "$target" ] || switches="${switches}${switches:+$'\n'}$(tree_key "$dir")"$'\t'"$target"
        ;;
    commit)
        local b
        b="$(branch_of "$dir")"
        if is_main "$b"; then
            block "you are on $b, and nothing commits to main directly." \
                "git switch -c <type>/<slug>   (your changes come with you), then commit again"
        fi
        ;;
    push)
        local a skip=0 dry=0 tags=0 remote_seen=0 every=""
        local -a refs=()
        for a in "${rest[@]}"; do
            if [ "$skip" -eq 1 ]; then
                skip=0
                continue
            fi
            case "$a" in
            -n | --dry-run) dry=1 ;;
            --tags) tags=1 ;;
            -o | --push-option | --repo | --receive-pack | --exec) skip=1 ;;
            --?*)
                # git takes any unambiguous prefix of a long flag, --mir for --mirror.
                local f
                for f in --all --mirror --branches; do
                    case "$f" in "${a%%=*}"*) every="$f" ;; esac
                done
                ;;
            -*) ;;
            *)
                if [ "$remote_seen" -eq 0 ]; then
                    remote_seen=1
                else
                    refs+=("$a")
                fi
                ;;
            esac
        done
        [ "$dry" -eq 0 ] || return 0
        local b
        b="$(branch_of "$dir")"
        local msg="a push to main skips review, and nothing lands on main except through a PR."
        local fix="git switch -c <type>/<slug>; git push -u origin <type>/<slug>; gh pr create   (open a PR from a branch)"
        if [ -n "$every" ]; then
            block "git push $every pushes every branch, main included; $msg" \
                "git push -u origin <type>/<slug>   (name the one branch), then gh pr create"
        fi
        if [ "${#refs[@]}" -eq 0 ]; then
            [ "$tags" -eq 0 ] || return 0
            if is_main "$b"; then block "$msg" "$fix"; fi
            # With no refspec git can push to the upstream, whatever the branch is called.
            local up
            up="$(git -C "$dir" config --get "branch.$b.merge" 2>/dev/null || true)"
            if [ -n "$b" ] && is_main "${up#refs/heads/}"; then
                block "the upstream of $b is ${up#refs/heads/}, so a push with no branch name can land there; $msg" \
                    "git push -u origin $b   (name the branch, which also moves its upstream), then gh pr create"
            fi
            return 0
        fi
        local r dst
        for r in "${refs[@]}"; do
            r="${r#+}"
            if [ "$r" = ":" ]; then
                block "the refspec : pushes every branch that exists on both sides, main included; $msg" \
                    "git push -u origin <type>/<slug>   (name the one branch), then gh pr create"
            fi
            case "$r" in
            *:*) dst="${r#*:}" ;;
            *) dst="$r" ;;
            esac
            case "$dst" in
            *'*'*)
                if may_match_main "$dst"; then
                    block "the refspec $r can update main; $msg" \
                        "git push -u origin <type>/<slug>   (name the one branch), then gh pr create"
                fi
                continue
                ;;
            esac
            # git reads heads/main as refs/heads/main and @ as HEAD.
            dst="${dst#refs/}"
            dst="${dst#heads/}"
            if is_main "$dst"; then block "$msg" "$fix"; fi
            if { [ "$dst" = "HEAD" ] || [ "$dst" = "@" ]; } && is_main "$b"; then block "$msg" "$fix"; fi
        done
        ;;
    esac
    return 0
}

check_segment() { # check_segment <one part>
    local seg="$1" word i=0
    local -a w=()
    # shellcheck disable=SC2162 # intentional backslash handling when splitting shell words
    read -a w <<<"$seg" || true
    local n="${#w[@]}"
    local -a c=()
    for ((i = 0; i < n; i++)); do
        word="${w[$i]//\"/}"
        c+=("${word//\'/}")
    done

    i=0
    while [ "$i" -lt "$n" ]; do
        word="${c[$i]#(}"
        case "$word" in
        "" | sudo | env | command | exec | nohup | time | if | then | else | do | while | until | '!' | '{') i=$((i + 1)) ;;
        [A-Za-z_]*=*) i=$((i + 1)) ;;
        *) break ;;
        esac
    done
    [ "$i" -lt "$n" ] || return 0
    local first="${c[$i]#(}"
    first="${first##*/}"
    local -a args=("${c[@]:$((i + 1))}")

    case "$first" in
    cd | pushd)
        case "${args[0]:-}" in
        "" | - | *'$'*) ;;
        *) eff_dir="$(resolve_dir "${args[0]}")" ;;
        esac
        ;;
    gh)
        local j=0 m="${#args[@]}"
        while [ "$j" -lt "$m" ]; do
            if [ "${args[$j]}" = "pr" ] && [ "${args[$((j + 1))]:-}" = "merge" ]; then
                block "a bare gh pr merge skips the merge guard (checks, conflicts, one-way doors)." \
                    "bash scripts/pr-merge.sh <number>"
            fi
            j=$((j + 1))
        done
        ;;
    git)
        check_git "${args[@]+"${args[@]}"}"
        ;;
    bash | sh | zsh | dash | ksh | eval)
        [ "$depth" -lt 3 ] || return 0
        local k=0 m="${#args[@]}" found=0
        if [ "$first" = "eval" ]; then
            found=1
        else
            while [ "$k" -lt "$m" ]; do
                case "${args[$k]}" in
                -c | -[a-z]*c)
                    found=1
                    k=$((k + 1))
                    break
                    ;;
                esac
                k=$((k + 1))
            done
        fi
        if [ "$found" -eq 1 ]; then
            local payload="${args[*]:$k}"
            payload="$(printf '%s' "$payload" | tr '\001\002\003\004' ';&|\n')"
            depth=$((depth + 1))
            check_command "$payload"
            depth=$((depth - 1))
        fi
        ;;
    esac
    return 0
}

check_command() { # check_command <command string>
    local line
    while IFS= read -r line; do
        check_segment "$line"
    done <<EOF
$(printf '%s\n' "$1" | split_parts)
EOF
    return 0
}

check_command "$cmd"
allow_out
exit 0
