#!/usr/bin/env bash
# secret-scan.sh - fail when a tracked file holds a secret value (BLD-06).
#
#   bash scripts/secret-scan.sh
#
# A grep scanner, no download and no network: bash, git and grep. It reads every
# tracked text file of the current checkout (not the git history) for:
#   - a private key block
#   - a cloud, source host, chat, payment or model API token with a known prefix
#   - a quoted value of 16+ characters assigned to a name like password, secret,
#     api_key, access_token or auth_token
#   - a tracked file named .env, *.pem, *.p12, *.pfx, id_rsa or id_ed25519
# It prints the file and line, never the value. A false positive gets the words
# `secret-scan: allow <reason>` on the same line. A path that holds fake secrets on
# purpose (test fixtures a scanner must see) goes in secret_scan_exclude in
# kit.toml ([repo], or legacy repokit.toml), a list of repo paths, a folder
# ending in /. The list is read from the config beside this script, so in CI it
# is the base branch's copy and a PR cannot exclude its own file; a change to
# kit.toml or repokit.toml is a harness change that a person reads at merge
# (MRG-06). A value that really is a secret
# gets removed, the credential rotated, and the value read from the environment or
# a secret store. A scanner that knows the vendor formats (gitleaks, trufflehog)
# finds more; this one is the floor that needs nothing installed.
# Exit 0 clean, 1 findings, a bad exclusion or a scan that failed, 2 not in a git work tree.

# Dual mode: a repokit binary on PATH does this job in Go (concurrent scan, no
# git grep). REPOKIT_FORCE_BASH=1 keeps the Bash fallback below for tests and
# hosts without repokit. The config still comes from beside this script
# (REPOKIT_CONFIG_DIR), so in CI it is the base branch's copy. The --help probe
# keeps an older repokit (one without this verb) on the Bash path.
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ] && rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" secret-scan --help </dev/null >/dev/null 2>&1; then
    cfg_dir="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"
    REPOKIT_CONFIG_DIR="${cfg_dir:-$PWD}" exec "$rk" secret-scan "$@"
fi

set -uo pipefail
# Bytes, not characters: in a UTF-8 locale one invalid byte hides its whole line from
# git grep, and tr stops at it. It also keeps git's messages in English.
export LC_ALL=C
cfg_dir="$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)"
cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || {
    echo "secret-scan: run it inside a git work tree" >&2
    exit 2
}

