#!/usr/bin/env bash
# pr-shape.sh - check the shape of one pull request. Runs in CI (job pr-shape)
# and by hand.
#
#   PR_TITLE='feat(x): y' PR_BODY='...' BASE_SHA=<sha> HEAD_SHA=<sha> bash scripts/pr-shape.sh
#
# Checks, each with a reason and a fix (rule IDs are in AGENTS.md):
#   1. title      MRG-02   conventional commit subject, 72 characters or less
#   2. proof      VER-02   a behavior path changed, so the PR adds or changes a
#                 VER-03   proof file under docs/verification/ (not README.md)
#                 VER-05   that holds an `Exit:` line, an `Output:` line followed
#                          by a non-empty line, a line that starts `Verdict: RED`
#                          (or `Verdict: PASS` with a non-zero `Exit:` line in
#                          the same block) and the words "negative control". Or
#                          the body has a line `no-proof: <reason of 10+ characters>`,
#                          for a change with no behavior effect. A `no-proof:` line
#                          whose reason is shorter fails (VER-05)
#   3. board      PLAN-04  a behavior path changed, so one of: _meta/BACKLOG.md
#                          changes; the body has a line `Closes #<n>` (also
#                          Fixes, Resolves); the body references a `<PREFIX>-<n>`
#                          board ID (prefix from board_id_prefix in kit.toml or
#                          repokit.toml, default ID); the body has a line
#                          `no-board-row: <reason of 10+ characters>`; or, as an
#                          offline fallback only when PR_BODY is empty or
#                          whitespace-only, a commit body in BASE_SHA..HEAD_SHA
#                          carries a valid `no-board-row: <reason of 10+ characters>` line
#   4. dashes              no em dash or en dash in added lines
#   5. shellcheck          severity warning on changed shell scripts
#   6. evidence   VER-04   the body links no file on an evidence branch
#   7. changelog  REL-01   a feature or fix PR never edits CHANGELOG.md: it may
#                 REL-02   add an optional fragment changelog.d/<issue-or-slug>.md
#                          whose every line is a tagged bullet (`- tag: text`).
#                          Only a release PR edits CHANGELOG.md: its title starts
#                          `release:`, `chore(release):` or `chore: release`, its
#                          CHANGELOG.md diff adds a `## [<version>]` heading, or
#                          the PR body or a commit body has a line
#                          `changelog-release-ok: <reason, 10+ characters>`
#   8. mirror     BLD-02   when AGENTS.md or docs/team/TEAM-WORKFLOW.md changes,
#                          both cite the same set of rule IDs
#   9. layout              newly added or renamed markdown files directly under
#                          docs/ must be well-known top-level docs or sit in a
#                          docs/ subfolder
#  10. docs                kit.toml [docs.ownership] at BASE_SHA maps code paths
#                          to owning docs; a PR that changes mapped code without
#                          its docs warns or fails unless the body has a
#                          `docs-unchanged: <reason, 10+ characters>` line
#  11. agent-text          only when the PR touches AGENTS.md, .cursor/rules/repokit.mdc,
#                          GEMINI.md or .claude/memory/MEMORY.md: warns when the
#                          bytes the agent loads on every session grow by more
#                          than 15%. Sizes come from git objects; it never fails
# Behavior path: any changed file that is not documentation. A doc is *.md,
# *.txt, *.markdown, or a file under docs/ with a document or image extension.
# The diff is BASE_SHA...HEAD_SHA. Without shellcheck on PATH that check is
# skipped with a note. Exit 1 on any failure, 2 on bad usage.

# Dual mode: a trusted repokit binary outside the repo work tree does this job
# in Go when its contract matches. REPOKIT_FORCE_BASH=1 keeps the hardened Bash
# fallback below for tests and hosts without repokit. Contract 7 adds the
# proof-index rule (refusing hand-edited proof indexes under docs/verification/).
# Contract 8 adds cadence routing from [repo.gates] in Go: a non-door feature PR
# may defer its proof file to the batch PR. This Bash fallback cannot resolve a
# preset or the head branch, so it fails closed: it applies the strict proof rule
# (check 2) to every behavior PR, whatever [repo.gates] says.
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ] && rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" pr-shape --help </dev/null 2>/dev/null | grep -qx 'pr-shape contract: 9'; then
    exec "$rk" pr-shape "$@"
fi

set -uo pipefail

# SIGPIPE rule: under pipefail, never feed a big string into `grep -q` through a
# pipe (`printf ... | grep -q`). grep -q exits on the first match, the writer
# gets SIGPIPE (exit 141) and pipefail turns the match into a failure. Read the
# string with a here-string (`grep -q ... <<<"$var"`) or read the file itself.

title="${PR_TITLE-}"
body="${PR_BODY-}"
if [ -z "${BASE_SHA-}" ] || [ -z "${HEAD_SHA-}" ]; then
    echo "pr-shape: set BASE_SHA and HEAD_SHA (and PR_TITLE, PR_BODY)" >&2
    exit 2
fi

if ! name_status="$(git -c core.quotePath=false diff --name-status -M "$BASE_SHA...$HEAD_SHA" 2>&1)"; then
    echo "pr-shape: git diff $BASE_SHA...$HEAD_SHA failed: $name_status" >&2
    exit 2
fi

fails=0
# work holds the shellcheck copies. The EXIT trap removes it on every exit, and
# the signal traps turn Ctrl-C, a kill and a hangup into an exit so it runs then too.
work=""
cleanup_work() { [ -z "$work" ] || rm -rf "$work"; }
trap cleanup_work EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
# safe_log: text from the PR (file names, shellcheck lines) can carry control
# bytes or a line that starts "::", which the Actions runner reads as a workflow
# command. Turn control bytes (but not newline or tab) into spaces and break "::".
safe_log() { LC_ALL=C tr '\000-\010\013-\037\177' ' ' | LC_ALL=C sed 's/::/: :/g'; }
ok() { printf 'ok    %s\n' "$1" | safe_log; }
note() { printf 'note  %s\n' "$1" | safe_log; }
warn() { # warn <reason> <fix>
    printf 'warn  %s\n      fix: %s\n' "$1" "$2" | safe_log
}
fail() { # fail <reason> <fix>
    printf 'FAIL  %s\n      fix: %s\n' "$1" "$2" | safe_log
    fails=$((fails + 1))
}
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ]; then
    note "pr-shape: no trusted repokit with pr-shape contract 9 on PATH; using Bash fallback" >&2
fi

# nondoc_paths: stdin paths minus the documentation.
nondoc_paths() {
    awk '$0 ~ /\.(md|txt|markdown)$/ { next }
        $0 ~ /(^|\/)docs\// && $0 ~ /\.(rst|adoc|png|jpe?g|gif|webp|pdf|csv)$/ { next }
        $0 ~ /^docs\// && $0 ~ /\.(html?|svg)$/ { next }
        { print }'
}

# marker_reason_in <marker> <text> prints the reason of the first `<marker> <reason>`
# line in <text> whose reason is 10+ characters, else nothing.
marker_reason_in() {
    local marker="$1" text="$2" line reason
    while IFS= read -r line; do
        line="${line%$'\r'}"
        case "$line" in
        "$marker"*)
            reason="${line#"$marker"}"
            reason="${reason#"${reason%%[![:space:]]*}"}"
            if [ "${#reason}" -ge 10 ]; then
                printf '%s' "$reason"
                return 0
            fi
            ;;
        esac
    done <<EOF
$text
EOF
    return 0
}

# marker_reason <marker> prints the reason of the first `<marker> <reason>`
# body line whose reason is 10+ characters, else nothing.
marker_reason() {
    marker_reason_in "$1" "$body"
}

# marker_short <marker> prints "x" and the reason of the first `<marker> <reason>`
# body line whose reason is under 10 characters (a marker that carries no
# reason), so an empty reason still prints something.
marker_short() {
    local line reason
    while IFS= read -r line; do
        line="${line%$'\r'}"
        case "$line" in
        "$1"*)
            reason="${line#"$1"}"
            reason="${reason#"${reason%%[![:space:]]*}"}"
            if [ "${#reason}" -lt 10 ]; then
                printf 'x%s' "$reason"
                return 0
            fi
            ;;
        esac
    done <<EOF
$body
EOF
    return 0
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