# toml reader: start (a test keeps this block the same in pr-merge.sh, pr-shape.sh and secret-scan.sh)
# toml_read <mode> [key] [list|string] reads a TOML file on stdin, by line, with strings,
# arrays and comments told apart. Repokit owns [repo] and [repo.*] in kit.toml, or its own
# keys at the top level when there is no [repo]; every other table belongs to another tool.
toml_read() {
    awk -v mode="$1" -v want="${2-}" -v kind="${3-list}" '
        # keypath reads the dotted key at the start of s into kpath, without the quotes,
        # and returns what follows it. A dot inside quotes is kept apart as \001.
        function keypath(s,    seg) {
            kpath = ""; kquoted = 0
            for (;;) {
                sub(/^[ \t]+/, "", s)
                if (match(s, /^[A-Za-z0-9_-]+/)) seg = substr(s, 1, RLENGTH)
                else if (match(s, /^"([^"\\]|\\.)+"/) || match(s, /^\047[^\047]+\047/)) {
                    seg = substr(s, 2, RLENGTH - 2)
                    gsub(/\./, "\001", seg)
                    kquoted = 1
                } else { kpath = ""; return "" }
                kpath = kpath (kpath == "" ? "" : ".") seg
                s = substr(s, RLENGTH + 1)
                sub(/^[ \t]+/, "", s)
                if (substr(s, 1, 1) != ".") return s
                s = substr(s, 2)
            }
        }
        function top(p) { sub(/\..*/, "", p); return p }
        # typo: a table name that reads like one of ours. Keep in step with typoTable in config.go.
        function typo(name) {
            name = tolower(name)
            gsub(/[-_]/, "", name)
            sub(/s$/, "", name)
            return name ~ /^(repo|repokit|repository|waiver|wavier|ci)$/
        }
        # classify files the full path p of a key or a table under ours, foreign or unknown.
        function classify(p, table,    t) {
            t = top(p)
            if (index(t, "\\")) malformed = 1
            else if (t == "repo") {
                repo_sec = 1
                p = substr(p, 6)
                if (p != "" && !(p in known && (!table || p in tables))) unknown = 1
            } else if (t in known) {
                top_cfg = 1
                if (!(p in known && (!table || p in tables))) unknown = 1
            } else if (tolower(t) == "repo" || tolower(t) in known) unknown = 1
            else if (typo(t)) typos = 1
        }
        # skip walks a value nobody asked for, so its end is known.
        function skip(s,    i, n, ch, ch3) {
            n = length(s)
            i = 1
            while (i <= n) {
                ch = substr(s, i, 1)
                ch3 = substr(s, i, 3)
                if (ml != "") {
                    if (ch3 == ml) {
                        ml = ""
                        i += 3
                        # up to two quotes more belong to the text of the string
                        if (substr(s, i, 1) == ch) i++
                        if (substr(s, i, 1) == ch) i++
                        continue
                    }
                    i += (ch == "\\" && ml == "\"\"\"") ? 2 : 1
                    continue
                }
                if (quote != "") {
                    if (ch == "\\" && quote == "\"") { i += 2; continue }
                    if (ch == quote) quote = ""
                    i++
                    continue
                }
                if (ch == "#") break
                if (ch3 == "\"\"\"" || ch3 == "\047\047\047") { ml = ch3; i += 3; continue }
                if (ch == "\"" || ch == "\047") quote = ch
                else if (ch == "[") arr++
                else if (ch == "]") arr--
                else if (ch == "{") brace++
                else if (ch == "}") brace--
                if (arr < 0 || brace < 0) { malformed = 1; arr = 0; brace = 0; return }
                i++
            }
            if (quote != "") { malformed = 1; quote = "" }
        }
        # take reads the wanted value: double-quoted strings with no escape, in one array
        # (kind list) or alone (kind string). Anything else is unsupported, never skipped.
        function take(s,    v) {
            for (;;) {
                sub(open ? "^[ \t,]+" : "^[ \t]+", "", s)
                if (s == "" || s ~ /^#/) break
                if (s ~ /^\[/ && kind == "list" && !open && !done) { open = 1; s = substr(s, 2); continue }
                if (s ~ /^\]/ && open) { open = 0; done = 1; s = substr(s, 2); continue }
                if (!done && (open || kind == "string") && s !~ /^"""/ && match(s, /^"[^"\\]*"/)) {
                    v = substr(s, 2, RLENGTH - 2)
                    s = substr(s, RLENGTH + 1)
                    if (v ~ /^[ \t]*$/ || (want ~ /_paths$/ && (v ~ /^\.?\// || v ~ /^[ \t]|[ \t]$/ || index(v, "..")))) unsupported = 1
                    out[scope] = out[scope] v "\n"
                    if (kind == "string") done = 1
                    continue
                }
                unsupported = 1
                open = 0
                return
            }
            if (!open && !done) unsupported = 1
        }
        BEGIN {
            n = split("profile preset ci door_paths product_paths protected_paths changelog_paths runner_labels maintainers agent_author sole_owner test_commands secret_scan_exclude sync_exclude board_id_prefix agent_files changelog_dir waiver readiness suites ci.mode ci.trust ci.cancel_superseded ci.affected_only ci.nightly_cold ci.xcode ci.xcode.logic_target readiness.contributor_cold_start readiness.agent_context waiver.id waiver.reason waiver.expires suites.name suites.paths suites.command gates gates.mode gates.wave_branch_prefixes gates.batch_branch_prefixes gates.feature_pr_require_proof gates.feature_pr_require_independent_check gates.door_pr_require_proof gates.door_pr_require_independent_check gates.protected_pr_require_proof gates.protected_pr_require_independent_check gates.wave_pr_require_proof gates.wave_pr_require_independent_check gates.batch_pr_require_proof gates.batch_pr_require_independent_check gates.independent_check_context gates.trusted_verifiers gates.trusted_check_apps gates.independent_check_accept_approval gates.merge_rerun_local_tests", names, " ")
            for (i = 1; i <= n; i++) known[names[i]] = 1
            tables["ci"] = 1; tables["ci.xcode"] = 1; tables["readiness"] = 1; tables["waiver"] = 1; tables["suites"] = 1; tables["gates"] = 1
        }
        {
            raw = $0
            sub(/\r$/, "", raw)
            if (open) { take(raw); next }
            if (ml != "" || arr > 0 || brace > 0) { skip(raw); next }
            if (raw ~ /^[ \t]*(#|$)/) next
            if (raw ~ /^[ \t]*\[/) {
                many = (raw ~ /^[ \t]*\[\[/)
                sub(/^[ \t]*\[\[?/, "", raw)
                rest = keypath(raw)
                tbl = kpath
                if (tbl == "" || rest !~ (many ? "^\\]\\][ \t]*(#.*)?$" : "^\\][ \t]*(#.*)?$") || (many && tbl == "repo")) malformed = 1
                else classify(tbl, 1)
                if (tbl == want || tbl == "repo." want) unsupported = 1
                next
            }
            rest = keypath(raw)
            rhs = substr(rest, 2)
            sub(/^[ \t]+/, "", rhs)
            if (kpath == "" || substr(rest, 1, 1) != "=" || rhs == "" || rhs ~ /^#/) { malformed = 1; next }
            path = (tbl == "" ? "" : tbl ".") kpath
            if (tbl == "" && top(path) == "repo") unknown = 1
            if (tbl == "" && !(top(path) in known) && path !~ /\./ && rhs !~ /^\{/) unknown = 1
            if (tbl == "" || top(tbl) == "repo" || top(tbl) in known) classify(path, 0)
            if (path == want || path == "repo." want) {
                scope = (tbl == "" ? "top" : "repo")
                if (kquoted || tbl !~ /^(repo)?$/ || seen[scope]++) unsupported = 1
                done = 0
                take(rhs)
                next
            }
            skip(rhs)
        }
        END {
            if (open || ml != "" || arr > 0 || brace > 0) malformed = 1
            if (mode == "state") {
                if (malformed || unknown || (repo_sec && top_cfg) || (typos && !repo_sec)) print "invalid"
                else if (repo_sec || top_cfg) print "repo"
                else print "foreign"
                exit 0
            }
            if (malformed || unsupported) exit 1
            printf "%s", out[repo_sec ? "repo" : "top"]
        }'
}

# kit_toml_state classifies kit.toml on stdin as:
#   repo    - holds [repo]/[repo.*], or repokit keys at the top level, never both
#   foreign - valid TOML that holds only tables of other tools (read repokit.toml instead)
#   invalid - malformed, an unknown key in our scope, a stray key outside every table, a
#             top-level repo.* key, repokit keys beside [repo], or no [repo] and a table
#             that reads like a typo of ours, such as [repos] (fail closed)
kit_toml_state() { toml_read state; }

# toml_list <key> [string] prints the strings of `key = ["a", "b"]` (or of `key = "a"`),
# one per line, from [repo], or from the top level when there is no [repo]. A value it
# cannot read exits 1, so it never passes for an empty list; toml_fix says what to write.
toml_list() { toml_read value "$1" "${2-list}"; }
toml_fix() { echo "write $1 as a bare key with double-quoted values: no single quotes, no escapes, no empty value, and a path starts at the repo root with no ./, / or .."; }
# toml reader: end

toml=""
cfg_name=""
need_legacy=0
if [ -e "$cfg_dir/kit.toml" ]; then
    if [ ! -f "$cfg_dir/kit.toml" ] || [ ! -r "$cfg_dir/kit.toml" ]; then
        echo "secret-scan: kit.toml cannot be read" >&2
        exit 1
    fi
    kit_state="$(kit_toml_state <"$cfg_dir/kit.toml")"
    case "$kit_state" in
    repo)
        toml="$cfg_dir/kit.toml"
        cfg_name="kit.toml"
        ;;
    foreign)
        need_legacy=1
        ;;
    *)
        echo "secret-scan: kit.toml is malformed (fix kit.toml and run again; put every repokit key under [repo], with no unknown key)" >&2
        exit 1
        ;;
    esac
else
    need_legacy=1
fi
if [ "$need_legacy" -eq 1 ] && [ -e "$cfg_dir/repokit.toml" ]; then
    if [ ! -f "$cfg_dir/repokit.toml" ] || [ ! -r "$cfg_dir/repokit.toml" ]; then
        echo "secret-scan: repokit.toml cannot be read" >&2
        exit 1
    fi
    toml="$cfg_dir/repokit.toml"
    cfg_name="repokit.toml"
    if [ -e "$cfg_dir/kit.toml" ]; then
        echo "note  secret-scan: kit.toml has no [repo] table, so the settings come from repokit.toml" >&2
    fi
fi

# The excluded paths, as git pathspecs. A path that is empty, absolute, leaves
# the repo or carries pathspec magic would hide more than it names: refuse it.
excluded=()
skipped=""
if [ -n "$toml" ]; then
    if ! excludes="$(toml_list secret_scan_exclude <"$toml")"; then
        echo "secret-scan: secret_scan_exclude in $cfg_name cannot be read. Fix: $(toml_fix secret_scan_exclude)" >&2
        exit 1
    fi
    while IFS= read -r x; do
        [ -n "$x" ] || continue
        case "$x" in
        . | ./ | /* | :* | *..*)
            echo "secret-scan: secret_scan_exclude in $cfg_name holds \"$x\": name a repo path such as tests/fixtures/" >&2
            exit 1
            ;;
        esac
        excluded+=(":(exclude,literal)${x#./}")
        skipped="${skipped}${skipped:+, }${x#./}"
    done <<EOF
$excludes
EOF
fi
[ -z "$skipped" ] || echo "note  secret-scan skips secret_scan_exclude in $cfg_name: $skipped"

fails=0
report() { # report <what> <file:line>...
    local what="$1"
    shift
    local hit
    for hit in "$@"; do
        printf 'FAIL  secret-scan (BLD-06): %s at %s\n' "$what" "$hit"
        fails=$((fails + 1))
    done
}

work="$(mktemp -d "${TMPDIR:-/tmp}/secret-scan.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT

scan_failed() { # scan_failed <step>: a scan that did not finish is never a clean one
    echo "secret-scan: SCAN_FAILED (BLD-06): $1, so nothing is known about the files" >&2
    [ ! -s "$work/err" ] || sed -n 1,5p "$work/err" >&2
    exit 1
}

# find_in <outfile> <git grep argument>...: exit 1 from git grep means no match. A file
# it could not open leaves the exit code alone and prints an error line.
find_in() {
    local out="$1" rc=0
    shift
    git grep --no-color "$@" >>"$out" 2>"$work/err" || rc=$?
    if [ "$rc" -gt 1 ] || grep -q '^error:' "$work/err"; then scan_failed "git grep exited $rc"; fi
}

whats=() flags=() res=()
pattern() { # pattern <what> <"" or -i> <regex>
    whats+=("$1")
    flags+=("$2")
    res+=("$3")
}

pattern "a private key block" "" '-----BEGIN ([A-Z]+ )*PRIVATE KEY-----'
pattern "an AWS access key id" "" '(^|[^A-Za-z0-9])(AKIA|ASIA)[0-9A-Z]{16}([^A-Za-z0-9]|$)'
pattern "a GitHub token" "" '(^|[^A-Za-z0-9])(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,})'
pattern "a Slack token" "" '(^|[^A-Za-z0-9])xox[abprs]-[A-Za-z0-9-]{10,}'
pattern "a Google API key" "" '(^|[^A-Za-z0-9])AIza[0-9A-Za-z_-]{35}'
pattern "a live payment key" "" '(^|[^A-Za-z0-9])[sr]k_live_[0-9A-Za-z]{16,}'
pattern "a model API key" "" '(^|[^A-Za-z0-9])sk-(ant-)?[A-Za-z0-9_-]{32,}'
pattern "a quoted secret assignment" "-i" "(password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token)[A-Za-z0-9_]*[[:space:]]*[:=][[:space:]]*[\"'][^\"'\$<{[:space:]]{16,}[\"']"

git ls-files -z -- . ${excluded[@]+"${excluded[@]}"} >"$work/files" 2>"$work/err" || scan_failed "git ls-files failed"

# Two passes over the text files name the few that hold a match: one with every
# case-sensitive pattern, one without case. The patterns run here without their leading
# word boundary: that matches a little more, and is about five times faster.
with_case=() no_case=() boundary='(^|[^A-Za-z0-9])'
for i in "${!res[@]}"; do
    if [ "${flags[$i]}" = "-i" ]; then no_case+=(-e "${res[$i]}"); else with_case+=(-e "${res[$i]#"$boundary"}"); fi
done
two_passes() { # two_passes <-I or -a> <pathspec>...
    local bin="$1"
    shift
    find_in "$work/hits" "$bin" -lzE "${with_case[@]}" -- "$@"
    find_in "$work/hits" "$bin" -lziE "${no_case[@]}" -- "$@"
}
: >"$work/hits"
two_passes -I . ${excluded[@]+"${excluded[@]}"}

# -I also skips a file that .gitattributes marks binary (-diff), whatever it holds.
# Such a file is read as text unless grep finds a NUL byte in it.
git check-attr -z --stdin diff <"$work/files" >"$work/attrs" 2>"$work/err" || scan_failed "git check-attr failed"
: >"$work/marked"
while IFS= read -r -d '' f && IFS= read -r -d '' _ && IFS= read -r -d '' value; do
    if [ "$value" = "unset" ] && [ -f "$f" ] && [ ! -L "$f" ]; then printf './%s\0' "$f" >>"$work/marked"; fi
done <"$work/attrs"
: >"$work/text"
if [ -s "$work/marked" ]; then
    xargs -0 grep -Il --null -e '' -- <"$work/marked" >"$work/text" 2>"$work/err"
    [ ! -s "$work/err" ] || scan_failed "a file marked binary could not be read"
fi

# in_batches <function> <file of NUL-ended paths>: call it with 200 literal pathspecs at a time.
in_batches() {
    local f
    local -a batch=()
    while IFS= read -r -d '' f; do
        batch+=(":(literal)${f#./}")
        if [ "${#batch[@]}" -eq 200 ]; then
            "$1" "${batch[@]}"
            batch=()
        fi
    done <"$2"
    [ "${#batch[@]}" -eq 0 ] || "$1" "${batch[@]}"
}
scan_marked() { two_passes -a "$@"; }
in_batches scan_marked "$work/text"

# Only the files with a match are read again, once per pattern, for the line and the name.
locate() {
    if [ -n "${flags[$n]}" ]; then
        find_in "$work/lines" -anzE "${flags[$n]}" -e "${res[$n]}" --and --not -e 'secret-scan: allow' -- "$@"
    else
        find_in "$work/lines" -anzE -e "${res[$n]}" --and --not -e 'secret-scan: allow' -- "$@"
    fi
}
for n in "${!res[@]}"; do
    : >"$work/lines"
    in_batches locate "$work/hits"
    tr '\000' '\001' <"$work/lines" >"$work/rows" 2>"$work/err" || scan_failed "tr failed"
    # Each line is <file> NUL <line number> <separator> <text>. The text is never printed.
    while IFS= read -r hit; do
        case "$hit" in *$'\001'*) ;; *) continue ;; esac
        line="${hit#*$'\001'}"
        report "${whats[$n]}" "${hit%%$'\001'*}:${line%%[!0-9]*}"
    done <"$work/rows"
done

total=0
while IFS= read -r -d '' f; do
    total=$((total + 1))
    case "${f##*/}" in
    .env | *.pem | *.p12 | *.pfx | id_rsa | id_ed25519)
        report "a file that holds secrets by name" "$f"
        ;;
    esac
done <"$work/files"

if [ "$fails" -ne 0 ]; then
    echo "      fix: remove the value, rotate the credential, and read it from the environment or a secret store. A false positive gets: secret-scan: allow <reason> on the line"
    echo "secret-scan: $fails finding(s)"
    exit 1
fi
echo "secret-scan: $total tracked files, no secret found"