# docs_ownership_read reads ONLY [docs.ownership] and [[docs.ownership.rule]]
# from kit.toml on stdin using the one-line double-quoted subset. Prints
# tab-separated rows (present / rule) and exits 1 on any unsupported or invalid
# line inside [docs.ownership].
docs_ownership_read() {
    awk '
        function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
        function bad_pat(v) {
            if (v ~ /^[ \t]*$/) return 1
            if (v ~ /^[ \t]|[ \t]$/) return 1
            if (v ~ /^\.?\// || index(v, "..") > 0) return 1
            if (index(v, "[") > 0 || index(v, "]") > 0) return 1
            return 0
        }
        function parse_str(rhs,    s, v, rest) {
            s = rhs
            if (s ~ /^"""/) return "\001BAD"
            if (!match(s, /^"[^"\\]*"/)) return "\001BAD"
            v = substr(s, 2, RLENGTH - 2)
            rest = substr(s, RLENGTH + 1)
            sub(/^[ \t]+/, "", rest)
            if (rest != "" && rest !~ /^#/) return "\001BAD"
            if (v ~ /^[ \t]*$/) return "\001BAD"
            return v
        }
        function parse_list(rhs, out_arr,    s, n, closed, need_comma, v, rest) {
            s = substr(rhs, 2)
            n = 0; closed = 0; need_comma = 0
            for (;;) {
                sub(/^[ \t]+/, "", s)
                if (s == "" || s ~ /^#/) break
                if (substr(s, 1, 1) == "]") {
                    closed = 1
                    rest = substr(s, 2)
                    sub(/^[ \t]+/, "", rest)
                    if (rest != "" && rest !~ /^#/) return -1
                    break
                }
                if (need_comma) {
                    if (substr(s, 1, 1) != ",") return -1
                    s = substr(s, 2)
                    sub(/^[ \t]+/, "", s)
                    if (s == "" || s ~ /^#/) return -1
                    if (substr(s, 1, 1) == "]") {
                        closed = 1
                        rest = substr(s, 2)
                        sub(/^[ \t]+/, "", rest)
                        if (rest != "" && rest !~ /^#/) return -1
                        break
                    }
                }
                if (s ~ /^"""/ || !match(s, /^"[^"\\]*"/)) return -1
                v = substr(s, 2, RLENGTH - 2)
                if (bad_pat(v)) return -1
                out_arr[++n] = v
                s = substr(s, RLENGTH + 1)
                need_comma = 1
            }
            if (!closed || n == 0) return -1
            return n
        }
        function count_sub(s, sub_s,    c, idx, len) {
            c = 0; len = length(sub_s)
            while ((idx = index(s, sub_s)) > 0) { c++; s = substr(s, idx + len) }
            return c
        }
        BEGIN {
            def_sev = "warn"; present = 0; bad = 0
            tbl = ""; ml = ""; in_own = 0; in_rule = 0; ridx = 0; seen_def = 0
        }
        {
            raw = $0; sub(/\r$/, "", raw)
            if (ml != "") {
                if (index(raw, ml) > 0) ml = ""
                next
            }
            s = raw; sub(/^[ \t]+/, "", s)
            if (s == "" || s ~ /^#/) next
            if (substr(s, 1, 1) == "[") {
                in_own = 0; in_rule = 0
                many = (substr(s, 1, 2) == "[[")
                inner = substr(s, many ? 3 : 2)
                ctok = many ? "]]" : "]"
                ci = index(inner, ctok)
                if (ci == 0) {
                    if (index(s, "docs.ownership") > 0) { present = 1; bad = 1 }
                    tbl = ""; next
                }
                hdr = substr(inner, 1, ci - 1)
                gsub(/[ \t]*\.[ \t]*/, ".", hdr)
                hdr = trim(hdr)
                tbl = hdr
                tail = substr(inner, ci + length(ctok))
                sub(/^[ \t]+/, "", tail)
                valid_tail = (tail == "" || tail ~ /^#/)
                if (tbl == "docs.ownership") {
                    present = 1
                    if (many || !valid_tail) bad = 1
                    else in_own = 1
                } else if (tbl == "docs.ownership.rule") {
                    present = 1
                    if (!many || !valid_tail) bad = 1
                    else { in_rule = 1; ridx++ }
                } else {
                    nq = tbl; gsub(/["\047]/, "", nq)
                    if (nq == "docs.ownership" || nq ~ /^docs\.ownership\./) { present = 1; bad = 1 }
                }
                next
            }
            if (!in_own && !in_rule) {
                eq = index(s, "=")
                if (eq > 1) {
                    k = trim(substr(s, 1, eq - 1))
                    full = (tbl == "" ? k : tbl "." k)
                    if (full == "docs.ownership" || full ~ /^docs\.ownership\./) { present = 1; bad = 1 }
                }
                if (count_sub(s, "\"\"\"") % 2 == 1) ml = "\"\"\""
                else if (count_sub(s, "\047\047\047") % 2 == 1) ml = "\047\047\047"
                next
            }
            eq = index(s, "=")
            if (eq <= 1) { bad = 1; next }
            key = trim(substr(s, 1, eq - 1))
            if (key !~ /^[A-Za-z0-9_-]+$/) { bad = 1; next }
            rhs = substr(s, eq + 1); sub(/^[ \t]+/, "", rhs)
            if (rhs == "" || rhs ~ /^#/) { bad = 1; next }
            if (in_own) {
                if (key != "severity" || seen_def) { bad = 1; next }
                seen_def = 1
                v = parse_str(rhs)
                if (v != "warn" && v != "require") { bad = 1; next }
                def_sev = v
                next
            }
            if (key == "code") {
                if (rc_seen[ridx]++) { bad = 1; next }
                if (substr(rhs, 1, 1) != "[") { bad = 1; next }
                delete tmp
                cnt = parse_list(rhs, tmp)
                if (cnt <= 0) { bad = 1; next }
                rc_cnt[ridx] = cnt
                for (i = 1; i <= cnt; i++) rc_val[ridx, i] = tmp[i]
            } else if (key == "docs") {
                if (rd_seen[ridx]++) { bad = 1; next }
                if (substr(rhs, 1, 1) != "[") { bad = 1; next }
                delete tmp
                cnt = parse_list(rhs, tmp)
                if (cnt <= 0) { bad = 1; next }
                rd_cnt[ridx] = cnt
                for (i = 1; i <= cnt; i++) rd_val[ridx, i] = tmp[i]
            } else if (key == "severity") {
                if (rs_seen[ridx]++) { bad = 1; next }
                v = parse_str(rhs)
                if (v != "warn" && v != "require") { bad = 1; next }
                r_sev[ridx] = v
            } else {
                bad = 1
            }
        }
        END {
            if (!present) exit 0
            if (bad) exit 1
            for (r = 1; r <= ridx; r++) {
                if (rc_cnt[r] <= 0 || rd_cnt[r] <= 0) exit 1
            }
            printf "present\t0\tmap\t1\n"
            for (r = 1; r <= ridx; r++) {
                for (i = 1; i <= rc_cnt[r]; i++) printf "rule\t%d\tcode\t%s\n", r, rc_val[r, i]
                for (i = 1; i <= rd_cnt[r]; i++) printf "rule\t%d\tdocs\t%s\n", r, rd_val[r, i]
                sev = (r_sev[r] != "" ? r_sev[r] : def_sev)
                printf "rule\t%d\tseverity\t%s\n", r, sev
            }
        }'
}

behavior=0 board=0 changelog=0 product=0
all_paths="" proof_files="" proof_index_files="" shell_files="" layout_bad="" fragment_files=""
cfg_name=""
cfg_toml=""
cfg_invalid=""
cfg_hint=""
need_legacy=0
board_prefix="ID"
board_prefix_invalid=0
if git cat-file -e "$BASE_SHA:kit.toml" 2>/dev/null; then
    if cfg_toml="$(git show "$BASE_SHA:kit.toml" 2>/dev/null)"; then
        kit_state="$(printf '%s\n' "$cfg_toml" | kit_toml_state)"
        case "$kit_state" in
        repo) cfg_name="kit.toml" ;;
        foreign)
            cfg_toml=""
            need_legacy=1
            ;;
        *)
            cfg_invalid="kit.toml"
            cfg_hint=" (put every repokit key under [repo], with no unknown key)"
            cfg_toml=""
            ;;
        esac
    else
        cfg_invalid="kit.toml"
    fi
else
    need_legacy=1
fi
if [ "$need_legacy" -eq 1 ] && git cat-file -e "$BASE_SHA:repokit.toml" 2>/dev/null; then
    if cfg_toml="$(git show "$BASE_SHA:repokit.toml" 2>/dev/null)"; then
        cfg_name="repokit.toml"
        if git cat-file -e "$BASE_SHA:kit.toml" 2>/dev/null; then
            note "kit.toml has no [repo] table, so the settings come from repokit.toml" >&2
        fi
    else
        cfg_invalid="repokit.toml"
    fi
fi
product_paths=""
paths_key="changelog_paths"
if [ -n "$cfg_toml" ]; then
    # changelog_paths and the older product_paths both count: the list is their union.
    for paths_key_try in changelog_paths product_paths; do
        if ! one_list="$(printf '%s\n' "$cfg_toml" | toml_list "$paths_key_try")"; then
            cfg_invalid="$cfg_name"
            paths_key="$paths_key_try"
            cfg_hint=" ($(toml_fix "$paths_key_try"))"
            product_paths=""
            break
        fi
        if [ -n "$one_list" ]; then product_paths="${product_paths}${product_paths:+$'\n'}${one_list}"; fi
    done
    if ! raw_bp="$(printf '%s\n' "$cfg_toml" | toml_list board_id_prefix string)"; then
        board_prefix_invalid=1
    elif [ -n "$raw_bp" ]; then
        if grep -Eq '^[A-Z][A-Z0-9]{0,15}$' <<<"$raw_bp"; then
            board_prefix="$raw_bp"
        else
            board_prefix_invalid=1
        fi
    fi
    if ! raw_cd="$(printf '%s\n' "$cfg_toml" | toml_list changelog_dir string)"; then
        cfg_invalid="$cfg_name"
        paths_key="changelog_dir"
        cfg_hint=" (write changelog_dir as a double-quoted relative folder such as \".changes/\" or \"changelog.d/\")"
    elif [ -n "$raw_cd" ]; then
        case "$raw_cd" in
        /* | . | ./* | *\\* | *..*)
            cfg_invalid="$cfg_name"
            paths_key="changelog_dir"
            cfg_hint=" (write changelog_dir as a clean repo-relative folder such as \".changes/\" or \"changelog.d/\")"
            ;;
        *)
            norm_cd="${raw_cd%/}"
            if [ -z "$norm_cd" ]; then
                cfg_invalid="$cfg_name"
                paths_key="changelog_dir"
                cfg_hint=" (write changelog_dir as a clean repo-relative folder such as \".changes/\" or \"changelog.d/\")"
            else
                changelog_dir="${norm_cd}/"
            fi
            ;;
        esac
    fi
fi
if [ -z "${changelog_dir-}" ]; then
    if git cat-file -e "$BASE_SHA:changelog.d" 2>/dev/null; then
        changelog_dir="changelog.d/"
    else
        changelog_dir=".changes/"
    fi
fi
frag_label="${changelog_dir%/}"
layout_check_path() {
    local p="$1" rest
    case "$p" in docs/*.md) ;; *) return 0 ;; esac
    rest="${p#docs/}"
    case "$rest" in */*) return 0 ;; esac
    case "$rest" in
    README.md | index.md | CONTRIBUTING.md | SECURITY.md | CODE_OF_CONDUCT.md | SUPPORT.md | SYSTEM-DESIGN.md | FEATURES.md | SECURITY-TRANSPARENCY.md | WHITEPAPER.md | QUALITY.md | STATE.md | SECRETS.md | REQUIREMENTS-SPEC.md | CLI-TUI-DESIGN.md)
        return 0
        ;;
    [0-9][0-9][0-9]-*.md | [0-9][0-9][0-9][0-9]-*.md)
        layout_bad="${layout_bad}      $p: put decision records in docs/decisions/
"
        ;;
    SPEC-*.md)
        layout_bad="${layout_bad}      $p: put specs in docs/specs/
"
        ;;
    *)
        layout_bad="${layout_bad}      $p: put it in a docs/ subfolder (docs/decisions/, docs/design/, docs/product/, docs/specs/, docs/team/, docs/research/, or docs/verification/)
"
        ;;
    esac
}
while IFS=$'\t' read -r status p1 p2; do
    [ -n "$status" ] || continue
    path="${p2:-$p1}"
    all_paths="${all_paths}${p1}
${path}
"
    while IFS= read -r pp; do
        [ -n "$pp" ] || continue
        case "$p1" in "$pp"*) product=1 ;; esac
        case "$path" in "$pp"*) product=1 ;; esac
    done <<EOF
$product_paths
EOF
    if [ "$p1" = CHANGELOG.md ] || [ "$path" = CHANGELOG.md ]; then changelog=1; fi
    case "$status" in D*) continue ;; esac
    case "$status" in A* | R*) layout_check_path "$path" ;; esac
    case "$path" in
    docs/verification/README.md | docs/verification/*/README.md) ;;
    docs/verification/INDEX.md | docs/verification/*/INDEX.md | docs/verification/index.md | docs/verification/*/index.md | docs/verification/MATERIAL-INDEX.md | docs/verification/*/MATERIAL-INDEX.md)
        if [ -z "$proof_index_files" ]; then
            proof_index_files="$path"
        else
            proof_index_files="${proof_index_files}, ${path}"
        fi ;;
    docs/verification/*.md) proof_files="${proof_files}${path}
" ;;
    _meta/BACKLOG.md) board=1 ;;
    "${changelog_dir}"README.md | "${changelog_dir}"*/*) ;;
    "${changelog_dir}"*.md) fragment_files="${fragment_files}${path}
" ;;
    esac
    first="$(git show "$HEAD_SHA:$path" 2>/dev/null | sed -n 1p)"
    if grep -Eq '^#![[:space:]]*([^ ]*/)?(env +)?(ba)?sh([[:space:]]|$)' <<<"$first"; then
        shell_files="${shell_files}${path}
"
    fi
done <<EOF
$name_status
EOF
if [ -n "$(printf '%s' "$all_paths" | nondoc_paths)" ]; then behavior=1; fi

# 1. title (MRG-02)
title_re='^(feat|fix|refactor|docs|test|chore|ci|build|perf)(\([a-z0-9._/-]+\))?: .+'
title_len="$(
    exec 2>/dev/null
    probe=$'\xc3\xa9'
    for loc in C.UTF-8 en_US.UTF-8 UTF-8; do
        LC_ALL="$loc"
        if [ "${#probe}" -eq 1 ]; then
            break
        fi
    done
    printf '%s' "${#title}"
)"
if [[ "$title" =~ $title_re ]] && [ "$title_len" -le 72 ]; then
    ok "title is a conventional commit subject"
else
    fail "title (MRG-02): \"$title\" is not type(scope): subject with a known type and 72 characters or less ($title_len now)" \
        "rename the PR, for example: gh pr edit <number> --title 'fix(scripts): short subject'"
fi

# 2. proof (VER-02, VER-03). The file is read from HEAD_SHA.
proof_missing() { # proof_missing <path>: one missing part per line, nothing when complete
    local text
    text="$(git show "$HEAD_SHA:$1" 2>/dev/null | tr -d '\r')"
    grep -Eq '^[[:space:]]*Exit:' <<<"$text" ||
        echo 'an "Exit:" line (the real exit code of a command)'
    printf '%s\n' "$text" | awk '
        prev && /[^ \t\r\f\v]/ { found = 1 }
        { prev = ($0 ~ /^[ \t\r\f\v]*Output:/) }
        END { exit !found }' ||
        echo 'an "Output:" line followed by a non-empty line (the pasted output)'
    printf '%s\n' "$text" | awk '
        /^[ \t\f\v]*```/ || /^[ \t\f\v]*Command:/ { block_red = 0; next }
        /^[ \t\f\v]*Exit:[ \t]*[1-9][0-9]*([ \t]|$)/ { block_red = 1; next }
        /^[ \t\f\v]*Verdict: RED/ { found = 1; block_red = 0; next }
        /^[ \t\f\v]*Verdict: PASS/ {
            if (block_red) found = 1
            block_red = 0; next
        }
        /^[ \t\f\v]*Verdict:/ { block_red = 0; next }
        END { exit !found }' ||
        echo 'a line that starts "Verdict: RED" (or "Verdict: PASS" with a non-zero "Exit:" in the same block)'
    grep -Eiq 'negative control' <<<"$text" ||
        echo 'the words "negative control"'
}
noproof_reason="$(marker_reason 'no-proof:')"
noproof_short="$(marker_short 'no-proof:')"
proof_howto="how to write one: docs/verification/README.md"
if [ -n "$noproof_short" ] && [ -z "$noproof_reason" ]; then
    noproof_short="${noproof_short#x}"
    fail "no-proof (VER-05): the reason \"$noproof_short\" has ${#noproof_short} characters and needs 10 or more" \
        "write the real reason on the line: no-proof: <what changed and why it has no behavior effect, 10+ characters>. A change that does have a behavior effect adds docs/verification/<slug>.md instead"
elif [ "$behavior" -eq 0 ]; then
    ok "proof: no behavior path changed"
elif [ -n "$noproof_reason" ]; then
    ok "proof: skipped by the body line no-proof: $noproof_reason"
elif [ -z "$proof_files" ]; then
    fail "proof (VER-02): a behavior path changed and the PR adds or changes no proof file (docs/verification/<slug>.md, not README.md)" \
        "add docs/verification/<slug>.md with Command/Exit/Output/Verdict blocks and a negative control that ends \`Verdict: RED, as expected\`; $proof_howto. A change with no behavior effect puts \`no-proof: <reason, 10+ characters>\` in the PR body"
else
    proof_ok=0
    proof_good=""
    proof_report=""
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        miss="$(proof_missing "$f")"
        if [ -z "$miss" ]; then
            proof_ok=1
            proof_good="$f"
            break
        fi
        proof_report="${proof_report}      $f lacks:
$(printf '%s\n' "$miss" | sed 's/^/        - /')
"
    done <<EOF
$proof_files
EOF
    if [ "$proof_ok" -eq 1 ]; then
        ok "proof: $proof_good has Exit, Output, red negative control and verdict"
    else
        fail "proof (VER-03): no proof file in this PR holds the blocks CI looks for" \
            "complete one of these files; $proof_howto. Missing:"
        printf '%s' "$proof_report" | safe_log
    fi
fi

# 3. board link (PLAN-04)
nobrd_reason="$(marker_reason 'no-board-row:')"
closes=0
has_board_id=0
if [ "$board_prefix_invalid" -eq 1 ]; then
    fail "board (PLAN-04): board_id_prefix in ${cfg_name:-kit.toml} at the base commit is invalid" \
        'set board_id_prefix to an uppercase prefix matching ^[A-Z][A-Z0-9]{0,15}$ (for example "ID" or "FO") on the base branch, then re-run pr-shape'
else
    body_lf="${body//$'\r'/}"
    if grep -Eiq '^(closes|fixes|resolves) #[0-9]+' <<<"$body_lf"; then closes=1; fi
    if grep -Eq "(^|[^A-Za-z0-9_-])${board_prefix}-[0-9]+([^A-Za-z0-9_-]|$)" <<<"$body_lf"; then has_board_id=1; fi
    if [ "$behavior" -eq 0 ]; then
        ok "board: no behavior path changed"
    elif [ "$board" -eq 1 ]; then
        ok "board: _meta/BACKLOG.md changed"
    elif [ "$closes" -eq 1 ]; then
        ok "board: body has a Closes #<n> line"
    elif [ "$has_board_id" -eq 1 ]; then
        ok "board: body references board ID (${board_prefix}-<n>)"
    elif [ -n "$nobrd_reason" ]; then
        ok "board: no-board-row line with a reason"
    else
        nobrd_commit=""
        if [ -z "$(printf '%s' "$body" | tr -d ' \t\r\n\f\v')" ]; then
            commit_bodies="$(git log --format=%b "$BASE_SHA..$HEAD_SHA" 2>/dev/null || true)"
            nobrd_commit="$(marker_reason_in 'no-board-row:' "$commit_bodies")"
        fi
        if [ -n "$nobrd_commit" ]; then
            ok "board: no-board-row line with a reason (from commit body)"
        else
            fail "board (PLAN-04): a behavior path changed, _meta/BACKLOG.md did not, and the body has no issue or board ID link" \
                "do one of: change the row in _meta/BACKLOG.md; add a body line Closes #<n> for the issue that holds the work; reference a ${board_prefix}-<n> board ID in the body; add a body line no-board-row: <reason, 10+ characters>"
        fi
    fi
fi

# 4. dashes in added lines (binary files have no added lines in the diff)
em="$(printf '\342\200\224')"
en="$(printf '\342\200\223')"
dashes="$(git -c core.quotePath=false diff -U0 --no-color --no-ext-diff "$BASE_SHA...$HEAD_SHA" 2>/dev/null |
    LC_ALL=C awk -v em="$em" -v en="$en" '
        /^diff --git / { hdr = 1; next }
        hdr && /^\+\+\+ / { f = substr($0, 7); hdr = 0; next }
        /^\+/ { if (index($0, em) || index($0, en)) print "      " f ": " substr($0, 2, 80) }')"
if [ -z "$dashes" ]; then
    ok "dashes: none in added lines"
else
    fail "dashes: an em dash or en dash in added lines (the rule is no dashes of either kind)" \
        "replace each with a comma, colon, semicolon, parentheses or a new sentence; lines:"
    printf '%s\n' "$dashes" | sed -n 1,10p | safe_log
fi

# 5. shellcheck on changed shell scripts, read from HEAD_SHA, not the checkout
if [ -z "$shell_files" ]; then
    ok "shellcheck: no shell script changed"
elif ! command -v shellcheck >/dev/null 2>&1; then
    note "shellcheck: skipped, shellcheck is not installed on this machine"
else
    work="$(mktemp -d "${TMPDIR:-/tmp}/pr-shape.XXXXXX")"
    # --norc: a .shellcheckrc from the PR must not steer shellcheck (for
    # example external-sources to read runner files). Older shellcheck lacks it.
    norc=""
    sc_help="$(shellcheck --help 2>&1)"
    if grep -q -- '--norc' <<<"$sc_help"; then norc="--norc"; fi
    findings=""
    crashes=""
    count=0
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        count=$((count + 1))
        mkdir -p "$work/$(dirname "$f")"
        git show "$HEAD_SHA:$f" >"$work/$f" 2>/dev/null
        # Read the exit status itself: a run killed by a signal (137 is SIGKILL, usually
        # out of memory) or one that fails with no output has no findings to show.
        out="$(cd "$work" && shellcheck ${norc:+"$norc"} -S warning -- "$f" 2>&1)"
        sc_rc=$?
        if [ "$sc_rc" -ne 0 ]; then
            if [ -z "$(printf '%s' "$out" | tr -d '[:space:]')" ] || [ "$sc_rc" -gt 125 ]; then
                if [ "$sc_rc" -eq 137 ]; then
                    crashes="${crashes}${f}: shellcheck exited 137 (SIGKILL, usually out of memory); no findings were read
"
                elif [ "$sc_rc" -gt 128 ]; then
                    crashes="${crashes}${f}: shellcheck exited ${sc_rc} (killed by signal $((sc_rc - 128))); no findings were read
"
                else
                    crashes="${crashes}${f}: shellcheck exited ${sc_rc} with no output; no findings were read
"
                fi
            else
                findings="${findings}${out}
"
            fi
        fi
    done <<EOF
$shell_files
EOF
    if [ -n "$crashes" ]; then
        fail "shellcheck: did not finish on a changed shell script (a crash or a kill, not a warning finding)" \
            "give the runner more memory or run shellcheck -S warning <file> by hand; exit codes:"
        printf '%s%s' "$crashes" "$findings" | sed -n 1,30p | sed 's/^/      /' | safe_log
    elif [ -z "$findings" ]; then
        ok "shellcheck: $count shell script(s) clean at severity warning"
    else
        fail "shellcheck: findings at severity warning in a changed shell script" \
            "run shellcheck -S warning <file> and fix each finding; findings:"
        printf '%s' "$findings" | sed -n 1,30p | sed 's/^/      /' | safe_log
    fi
fi

# 6. evidence stays in the PR (VER-04). A link into an evidence branch fails the
# PR: a blob, tree or raw URL on a branch named pr-evidence or evidence/..., or
# on any ref with a pr-<n>/ top folder.
evidence_urls="$(printf '%s\n' "$body" |
    { grep -oE "https?://[^])\"'<> [:space:]]+" || true; } |
    { grep -E '/(blob|tree|raw|blame|commits)/(pr-evidence|evidence/)|/(blob|tree|raw)/[^/]+/pr-[0-9]+/|^https?://raw\.githubusercontent\.com/[^/]+/[^/]+/[^/]+/pr-[0-9]+/' || true; } |
    sort -u)"
if [ -z "$evidence_urls" ]; then
    ok "evidence: the body links no evidence branch"
else
    fail "evidence (VER-04): the body links a file on an evidence branch (pr-evidence, evidence/..., or a pr-<n>/ folder); nothing goes to a side branch" \
        "commit the image under docs/verification/<slug>/ in this PR and link it by the head sha: https://github.com/<owner>/<repo>/blob/$HEAD_SHA/docs/verification/<slug>/<file>.png?raw=true . Links:"
    printf '%s\n' "$evidence_urls" | sed -n 1,10p | sed 's/^/      /' | safe_log
fi

# 7. changelog (REL-01, REL-02): feature and fix PRs never edit CHANGELOG.md,
# so parallel PRs never conflict on it. A user-facing change may add a fragment
# changelog.d/<issue-or-slug>.md (optional); release-notes.sh reads fragments for
# Unreleased, and the release PR folds them into CHANGELOG.md and deletes them.
# A release PR is named by its title, by a CHANGELOG.md diff that adds a
# `## [<version>]` heading, or by a `changelog-release-ok:` line in the body or
# a commit body. changelog_paths (or the older product_paths) in kit.toml at BASE_SHA only adds a note.
tag_re='^[-*] [a-z][a-z0-9-]*: '
release_pr=""
if grep -Eq '^(release(\([a-z0-9._/-]+\))?: |chore\(release\): |chore: release)' <<<"$title"; then
    release_pr="the title names a release"
elif [ "$changelog" -eq 1 ] && new_heads="$(git -c core.quotePath=false diff -U0 --no-color --no-ext-diff "$BASE_SHA...$HEAD_SHA" -- CHANGELOG.md 2>/dev/null |
    sed -n 's/^+\(## \[v\{0,1\}[0-9].*\)$/\1/p' |
    grep -Fxv -f <(git show "$BASE_SHA:CHANGELOG.md" 2>/dev/null) || true)" && [ -n "$new_heads" ]; then
    # A heading already on the base tip came from main, not from this PR.
    release_pr="the CHANGELOG.md diff adds a versioned section heading"
else
    release_ok_reason="$(marker_reason 'changelog-release-ok:')"
    if [ -z "$release_ok_reason" ]; then
        release_ok_reason="$(marker_reason_in 'changelog-release-ok:' "$(git log --format=%B "$BASE_SHA..$HEAD_SHA" 2>/dev/null)")"
    fi
    if [ -n "$release_ok_reason" ]; then release_pr="changelog-release-ok: $release_ok_reason"; fi
fi
if [ -n "$cfg_invalid" ]; then
    fail "changelog (REL-01): $cfg_invalid at the base commit is malformed or unreadable, so $paths_key is unknown" \
        "fix $cfg_invalid on the base branch$cfg_hint, then re-run pr-shape"
fi
if [ "$changelog" -eq 1 ] && [ -z "$release_pr" ]; then
    fail "changelog-edit (REL-01): a feature or fix PR edits CHANGELOG.md directly; only a release PR does, so parallel PRs never conflict on it" \
        "drop the CHANGELOG.md change by restoring the merge-base copy (git checkout \"\$(git merge-base origin/main HEAD)\" -- CHANGELOG.md; never the newer origin/main copy, which still counts as an edit) and, if users should read about it, add ${changelog_dir}<issue-or-slug>.md with one tagged bullet per line, for example: - app: what changed for a user"
elif [ "$changelog" -eq 1 ]; then
    ok "changelog: a release PR may edit CHANGELOG.md ($release_pr)"
fi
bad_fragments=""
while IFS= read -r frag; do
    [ -n "$frag" ] || continue
    frag_bad="$(git show "$HEAD_SHA:$frag" 2>/dev/null | awk -v re="$tag_re" -v f="$frag" '
        /^[ \t]*$/ { next }
        $0 !~ re { print "      " f " line " NR ": " substr($0, 1, 80) }')"
    if [ -n "$frag_bad" ]; then bad_fragments="${bad_fragments}${frag_bad}
"; fi
done <<EOF
$fragment_files
EOF
if [ -n "$bad_fragments" ]; then
    fail "changelog-fragment (REL-02): a line in a ${frag_label} fragment is not a tagged bullet" \
        "write each line as a lowercase tag, a colon and the change, for example: - app: what changed for a user; lines:"
    printf '%s' "$bad_fragments" | sed -n 1,10p | safe_log
elif [ -n "$fragment_files" ]; then
    ok "changelog: ${frag_label} fragments hold tagged bullets"
elif [ "$product" -eq 1 ] && [ "$changelog" -eq 0 ]; then
    note "changelog: a product path changed with no ${frag_label} fragment; add ${changelog_dir}<issue-or-slug>.md (optional) if users should read about it"
elif [ "$changelog" -eq 0 ]; then
    ok "changelog: CHANGELOG.md untouched"
fi

# 7b. proof-index (VER-02): do not commit hand-maintained proof indexes under docs/verification/.
if [ -n "$proof_index_files" ]; then
    proof_index_reason="$(marker_reason 'proof-index-ok:')"
    if [ -z "$proof_index_reason" ]; then
        proof_index_reason="$(marker_reason_in 'proof-index-ok:' "$(git log --format=%B "$BASE_SHA..$HEAD_SHA" 2>/dev/null)")"
    fi
    if [ -n "$proof_index_reason" ]; then
        ok "proof-index: proof index edit allowed (proof-index-ok: $proof_index_reason)"
    else
        fail "proof-index (VER-02): a PR adds or edits a proof index ($proof_index_files); generate it instead so parallel PRs never conflict" \
            "drop the committed proof index edit and run bash scripts/proof-index.sh to generate on demand, or explain in the PR body with proof-index-ok: <reason, 10+ characters>"
    fi
fi

# 8. rule mirror (BLD-02): AGENTS.md and docs/team/TEAM-WORKFLOW.md cite the
# same rule IDs. It runs when either file changes in the PR.
touched() { grep -Fxq -- "$1" <<<"$all_paths"; }
if touched AGENTS.md || touched docs/team/TEAM-WORKFLOW.md; then
    rule_ids() { git show "$HEAD_SHA:$1" 2>/dev/null | { grep -oE '(IDEA|DSN|PLAN|BLD|VER|MRG|CI|REL|OPS)-[0-9]{2}' || true; } | sort -u; }
    if ! git cat-file -e "$HEAD_SHA:AGENTS.md" 2>/dev/null; then
        note "mirror: AGENTS.md is not in this PR's head, so there is nothing to mirror"
    elif ! git cat-file -e "$HEAD_SHA:docs/team/TEAM-WORKFLOW.md" 2>/dev/null; then
        fail "mirror (BLD-02): docs/team/TEAM-WORKFLOW.md does not exist" \
            "add docs/team/TEAM-WORKFLOW.md: the reasons behind each rule, citing the same rule IDs as AGENTS.md"
    else
        only_agents="$(comm -23 <(rule_ids AGENTS.md) <(rule_ids docs/team/TEAM-WORKFLOW.md) | tr '\n' ' ')"
        only_workflow="$(comm -13 <(rule_ids AGENTS.md) <(rule_ids docs/team/TEAM-WORKFLOW.md) | tr '\n' ' ')"
        if [ -z "$only_agents$only_workflow" ]; then
            ok "mirror: AGENTS.md and TEAM-WORKFLOW.md cite the same rule IDs"
        else
            fail "mirror (BLD-02): AGENTS.md and docs/team/TEAM-WORKFLOW.md cite different rule IDs. Only in AGENTS.md: ${only_agents:-none}. Only in TEAM-WORKFLOW.md: ${only_workflow:-none}" \
                "give each ID that is only in AGENTS.md a row in TEAM-WORKFLOW.md (the reason for the rule), and drop or add the ID that is only in TEAM-WORKFLOW.md"
        fi
    fi
else
    ok "mirror: neither AGENTS.md nor TEAM-WORKFLOW.md changed"
fi

# 9. docs layout: newly added or renamed markdown files directly under docs/
# must be well-known top-level docs or sit in a docs/ subfolder.
if [ -z "$layout_bad" ]; then
    ok "layout: no stray markdown file added directly under docs/"
else
    fail "layout: the PR adds a markdown file directly under docs/ outside the standard docs layout" \
        "move each file into a docs/ folder (for example docs/decisions/, docs/design/, docs/product/, docs/specs/, docs/team/, docs/research/, or docs/verification/)"
    printf '%s' "$layout_bad" | sed -n 1,10p | safe_log
fi

# 10. docs ownership: reads [docs.ownership] directly from BASE_SHA:kit.toml
# independent of kit_toml_state (no repokit.toml fallback).
docs_match_pat() {
    case "$2" in
    */)
        case "$1" in "$2"*) return 0 ;; esac
        ;;
    *)
        # shellcheck disable=SC2254 # pattern is an ownership glob where * crosses /
        case "$1" in $2) return 0 ;; esac
        ;;
    esac
    return 1
}

docs_unchanged_parse() {
    local line raw res len trimmed valid="" has_short=0
    while IFS= read -r line; do
        line="${line%$'\r'}"
        case "$line" in
        "docs-unchanged:"*)
            raw="${line#"docs-unchanged:"}"
            res="$(
                exec 2>/dev/null
                probe=$'\xc3\xa9'
                for loc in C.UTF-8 en_US.UTF-8 UTF-8; do
                    LC_ALL="$loc"
                    if [ "${#probe}" -eq 1 ]; then
                        break
                    fi
                done
                s="$raw"
                s="${s#"${s%%[![:space:]]*}"}"
                s="${s%"${s##*[![:space:]]}"}"
                printf '%d\t%s' "${#s}" "$s"
            )"
            len="${res%%$'\t'*}"
            trimmed="${res#*$'\t'}"
            if [ "$len" -ge 10 ]; then
                if [ -z "$valid" ]; then valid="$trimmed"; fi
            else
                has_short=1
            fi
            ;;
        esac
    done <<EOF
$body
EOF
    if [ -n "$valid" ]; then
        printf 'ok\t%s' "$valid"
    elif [ "$has_short" -eq 1 ]; then
        printf 'short\t'
    else
        printf 'none\t'
    fi
}

docs_own_state="none"
docs_own_rows=""
if git cat-file -e "$BASE_SHA:kit.toml" 2>/dev/null; then
    if docs_raw_kit="$(git show "$BASE_SHA:kit.toml" 2>/dev/null)"; then
        if docs_own_rows="$(printf '%s\n' "$docs_raw_kit" | docs_ownership_read)"; then
            if [ -n "$docs_own_rows" ]; then
                docs_own_state="ok"
            fi
        else
            docs_own_state="invalid"
        fi
    else
        docs_own_state="invalid"
    fi
fi

if [ "$docs_own_state" = "invalid" ]; then
    fail "docs: kit.toml [docs.ownership] at base is not readable" \
        "$(toml_fix '[docs.ownership]')"
elif [ "$docs_own_state" = "none" ]; then
    ok "docs: no ownership map"
else
    du_res="$(docs_unchanged_parse)"
    du_state="${du_res%%$'\t'*}"
    du_reason="${du_res#*$'\t'}"
    if [ "$du_state" = "short" ]; then
        fail "docs: docs-unchanged: needs a reason of 10 or more characters" \
            "write a real reason on the line: docs-unchanged: <reason, 10+ characters>"
    else
        fired_count=0
        has_require=0
        primary_code=""
        primary_docs=""
        fired_paths=""

        eval_docs_rule() {
            local r_codes="$1" r_docs="$2" r_sev="$3"
            local p pat first_code="" matched_codes="" doc_changed=0 docs_csv=""
            while IFS= read -r p; do
                [ -n "$p" ] || continue
                while IFS= read -r pat; do
                    [ -n "$pat" ] || continue
                    if docs_match_pat "$p" "$pat"; then
                        if [ -z "$first_code" ]; then first_code="$p"; fi
                        matched_codes="${matched_codes}${p}
"
                        break
                    fi
                done <<EOF
$r_codes
EOF
            done <<EOF
$all_paths
EOF
            [ -n "$first_code" ] || return 0
            while IFS= read -r p; do
                [ -n "$p" ] || continue
                while IFS= read -r pat; do
                    [ -n "$pat" ] || continue
                    if docs_match_pat "$p" "$pat"; then
                        doc_changed=1
                        break
                    fi
                done <<EOF
$r_docs
EOF
                [ "$doc_changed" -eq 0 ] || break
            done <<EOF
$all_paths
EOF
            [ "$doc_changed" -eq 0 ] || return 0
            while IFS= read -r pat; do
                [ -n "$pat" ] || continue
                docs_csv="${docs_csv:+$docs_csv, }$pat"
            done <<EOF
$r_docs
EOF
            fired_paths="${fired_paths}${matched_codes}"
            if [ "$r_sev" = "require" ] && [ "$has_require" -eq 0 ]; then
                has_require=1
                primary_code="$first_code"
                primary_docs="$docs_csv"
            elif [ "$fired_count" -eq 0 ]; then
                primary_code="$first_code"
                primary_docs="$docs_csv"
            fi
            fired_count=$((fired_count + 1))
        }

        cur_ridx="" cur_codes="" cur_docs="" cur_sev="warn"
        while IFS=$'\t' read -r rtype ridx rkey rval; do
            [ "$rtype" = "rule" ] || continue
            if [ -n "$cur_ridx" ] && [ "$ridx" != "$cur_ridx" ]; then
                eval_docs_rule "$cur_codes" "$cur_docs" "$cur_sev"
                cur_codes=""; cur_docs=""; cur_sev="warn"
            fi
            cur_ridx="$ridx"
            case "$rkey" in
            code) cur_codes="${cur_codes}${rval}
" ;;
            docs) cur_docs="${cur_docs}${rval}
" ;;
            severity) cur_sev="$rval" ;;
            esac
        done <<EOF
$docs_own_rows
EOF
        if [ -n "$cur_ridx" ]; then
            eval_docs_rule "$cur_codes" "$cur_docs" "$cur_sev"
        fi

        if [ "$fired_count" -eq 0 ]; then
            ok "docs: mapped docs are up to date"
        elif [ "$du_state" = "ok" ]; then
            distinct_n="$(printf '%s' "$fired_paths" | awk 'NF && !seen[$0]++ { n++ } END { print n + 0 }')"
            ok "docs: $distinct_n mapped paths changed, docs-unchanged: $du_reason"
        elif [ "$has_require" -eq 1 ]; then
            fail "docs: $primary_code changed, $primary_docs did not" \
                "update $primary_docs, or add a line 'docs-unchanged: <reason, 10+ characters>' to the PR body"
        else
            warn "docs: $primary_code changed, $primary_docs did not" \
                "update $primary_docs, or add a line 'docs-unchanged: <reason, 10+ characters>' to the PR body"
        fi
    fi
fi

# 11. agent-text: the bytes an agent loads on every session. It runs only when
# the PR touches one of the four files, reads sizes from git objects (a symlink,
# a gitlink or a missing path counts 0), uses integer math only and never fails.
agent_files='AGENTS.md
.cursor/rules/repokit.mdc
GEMINI.md
.claude/memory/MEMORY.md'
agent_touched=0
while IFS= read -r af; do
    if touched "$af"; then agent_touched=1; fi
done <<EOF
$agent_files
EOF
agent_size() { # agent_size <sha> <path>: the blob size, else 0
    local row mode size
    row="$(git ls-tree "$1" -- "$2" 2>/dev/null)" || {
        echo 0
        return 0
    }
    mode="${row%% *}"
    case "$mode" in
    100644 | 100755)
        size="$(git cat-file -s "$1:$2" 2>/dev/null)" || size=0
        echo "${size:-0}"
        ;;
    *) echo 0 ;;
    esac
}
if [ "$agent_touched" -eq 1 ]; then
    agent_base=0 agent_head=0
    while IFS= read -r af; do
        agent_base=$((agent_base + $(agent_size "$BASE_SHA" "$af")))
        agent_head=$((agent_head + $(agent_size "$HEAD_SHA" "$af")))
    done <<EOF
$agent_files
EOF
    agent_delta=$((agent_head - agent_base))
    if [ "$agent_base" -eq 0 ] && [ "$agent_head" -eq 0 ]; then
        ok "agent-text: no always-loaded text"
    elif [ "$agent_base" -eq 0 ]; then
        printf 'warn  %s\n' "agent-text: always-loaded agent text added: $agent_head B"
    else
        agent_pct=$((agent_delta * 100 / agent_base))
        if [ $((agent_delta * 100)) -gt $((15 * agent_base)) ]; then
            warn "agent-text: always-loaded agent text grew ${agent_pct}% ($agent_base B -> $agent_head B)" \
                "move detail into a skill or a linked doc; always-loaded text is read on every agent session"
        else
            agent_sign=""
            if [ "$agent_pct" -gt 0 ]; then agent_sign="+"; fi
            ok "agent-text: $agent_base B -> $agent_head B (${agent_sign}${agent_pct}%)"
        fi
    fi
fi

echo "pr-shape: $fails failed"
[ "$fails" -eq 0 ]
