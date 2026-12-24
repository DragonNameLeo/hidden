#!/usr/bin/env bash
# pr-merge.sh - the merge guard (MRG-03, MRG-04, MRG-06). Squash-merge a PR only when it is safe.
#
#   bash scripts/pr-merge.sh <number>            check, then merge and delete the branch
#   bash scripts/pr-merge.sh --wait <number>     wait for pending checks, then check and merge
#   bash scripts/pr-merge.sh --dry-run <number>  print the verdict, merge nothing
#   bash scripts/pr-merge.sh --dry-run --all     print one verdict line per open PR, merge nothing
#   bash scripts/pr-merge.sh --refresh <number>  re-request stale runs and exit 1
#   bash scripts/pr-merge.sh --expect-head=<sha> <number>
#   bash scripts/pr-merge.sh --require-check=<name> <number>
#   bash scripts/pr-merge.sh --allow-harness-change=<head sha> <number>
#   bash scripts/pr-merge.sh --help
#
# Refuses a draft, a failing or pending check, and a merge conflict. --wait polls
# the PR's check rollup until a check has registered, none is pending and GitHub
# has computed mergeability, then judges as usual; --timeout <seconds> (default 900) bounds
# the wait: on a timeout it exits 1 and names the checks still pending.
# PR_MERGE_POLL_SECS sets the poll interval (default 15).
# It also refuses (MRG-06) a PR that changes the harness: scripts/, .github/,
# .githooks/, .claude/, .agents/, .codex/, .gemini/, .repokit/ (except the one exact
# path .repokit/doc-state.json, which doc-check --changed guards), .cursor/rules/, _meta/next-id, a
# .gitattributes, kit.toml or repokit.toml (the settings the guards read, the
# secret-scan exclusions among them) or the preset file they name, unless a
# person who read that diff names the PR head sha in the flag above: the guard
# cannot be edited by the change it judges.
# A changed-file list that cannot be read in full is refused, and no flag
# clears that: the part that was not read could hold a door.
# And it refuses (MRG-04) a PR that changes a path in protected_paths of kit.toml
# (or the older door_paths; [repo], or legacy repokit.toml, read from the PR's
# base branch, so the PR cannot edit its own list) unless the body has a line
# `Protected path: <name>. Second approver: #<login>` (the older line
# `One-way door: <name>. Second yes: #<login>` counts too) and <login>, who is not the
# author, approved the PR head (their latest review is an approval of that
# commit, not of an older one). <login> is one of `maintainers`; with no list,
# GitHub says <login> is an owner, member or collaborator of the repo.
# A repo whose kit.toml (or legacy repokit.toml, read from the base branch)
# lists exactly one login in `maintainers` has a sole maintainer: a door PR
# (MRG-04) then needs no second-approver line and no second approval, because the
# maintainer's own merge is the yes. The mode comes from that file alone, never
# from who runs this.
# MRG-06 is not relaxed: a harness PR still needs --allow-harness-change=<head sha>.
# With two or more maintainers, or no list, the rules above stand.
# The merge is pinned to the head that was judged, so a push after the check
# makes GitHub refuse it.
# A PR head behind its base branch merges only when GitHub says MERGEABLE and
# no file changed on the base since the merge base is also changed by the PR
# (local git, full lists; a lookup that fails refuses). CI on the base branch
# is the safety net, so turn off "Require branches to be up to date before
# merging" in branch protection. With ci = "local" no CI runs on the base, so
# a behind PR is refused as before. PR_MERGE_REMOTE names the remote to fetch
# (default origin).
# Needs gh and git. Exit 0 merged (or dry run clean), 1 refused, 2 bad usage.

# Contract 3 adds the docs-only overlap carve-out and one-pass squashed stack
# rebuild with byte-identical diff carry-over. Contract 4 adds cadence routing
# from [repo.gates] in Go: independent_check_context is required on door, wave and
# strict PRs, and --batch-check names a fallback check for protected and batch
# PRs (--cadence-check is the older spelling and prints one deprecation line to
# stderr). This Bash fallback cannot resolve the cadence, so it fails closed: it
# refuses a base config that sets independent_check_context or a preset and
# rejects both flags. Contract 5 reuses the green independent check of an approved
# parent when it is a trusted commit status in Go; this Bash fallback reuses
# check runs only, so it fails closed on a status. Contract 6 adds agent_author
# and the recorded-yes path (an approving review on the exact head commit or an
# unedited maintainer "Second yes: <head>" comment on a sole-maintainer or
# agent_author PR) for MRG-06 and MRG-04.
#
# sha256_hex_pipe: compute lowercase sha256 hex digest from stdin.
sha256_hex_pipe() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum | awk '{print $1}'
    else
        shasum -a 256 | awk '{print $1}'
    fi
}

short_oid() {
    printf '%s' "${1:-}" | cut -c1-12
}

# join_comma <item...>: prints non-empty arguments joined with ", ".
join_comma() {
    local out="" item
    for item in "$@"; do
        [ -n "$item" ] || continue
        out="${out}${out:+, }$item"
    done
    printf '%s' "$out"
}

# doc_only_paths <path...>: exit 0 when every path argument is documentation whose clean
# textual merge is safe to trust: docs/**/*.md, <changelog_dir>/*.md, or top-level *.md.
doc_only_paths() {
    local path seen=0 cdir="${DOC_CHANGELOG_DIR:-}"
    for path in "$@"; do
        [ -n "$path" ] || continue
        seen=1
        case "$path" in
        docs/*.md) ;;
        */*)
            if [ -n "$cdir" ]; then
                case "$path" in
                "${cdir}"*/*.md) return 1 ;;
                "${cdir}"*.md) ;;
                *) return 1 ;;
                esac
            else
                case "$path" in
                .changes/*/*.md | changelog.d/*/*.md) return 1 ;;
                .changes/*.md | changelog.d/*.md) ;;
                *) return 1 ;;
                esac
            fi
            ;;
        *.md) ;;
        *) return 1 ;;
        esac
    done
    [ "$seen" -eq 1 ]
}

# git_diff_names_z <outfile> <git diff args...>: write sorted, unique NUL-delimited
# paths from `git -c core.quotePath=false diff -z --no-renames --name-only` into <outfile>.
git_diff_names_z() {
    local outfile="$1" raw_file
    shift
    raw_file="$(mktemp "$PR_MERGE_TMP/names.XXXXXX")" || return 1
    if ! git -c core.quotePath=false diff -z --no-renames --name-only "$@" >"$raw_file" 2>/dev/null; then
        rm -f "$raw_file"
        return 1
    fi
    if ! LC_ALL=C sort -zu "$raw_file" >"$outfile" 2>/dev/null; then
        rm -f "$raw_file"
        return 1
    fi
    rm -f "$raw_file"
    return 0
}

# git_diff_status_paths_z <outfile> <rev1> <rev2>: write sorted, unique NUL-delimited
# paths (both old and new on renames and copies) from `git -c core.quotePath=false diff -z --name-status`.
git_diff_status_paths_z() {
    local outfile="$1" rev1="$2" rev2="$3" raw_file flat_file st p1 p2
    raw_file="$(mktemp "$PR_MERGE_TMP/status.XXXXXX")" || return 1
    flat_file="$(mktemp "$PR_MERGE_TMP/status-flat.XXXXXX")" || {
        rm -f "$raw_file"
        return 1
    }
    if ! git -c core.quotePath=false diff -z --name-status "$rev1" "$rev2" >"$raw_file" 2>/dev/null; then
        rm -f "$raw_file" "$flat_file"
        return 1
    fi
    while IFS= read -r -d '' st; do
        [ -n "$st" ] || continue
        IFS= read -r -d '' p1 || break
        [ -z "$p1" ] || printf '%s\0' "$p1" >>"$flat_file"
        case "$st" in
        R* | C*)
            IFS= read -r -d '' p2 || break
            [ -z "$p2" ] || printf '%s\0' "$p2" >>"$flat_file"
            ;;
        esac
    done <"$raw_file"
    rm -f "$raw_file"
    if ! LC_ALL=C sort -zu "$flat_file" >"$outfile" 2>/dev/null; then
        rm -f "$flat_file"
        return 1
    fi
    rm -f "$flat_file"
    return 0
}

# intersect_nul_files <sorted_uniq_a> <sorted_uniq_b> <out_file>: write NUL-delimited
# paths present in both sorted, unique NUL-delimited files.
intersect_nul_files() {
    local file_a="$1" file_b="$2" out_file="$3" merged_file cur prev="" has_prev=0
    merged_file="$(mktemp "$PR_MERGE_TMP/inter.XXXXXX")" || return 1
    if ! LC_ALL=C sort -z "$file_a" "$file_b" >"$merged_file" 2>/dev/null; then
        rm -f "$merged_file"
        return 1
    fi
    : >"$out_file"
    while IFS= read -r -d '' cur; do
        [ -n "$cur" ] || continue
        if [ "$has_prev" -eq 1 ] && [ "$cur" = "$prev" ]; then
            printf '%s\0' "$cur" >>"$out_file"
            has_prev=0
            continue
        fi
        prev="$cur"
        has_prev=1
    done <"$merged_file"
    rm -f "$merged_file"
    return 0
}

# diff_binary_sha256 <base_spec> <head_spec>: prints sha256 hex of raw binary diff,
# or empty if diff is empty. Exits non-zero if git diff fails.
diff_binary_sha256() {
    local base_spec="$1" head_spec="$2" tmp_bytes sum
    tmp_bytes="$(mktemp "$PR_MERGE_TMP/diff.XXXXXX")" || return 1
    if ! git diff --binary --no-renames "$base_spec" "$head_spec" >"$tmp_bytes" 2>/dev/null; then
        rm -f "$tmp_bytes"
        return 1
    fi
    if [ ! -s "$tmp_bytes" ]; then
        rm -f "$tmp_bytes"
        return 0
    fi
    sum="$(sha256_hex_pipe <"$tmp_bytes")"
    rm -f "$tmp_bytes"
    printf '%s' "$sum"
}

# detect_squashed_stack <merge_base> <base_oid> <head_oid>
# Outputs the newest first-parent ancestor S strictly between merge_base and
# head_oid^ whose 3-way merge-tree with base_oid equals base_oid^{tree}.
detect_squashed_stack() {
    local mb="$1" base_oid="$2" head_oid="$3" base_tree anc cand mt_out mt_first mt_rc
    [ -n "$mb" ] && [ -n "$base_oid" ] && [ -n "$head_oid" ] || return 0
    base_tree="$(git rev-parse --verify --quiet "${base_oid}^{tree}" 2>/dev/null || true)"
    [ -n "$base_tree" ] || return 0
    anc="$(git rev-list --first-parent --max-count=64 "${mb}..${head_oid}^" 2>/dev/null || true)"
    [ -n "$anc" ] || return 0
    while IFS= read -r cand; do
        [ -n "$cand" ] || continue
        mt_rc=0
        mt_out="$(git -c merge.renames=false merge-tree --write-tree --no-messages --merge-base="$mb" "$base_oid" "$cand" 2>/dev/null)" || mt_rc=$?
        [ "$mt_rc" -eq 0 ] || continue
        mt_first="$(printf '%s\n' "$mt_out" | sed -n 1p)"
        if [ "$mt_first" = "$base_tree" ]; then
            printf '%s' "$cand"
            return 0
        fi
    done <<EOF
$anc
EOF
}

STACK_ACTIVE=0
STACK_SOURCE_HEAD=""
STACK_BASE=""
STACK_BASE_OID=""
STACK_REBUILT_TREE=""
STACK_OWNED_DIFF_SHA=""
STACK_REBUILT_DIFF_SHA=""
STACK_OWNED_FILES=()
STACK_DRIFT_SHARED=()
STACK_DRIFT_DIFF=()
STACK_DRIFT_STATE="ok"

# stack_plain_merge_drift <merge_base> <stack_base> <base_oid> <head_oid> <rebuilt_tree> <owned_names_file>
# Exits 0 only when no owned file changed in merge_base..stack_base or rebuilt content matches a plain merge-base merge.
stack_plain_merge_drift() {
    local mb="$1" sb="$2" base_oid="$3" head_oid="$4" rebuilt_tree="$5" owned_file="$6"
    local lower_file shared_file diff_file mt_out mt_rc plain_out plain_tree plain_rc f
    local -a pathspecs=()
    STACK_DRIFT_SHARED=()
    STACK_DRIFT_DIFF=()
    STACK_DRIFT_STATE="ok"
    lower_file="$(mktemp "$PR_MERGE_TMP/lower.XXXXXX")" || {
        STACK_DRIFT_STATE="err"
        return 1
    }
    shared_file="$(mktemp "$PR_MERGE_TMP/shared.XXXXXX")" || {
        rm -f "$lower_file"
        STACK_DRIFT_STATE="err"
        return 1
    }
    if ! git_diff_names_z "$lower_file" "$mb" "$sb" ||
        ! intersect_nul_files "$lower_file" "$owned_file" "$shared_file"; then
        rm -f "$lower_file" "$shared_file"
        STACK_DRIFT_STATE="err"
        return 1
    fi
    rm -f "$lower_file"
    while IFS= read -r -d '' f; do
        [ -n "$f" ] || continue
        STACK_DRIFT_SHARED+=("$f")
        pathspecs+=(":(top,literal)$f")
    done <"$shared_file"
    rm -f "$shared_file"
    [ "${#STACK_DRIFT_SHARED[@]}" -gt 0 ] || return 0
    if [ -z "$rebuilt_tree" ]; then
        mt_rc=0
        mt_out="$(git -c merge.renames=false merge-tree --write-tree --no-messages --merge-base="$sb" "$base_oid" "$head_oid" 2>/dev/null)" || mt_rc=$?
        rebuilt_tree="$(printf '%s\n' "$mt_out" | sed -n 1p)"
        if [ "$mt_rc" -ne 0 ] || [ -z "$rebuilt_tree" ]; then
            STACK_DRIFT_STATE="plain_failed"
            return 1
        fi
    fi
    plain_rc=0
    plain_out="$(git -c merge.renames=false merge-tree --write-tree --no-messages --merge-base="$mb" "$base_oid" "$head_oid" 2>/dev/null)" || plain_rc=$?
    plain_tree="$(printf '%s\n' "$plain_out" | sed -n 1p)"
    if [ "$plain_rc" -ne 0 ] || [ -z "$plain_tree" ]; then
        STACK_DRIFT_STATE="plain_failed"
        return 1
    fi
    diff_file="$(mktemp "$PR_MERGE_TMP/drift.XXXXXX")" || {
        STACK_DRIFT_STATE="err"
        return 1
    }
    if ! git_diff_names_z "$diff_file" "$rebuilt_tree" "$plain_tree" -- "${pathspecs[@]}"; then
        rm -f "$diff_file"
        STACK_DRIFT_STATE="err"
        return 1
    fi
    while IFS= read -r -d '' f; do
        [ -n "$f" ] && STACK_DRIFT_DIFF+=("$f")
    done <"$diff_file"
    rm -f "$diff_file"
    if [ "${#STACK_DRIFT_DIFF[@]}" -gt 0 ]; then
        STACK_DRIFT_STATE="differs"
        return 1
    fi
    return 0
}

# behind_base_check <behind_by> <mergeable> <base branch> <head oid> <pr number> <ci mode> [<head_ref> <is_cross_repo>]
# judges a PR head that is behind its base or plans a squashed-stack rebuild.
behind_base_check() {
    local behind="$1" mergeable="$2" base="$3" head_oid="$4" pr="$5" ci_mode="$6"
    local head_ref="${7:-}" is_cross_repo="${8:-false}"
    local remote="${PR_MERGE_REMOTE:-origin}" base_oid merge_base overlap_list
    local mt_out merged_tree mt_rc stack_base stack_overlap_list owned_hash rebuilt_hash drift_list
    local owned_file main_since_file owned_status_file overlap_file main_file pr_file f
    local -a stack_overlap_arr=() overlap_arr=()
    STACK_ACTIVE=0
    STACK_SOURCE_HEAD=""
    STACK_BASE=""
    STACK_BASE_OID=""
    STACK_REBUILT_TREE=""
    STACK_OWNED_DIFF_SHA=""
    STACK_REBUILT_DIFF_SHA=""
    STACK_OWNED_FILES=()
    case "$behind" in
    '' | *[!0-9]*)
        echo "could not read how far the PR head is behind $base (got \"$behind\"), so the behind-base check fails closed. Fix: gh auth status, then run again"
        return 1
        ;;
    esac
    [ "$behind" -gt 0 ] || return 0
    if [ "$ci_mode" = "local" ]; then
        echo "the PR head is $behind commit(s) behind $base, and with ci = \"local\" no CI runs on $base to catch a bad combination. Fix: gh pr update-branch $pr"
        return 1
    fi
    if [ "$mergeable" != "MERGEABLE" ] && [ "$mergeable" != "CONFLICTING" ]; then
        echo "the PR head is $behind commit(s) behind $base and GitHub reports mergeable=${mergeable:-empty}, not MERGEABLE. Fix: gh pr update-branch $pr"
        return 1
    fi
    if ! git fetch --quiet --no-tags "$remote" "refs/heads/$base" >/dev/null 2>&1 ||
        ! base_oid="$(git rev-parse --verify --quiet 'FETCH_HEAD^{commit}')"; then
        if [ "$mergeable" = "CONFLICTING" ]; then
            echo "the PR head is $behind commit(s) behind $base and GitHub reports mergeable=${mergeable:-empty}, not MERGEABLE. Fix: gh pr update-branch $pr"
            return 1
        fi
        echo "the PR head is $behind commit(s) behind $base and $base could not be fetched from $remote, so the overlap check fails closed. Fix: git remote -v, gh auth status, then run again, or gh pr update-branch $pr"
        return 1
    fi
    if ! git fetch --quiet --no-tags "$remote" "refs/pull/$pr/head" >/dev/null 2>&1 ||
        ! git cat-file -e "$head_oid^{commit}" 2>/dev/null; then
        if [ "$mergeable" = "CONFLICTING" ]; then
            echo "the PR head is $behind commit(s) behind $base and GitHub reports mergeable=${mergeable:-empty}, not MERGEABLE. Fix: gh pr update-branch $pr"
            return 1
        fi
        echo "the PR head is $behind commit(s) behind $base and head $head_oid could not be fetched from $remote, so the overlap check fails closed. Fix: git fetch $remote refs/pull/$pr/head, then run again, or gh pr update-branch $pr"
        return 1
    fi
    if ! merge_base="$(git merge-base "$base_oid" "$head_oid" 2>/dev/null)" || [ -z "$merge_base" ]; then
        if [ "$mergeable" = "CONFLICTING" ]; then
            echo "the PR head is $behind commit(s) behind $base and GitHub reports mergeable=${mergeable:-empty}, not MERGEABLE. Fix: gh pr update-branch $pr"
            return 1
        fi
        echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
        return 1
    fi

    stack_base="$(detect_squashed_stack "$merge_base" "$base_oid" "$head_oid")"
    if [ -n "$stack_base" ]; then
        if [ "$is_cross_repo" = "true" ]; then
            echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")), but cross-repository fork PRs cannot be force-pushed by pr-merge. Fix: rebase and push from the fork"
            return 1
        fi
        if [ -z "$head_ref" ] || [ "$head_ref" = "$base" ]; then
            echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")), but headRefName (\"$head_ref\") is missing or unsafe to push. Fix: gh pr update-branch $pr"
            return 1
        fi
        owned_file="$(mktemp "$PR_MERGE_TMP/owned.XXXXXX")" || {
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        }
        main_since_file="$(mktemp "$PR_MERGE_TMP/mainsince.XXXXXX")" || {
            rm -f "$owned_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        }
        owned_status_file="$(mktemp "$PR_MERGE_TMP/ownedst.XXXXXX")" || {
            rm -f "$owned_file" "$main_since_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        }
        overlap_file="$(mktemp "$PR_MERGE_TMP/overlap.XXXXXX")" || {
            rm -f "$owned_file" "$main_since_file" "$owned_status_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        }
        if ! git_diff_names_z "$owned_file" "$stack_base" "$head_oid" ||
            ! git_diff_names_z "$main_since_file" "$stack_base" "$base_oid" ||
            ! git_diff_status_paths_z "$owned_status_file" "$stack_base" "$head_oid"; then
            rm -f "$owned_file" "$main_since_file" "$owned_status_file" "$overlap_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        fi
        if [ ! -s "$owned_file" ]; then
            rm -f "$owned_file" "$main_since_file" "$owned_status_file" "$overlap_file"
            echo "the PR head is $behind commit(s) behind $base and has no PR-owned changes past squashed base $(short_oid "$stack_base"). Fix: close or update PR $pr"
            return 1
        fi
        if ! intersect_nul_files "$main_since_file" "$owned_file" "$overlap_file"; then
            rm -f "$owned_file" "$main_since_file" "$owned_status_file" "$overlap_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        fi
        while IFS= read -r -d '' f; do
            [ -n "$f" ] && stack_overlap_arr+=("$f")
        done <"$overlap_file"
        rm -f "$main_since_file" "$overlap_file"
        if [ "${#stack_overlap_arr[@]}" -gt 0 ]; then
            local stack_cd="$BASE_CHANGELOG_DIR"
            if [ -z "$stack_cd" ]; then
                if git cat-file -e "$base_oid:changelog.d" 2>/dev/null; then
                    stack_cd="changelog.d/"
                else
                    stack_cd=".changes/"
                fi
            fi
            if ! DOC_CHANGELOG_DIR="$stack_cd" doc_only_paths "${stack_overlap_arr[@]}"; then
                stack_overlap_list="$(join_comma "${stack_overlap_arr[@]}")"
                rm -f "$owned_file" "$owned_status_file"
                echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")) and these files changed on both sides since the stack base: $stack_overlap_list. Fix: gh pr update-branch $pr"
                return 1
            fi
        fi
        mt_rc=0
        mt_out="$(git -c merge.renames=false merge-tree --write-tree --no-messages --merge-base="$stack_base" "$base_oid" "$head_oid" 2>/dev/null)" || mt_rc=$?
        merged_tree="$(printf '%s\n' "$mt_out" | sed -n 1p)"
        if [ "$mt_rc" -ne 0 ] || [ -z "$merged_tree" ]; then
            rm -f "$owned_file" "$owned_status_file"
            echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")) and does not merge cleanly onto $base. Fix: gh pr update-branch $pr, then resolve the conflict"
            return 1
        fi
        if ! stack_plain_merge_drift "$merge_base" "$stack_base" "$base_oid" "$head_oid" "$merged_tree" "$owned_file"; then
            rm -f "$owned_file" "$owned_status_file"
            case "$STACK_DRIFT_STATE" in
            plain_failed)
                drift_list=""
                [ "${#STACK_DRIFT_SHARED[@]}" -eq 0 ] || drift_list="$(join_comma "${STACK_DRIFT_SHARED[@]}")"
                echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")) and owned file(s) also changed in the squashed base ($drift_list) cannot be verified against a plain merge-base merge (fails closed). Fix: gh pr update-branch $pr"
                return 1
                ;;
            differs)
                drift_list=""
                [ "${#STACK_DRIFT_DIFF[@]}" -eq 0 ] || drift_list="$(join_comma "${STACK_DRIFT_DIFF[@]}")"
                echo "the PR head is $behind commit(s) behind $base (stacked on squashed base $(short_oid "$stack_base")) and rebuilt content for $drift_list differs from a plain merge-base merge (a revert or edit hidden from GitHub's PR diff). Fix: gh pr update-branch $pr, then re-review"
                return 1
                ;;
            *)
                echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
                return 1
                ;;
            esac
        fi
        rm -f "$owned_file"
        if ! owned_hash="$(diff_binary_sha256 "$stack_base" "$head_oid")" ||
            ! rebuilt_hash="$(diff_binary_sha256 "$base_oid" "$merged_tree")" ||
            [ -z "$owned_hash" ] || [ -z "$rebuilt_hash" ]; then
            rm -f "$owned_status_file"
            echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
            return 1
        fi
        STACK_ACTIVE=1
        STACK_SOURCE_HEAD="$head_oid"
        STACK_BASE="$stack_base"
        STACK_BASE_OID="$base_oid"
        STACK_REBUILT_TREE="$merged_tree"
        STACK_OWNED_DIFF_SHA="$owned_hash"
        STACK_REBUILT_DIFF_SHA="$rebuilt_hash"
        while IFS= read -r -d '' f; do
            [ -n "$f" ] && STACK_OWNED_FILES+=("$f")
        done <"$owned_status_file"
        rm -f "$owned_status_file"
        echo "behind_by=$behind, stacked on squashed base $(short_oid "$stack_base"); rebuilt diff sha256=$(short_oid "$rebuilt_hash") (source=$(short_oid "$head_oid"))"
        return 0
    fi

    if [ "$mergeable" != "MERGEABLE" ]; then
        echo "the PR head is $behind commit(s) behind $base and GitHub reports mergeable=${mergeable:-empty}, not MERGEABLE. Fix: gh pr update-branch $pr"
        return 1
    fi

    main_file="$(mktemp "$PR_MERGE_TMP/main.XXXXXX")" || {
        echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
        return 1
    }
    pr_file="$(mktemp "$PR_MERGE_TMP/pr.XXXXXX")" || {
        rm -f "$main_file"
        echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
        return 1
    }
    overlap_file="$(mktemp "$PR_MERGE_TMP/overlap.XXXXXX")" || {
        rm -f "$main_file" "$pr_file"
        echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
        return 1
    }
    if ! git_diff_names_z "$main_file" "$merge_base" "$base_oid" ||
        ! git_diff_names_z "$pr_file" "$merge_base" "$head_oid" ||
        ! intersect_nul_files "$main_file" "$pr_file" "$overlap_file"; then
        rm -f "$main_file" "$pr_file" "$overlap_file"
        echo "the PR head is $behind commit(s) behind $base and the merge base or changed files could not be computed (a shallow clone?), so the overlap check fails closed. Fix: git fetch --unshallow $remote, then run again, or gh pr update-branch $pr"
        return 1
    fi
    while IFS= read -r -d '' f; do
        [ -n "$f" ] && overlap_arr+=("$f")
    done <"$overlap_file"
    rm -f "$main_file" "$pr_file" "$overlap_file"
    if [ "${#overlap_arr[@]}" -gt 0 ]; then
        overlap_list="$(join_comma "${overlap_arr[@]}")"
        local overlap_cd="$BASE_CHANGELOG_DIR"
        if [ -z "$overlap_cd" ]; then
            if git cat-file -e "$base_oid:changelog.d" 2>/dev/null; then
                overlap_cd="changelog.d/"
            else
                overlap_cd=".changes/"
            fi
        fi
        if ! DOC_CHANGELOG_DIR="$overlap_cd" doc_only_paths "${overlap_arr[@]}"; then
            echo "the PR head is $behind commit(s) behind $base and these files changed on both sides since the merge base: $overlap_list. Fix: gh pr update-branch $pr"
            return 1
        fi
        mt_rc=0
        merged_tree="$(git -c merge.renames=false merge-tree --write-tree --no-messages "$base_oid" "$head_oid" 2>/dev/null)" || mt_rc=$?
        merged_tree="$(printf '%s\n' "$merged_tree" | sed -n 1p)"
        if [ "$mt_rc" -eq 1 ]; then
            echo "the PR head is $behind commit(s) behind $base and these documentation files changed on both sides and do not merge cleanly: $overlap_list. Fix: gh pr update-branch $pr, then resolve the conflict"
            return 1
        elif [ "$mt_rc" -ne 0 ] || [ -z "$merged_tree" ]; then
            echo "the PR head is $behind commit(s) behind $base and both sides changed: $overlap_list; git merge-tree --write-tree could not run (exit $mt_rc, git 2.38 or newer needed), so the check fails closed. Fix: gh pr update-branch $pr"
            return 1
        fi
        echo "behind_by=$behind, MERGEABLE, overlapping files since merge-base: $overlap_list; docs-only overlap, clean merge -> allowed; CI on $base is the safety net"
        return 0
    fi
    echo "behind_by=$behind, MERGEABLE, 0 overlapping files since the merge base, so the behind PR may merge; CI on $base is the safety net"
}

CARRIED_DIFF_HASH=""

# diff_identical_carry_over <base> <prev_sha> <head_sha> <pr>
# Exits 0 and sets CARRIED_DIFF_HASH when PR-owned binary diffs match byte-for-byte.
diff_identical_carry_over() {
    local base="$1" prev_sha="$2" head_sha="$3" pr="$4"
    local remote="${PR_MERGE_REMOTE:-origin}" base_oid prev_mb prev_s prev_base prev_hash head_mb head_s head_base head_hash prev_owned_file head_owned_file
    CARRIED_DIFF_HASH=""
    [ -n "$base" ] && [ -n "$prev_sha" ] && [ "$prev_sha" != "unknown" ] && [ -n "$head_sha" ] && [ "$prev_sha" != "$head_sha" ] || return 1
    git fetch --quiet --no-tags "$remote" "refs/heads/$base" >/dev/null 2>&1 || return 1
    base_oid="$(git rev-parse --verify --quiet 'FETCH_HEAD^{commit}' 2>/dev/null || true)"
    [ -n "$base_oid" ] || return 1
    if ! git cat-file -e "${head_sha}^{commit}" 2>/dev/null; then
        git fetch --quiet --no-tags "$remote" "refs/pull/$pr/head" >/dev/null 2>&1 || true
        git cat-file -e "${head_sha}^{commit}" 2>/dev/null || return 1
    fi
    if ! git cat-file -e "${prev_sha}^{commit}" 2>/dev/null; then
        git fetch --quiet --no-tags "$remote" "$prev_sha" >/dev/null 2>&1 || true
        git cat-file -e "${prev_sha}^{commit}" 2>/dev/null || return 1
    fi
    prev_mb="$(git merge-base "$base_oid" "$prev_sha" 2>/dev/null || true)"
    [ -n "$prev_mb" ] || return 1
    prev_s="$(detect_squashed_stack "$prev_mb" "$base_oid" "$prev_sha")"
    if [ -n "$prev_s" ]; then
        prev_owned_file="$(mktemp "$PR_MERGE_TMP/prev-owned.XXXXXX")" || return 1
        if ! git_diff_names_z "$prev_owned_file" "$prev_s" "$prev_sha" ||
            ! stack_plain_merge_drift "$prev_mb" "$prev_s" "$base_oid" "$prev_sha" "" "$prev_owned_file"; then
            rm -f "$prev_owned_file"
            return 1
        fi
        rm -f "$prev_owned_file"
    fi
    prev_base="${prev_s:-$prev_mb}"
    prev_hash="$(diff_binary_sha256 "$prev_base" "$prev_sha" || true)"
    [ -n "$prev_hash" ] || return 1

    if [ "${STACK_ACTIVE:-0}" -eq 1 ] && [ "$head_sha" = "${STACK_SOURCE_HEAD:-}" ] && [ -n "${STACK_REBUILT_DIFF_SHA:-}" ]; then
        head_hash="$STACK_REBUILT_DIFF_SHA"
    else
        head_mb="$(git merge-base "$base_oid" "$head_sha" 2>/dev/null || true)"
        [ -n "$head_mb" ] || return 1
        head_s="$(detect_squashed_stack "$head_mb" "$base_oid" "$head_sha")"
        if [ -n "$head_s" ]; then
            head_owned_file="$(mktemp "$PR_MERGE_TMP/head-owned.XXXXXX")" || return 1
            if ! git_diff_names_z "$head_owned_file" "$head_s" "$head_sha" ||
                ! stack_plain_merge_drift "$head_mb" "$head_s" "$base_oid" "$head_sha" "" "$head_owned_file"; then
                rm -f "$head_owned_file"
                return 1
            fi
            rm -f "$head_owned_file"
        fi
        head_base="${head_s:-$head_mb}"
        head_hash="$(diff_binary_sha256 "$head_base" "$head_sha" || true)"
    fi
    [ -n "$head_hash" ] && [ "$prev_hash" = "$head_hash" ] || return 1
    CARRIED_DIFF_HASH="$head_hash"
    return 0
}

# Dual mode: a repokit binary on PATH does this job in Go (typed TOML, gh JSON).
# REPOKIT_FORCE_BASH=1 keeps the hardened Bash fallback below for tests and
# hosts without repokit. The --help probe keeps an older repokit (one without
# this verb) on the Bash path instead of delegating into an unknown command.
if [ "${REPOKIT_FORCE_BASH:-0}" != "1" ] && rk="$(command -v repokit 2>/dev/null)" &&
    case "$rk" in /*) true ;; *) false ;; esac &&
    rk_dir="$(cd "$(dirname "$rk")" 2>/dev/null && pwd -P)" &&
    top="$(cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" 2>/dev/null && pwd -P)" &&
    case "$rk_dir/" in "$top"/*) false ;; *) true ;; esac &&
    "$rk" pr-merge --help </dev/null 2>/dev/null | grep -qx 'pr-merge contract: 7'; then
    exec "$rk" pr-merge "$@"
fi

set -euo pipefail

# Every scratch file lives in one folder that the EXIT trap removes, so a refusal,
# a failed command under set -e, Ctrl-C or a kill leaves nothing in TMPDIR.
PR_MERGE_TMP=""
pr_merge_cleanup() { [ -z "$PR_MERGE_TMP" ] || rm -rf "$PR_MERGE_TMP"; }
trap pr_merge_cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
PR_MERGE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pr-merge.XXXXXX")" || {
    echo "pr-merge: cannot create a scratch folder in ${TMPDIR:-/tmp}" >&2
    exit 2
}

dry=0
all_prs=0
wait=0
refresh=0
allow=""
expect_head=""
require_checks=""
timeout=900
timeout_set=0
number=""
while [ $# -gt 0 ]; do
    arg="$1"
    shift
    case "$arg" in
    -h | --help)
        # Print the comment block at the top of this file, however far down it ends.
        awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$0"
        exit 0
        ;;
    --dry-run) dry=1 ;;
    --batch-check | --batch-check=* | --cadence-check | --cadence-check=*)
        case "$arg" in
        --cadence-check*) echo "deprecated: --cadence-check is now --batch-check; the old name works until v1.0" >&2 ;;
        esac
        echo "pr-merge: ${arg%%=*} needs a repokit binary with pr-merge contract 6 on PATH; the Bash fallback cannot resolve the PR cadence" >&2
        exit 2
        ;;
    --all) all_prs=1 ;;
    --wait) wait=1 ;;
    --refresh) refresh=1 ;;
    --allow-harness-change=*) allow="${arg#--allow-harness-change=}" ;;
    --expect-head | --expect-head=*)
        if [ "$arg" = "--expect-head" ]; then
            [ $# -gt 0 ] || {
                echo "pr-merge: --expect-head needs a commit sha" >&2
                exit 2
            }
            expect_head="$1"
            shift
        else
            expect_head="${arg#--expect-head=}"
        fi
        [ -n "$expect_head" ] || {
            echo "pr-merge: --expect-head needs a commit sha" >&2
            exit 2
        }
        ;;
    --require-check | --require-check=*)
        if [ "$arg" = "--require-check" ]; then
            [ $# -gt 0 ] || {
                echo "pr-merge: --require-check needs a check name" >&2
                exit 2
            }
            val="$1"
            shift
        else
            val="${arg#--require-check=}"
        fi
        [ -n "$val" ] || {
            echo "pr-merge: --require-check needs a check name" >&2
            exit 2
        }
        require_checks="${require_checks}${require_checks:+
}${val}"
        ;;
    --timeout | --timeout=*)
        if [ "$arg" = "--timeout" ]; then
            [ $# -gt 0 ] || {
                echo "pr-merge: --timeout needs a number of seconds" >&2
                exit 2
            }
            val="$1"
            shift
        else
            val="${arg#--timeout=}"
        fi
        case "$val" in
        '' | *[!0-9]*)
            echo "pr-merge: --timeout needs a whole number of seconds, got \"$val\"" >&2
            exit 2
            ;;
        esac
        timeout="$val"
        timeout_set=1
        ;;
    -*)
        echo "pr-merge: unknown option $arg" >&2
        exit 2
        ;;
    *) number="$arg" ;;
    esac
done
if [ "$all_prs" -eq 1 ]; then
    if [ "$dry" -eq 0 ]; then
        echo "pr-merge: --all requires --dry-run (batch merge is not allowed)" >&2
        exit 2
    fi
    if [ -n "$number" ]; then
        echo "pr-merge: --all takes no PR number" >&2
        exit 2
    fi
    if [ "$wait" -eq 1 ] || [ "$refresh" -eq 1 ] || [ -n "$expect_head" ]; then
        echo "pr-merge: --all cannot be combined with --wait, --refresh or --expect-head" >&2
        exit 2
    fi
    open_prs="$(gh pr list --state open --limit 100 --json number --jq '.[].number')" || {
        echo "pr-merge: gh pr list failed" >&2
        exit 1
    }
    if [ -z "$open_prs" ]; then
        echo "pr-merge: no open PRs"
        exit 0
    fi
    any_fail=0
    while IFS= read -r pr_n; do
        [ -n "$pr_n" ] || continue
        sub_args=("--dry-run")
        if [ -n "$require_checks" ]; then
            while IFS= read -r rc_name; do
                [ -n "$rc_name" ] || continue
                sub_args+=("--require-check=$rc_name")
            done <<EOF
$require_checks
EOF
        fi
        sub_rc=0
        sub_out="$(REPOKIT_FORCE_BASH=1 bash "$0" "${sub_args[@]}" "$pr_n" 2>&1)" || sub_rc=$?
        if [ "$sub_rc" -eq 0 ]; then
            echo "PR #$pr_n: WOULD MERGE"
        else
            any_fail=1
            reason="$(printf '%s\n' "$sub_out" | awk '/^  refused: /{sub(/^  refused: /, ""); print; exit}')"
            if [ -z "$reason" ]; then
                reason="$(printf '%s\n' "$sub_out" | head -n 1)"
            fi
            echo "PR #$pr_n: REFUSED ($reason)"
        fi
    done <<EOF
$open_prs
EOF
    exit "$any_fail"
fi
case "$number" in
'' | *[!0-9]*)
    echo "pr-merge: give a PR number: bash scripts/pr-merge.sh <number>" >&2
    exit 2
    ;;
esac
if [ "$timeout_set" -eq 1 ] && [ "$wait" -eq 0 ]; then
    echo "pr-merge: --timeout needs --wait" >&2
    exit 2
fi

view() { gh pr view "$number" --json "$1" --jq "$2"; }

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

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# Keep only the newest entry per (type, workflow, app, check name), ordered by start
# time then completion time with unfinished/zero-time checks ("0001-...") ranked
# newest, so an earlier CANCELLED run superseded by a newer SUCCESS does not
# block merge while an in-progress run or a newer FAILURE always blocks.
# shellcheck disable=SC2016 # jq program: $d is a jq variable, not a shell expansion
latest_checks='(def ts($d): map(select(. != null and . != "" and (startswith("0001-") | not))) | first // $d; (.statusCheckRollup // []) | group_by([.__typename // "", .workflowName // "", .app.slug // "", .name // .context // ""]) | map(sort_by([([.startedAt, .createdAt] | ts("9999")), ([.completedAt] | ts("9999"))]) | last))'

# A check run that has not concluded, or a status that is pending, is pending.
# An empty rollup is pending too: right after a PR opens no check has registered
# yet, and the harness always installs the pr-shape job.
pending_expr="if (${latest_checks} | length) == 0 then \"(no check has registered yet)\" else [${latest_checks}"'[] | select(((.conclusion // "") == "") and (((.state // "") == "") or .state == "PENDING" or .state == "EXPECTED")) | (.name // .context)] | join(", ") end'

# --wait: poll until no check is pending and mergeability is computed. A draft
# is refused at once, so it is not waited on.
if [ "$wait" -eq 1 ] && [ "$(view isDraft .isDraft)" != "true" ]; then
    interval="${PR_MERGE_POLL_SECS:-15}"
    start=$SECONDS
    while :; do
        pending="$(view statusCheckRollup "$pending_expr")"
        if [ -z "$pending" ] && [ "$(view mergeable .mergeable)" = "UNKNOWN" ]; then
            pending="(GitHub has not computed mergeability yet)"
        fi
        [ -n "$pending" ] || break
        if [ $((SECONDS - start)) -ge "$timeout" ]; then
            echo "pr-merge: timed out after ${timeout}s waiting on PR #$number, still pending: $pending" >&2
            echo "pr-merge: fix: gh pr checks $number shows the state; a run stuck in the queue needs a rerun (gh run rerun <id>), then run this again" >&2
            exit 1
        fi
        echo "pr-merge: waiting on PR #$number ($((SECONDS - start))s of ${timeout}s), pending: $pending" >&2
        sleep "$interval"
    done
fi

draft="$(view isDraft .isDraft)"
head="$(view headRefOid .headRefOid)"
head_ref="$(view headRefName '.headRefName // empty')"
is_cross_repo="$(view isCrossRepository '.isCrossRepository // false')"
mergeable="$(view mergeable .mergeable)"
body="$(view body '.body // ""')"
# Fetch statusCheckRollup once and evaluate all jq expressions locally.
rollup_json="$(view statusCheckRollup '{"statusCheckRollup": (.statusCheckRollup // [])}')"
# A check is good when its newest entry concluded SUCCESS, SKIPPED or NEUTRAL.
# A check run still in progress has an empty conclusion, so it counts as not good.
# shellcheck disable=SC2016 # jq program: $c is a jq variable, not a shell expansion
not_green_expr="[${latest_checks}"'[] | select((.conclusion // .state // "") as $c | ($c != "SUCCESS" and $c != "SKIPPED" and $c != "NEUTRAL")) | (.name // .context)] | join(", ")'
not_green="$(jq -r "$not_green_expr" <<<"$rollup_json")"
latest_count="$(jq -r "${latest_checks} | length" <<<"$rollup_json")"
# #19b: duplicate check producers from rollup (two workflows/types/apps for one check name)
# and from REST check-runs on head (two GitHub Apps for one check name).
dup_rollup_expr="[${latest_checks}"' | group_by(.name // .context // "")[] | select(length > 1) | (.[0].name // .[0].context)] | unique | .[]'
dup_names="$(jq -r "$dup_rollup_expr" <<<"$rollup_json" 2>/dev/null || true)"
if [ -n "$head" ] && [ "${latest_count:-0}" -gt 0 ]; then
    if cr_lines="$(gh api "repos/{owner}/{repo}/commits/$head/check-runs" --paginate --jq '.check_runs[] | "\(.name)\t\(.app.slug // "")"' 2>/dev/null)"; then
        dup_apps="$(printf '%s\n' "$cr_lines" | awk -F'\t' '
            $1 != "" && $2 != "" {
                key = $1 SUBSEP $2
                if (!(key in seen)) {
                    seen[key] = 1
                    cnt[$1]++
                }
            }
            END {
                for (n in cnt) if (cnt[n] > 1) print n
            }' | sort)"
        if [ -n "$dup_apps" ]; then
            dup_names="$(printf '%s\n%s\n' "$dup_names" "$dup_apps" | awk 'NF' | sort -u)"
        fi
    fi
fi
dup_list="$(printf '%s\n' "$dup_names" | awk 'NF' | paste -sd ',' - | sed 's/,/, /g')"

# The changed files come from the REST API, all pages, with the old name of a
# renamed file, so a script moved out of scripts/ still counts. A list that
# cannot be read in full is its own refusal, which no flag clears, because the
# part that was not read could hold a harness path or a door. A newline in a file
# name prints as ?, so one file is one line and the count cannot be padded.
harness_hits=""
files_unread=""
door_candidates=()
listed=0
if changed="$(gh api "repos/{owner}/{repo}/pulls/$number/files" --paginate --jq '.[] | "F " + (.filename | gsub("\n"; "?")), (if .previous_filename then "P " + (.previous_filename | gsub("\n"; "?")) else empty end)')"; then
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        path="${line#? }"
        [ "${line%% *}" = "F" ] && listed=$((listed + 1))
        door_candidates+=("$path")
        case "$path" in
        .repokit/doc-state.json) ;;
        scripts/* | .github/* | .githooks/* | .claude/* | .agents/* | .codex/* | .gemini/* | .repokit/* | .cursor/rules/* | _meta/next-id | .gitattributes | */.gitattributes | kit.toml | repokit.toml) harness_hits="${harness_hits}${harness_hits:+, }$path" ;;
        esac
    done <<EOF
$changed
EOF
    changed_total="$(view changedFiles '.changedFiles // empty')"
    if [ -z "$changed_total" ] || [ "$listed" -ne "$changed_total" ]; then
        files_unread="only $listed of ${changed_total:-an unknown number of} changed files could be read from the GitHub API"
    fi
else
    files_unread="the changed files could not be read from the GitHub API"
fi

# MRG-04: the door paths come from kit.toml (or legacy repokit.toml) on the
# base branch. A kit.toml that holds only other tools' tables (no [repo], no
# top-level repokit keys) falls back to repokit.toml when repokit.toml exists.
# Missing files mean no doors; any config or list that is unreadable or
# malformed fails closed.
door_hits=""
door_unreadable=""
cadence_unresolved=""
door_fix="gh auth status, then run again"
door_cfg_name=""
base="$(view baseRefName '.baseRefName // empty')"
ref=""
[ -z "$base" ] || ref="?ref=$base"
solo=""
toml=""
need_legacy=0
if toml="$(gh api "repos/{owner}/{repo}/contents/kit.toml$ref" -H 'Accept: application/vnd.github.raw' 2>&1)"; then
    kit_state="$(printf '%s\n' "$toml" | kit_toml_state)"
    case "$kit_state" in
    repo)
        door_cfg_name="kit.toml"
        ;;
    foreign)
        need_legacy=1
        ;;
    *)
        door_unreadable="kit.toml"
        toml="kit.toml is malformed, holds an unknown key, or holds repokit keys outside [repo]"
        door_fix="on the base branch, put every repokit key under [repo] in kit.toml, then run again"
        ;;
    esac
else
    case "$toml" in
    *404* | *"Not Found"*) need_legacy=1 ;;
    *) door_unreadable="kit.toml" ;;
    esac
fi
if [ "$need_legacy" -eq 1 ]; then
    if legacy_toml="$(gh api "repos/{owner}/{repo}/contents/repokit.toml$ref" -H 'Accept: application/vnd.github.raw' 2>&1)"; then
        door_cfg_name="repokit.toml"
        if [ "${kit_state-}" = "foreign" ]; then
            echo "pr-merge: note: kit.toml has no [repo] table, so the settings come from repokit.toml" >&2
        fi
        toml="$legacy_toml"
        # An unknown or mixed-case key is read by Go and not by this reader: refuse it
        # (fails closed) so a protected path is never left unguarded.
        if [ "$(printf '%s\n' "$legacy_toml" | kit_toml_state)" = "invalid" ]; then
            door_unreadable="repokit.toml"
            toml="repokit.toml is malformed or holds an unknown key (write every key in lowercase)"
            door_fix="on the base branch, fix repokit.toml so every repokit key is a known lowercase key, then run again"
        fi
    else
        case "$legacy_toml" in
        *404* | *"Not Found"*) toml="" ;;
        *)
            door_unreadable="repokit.toml"
            toml="$legacy_toml"
            ;;
        esac
    fi
fi
door_paths=""
maintainers=""
agent_author=""
preset=""
BASE_CHANGELOG_DIR=""
if [ -n "$door_cfg_name" ]; then
    cfg_bad=""
    # Bash cannot resolve the cadence, so a base config that names an independent
    # check, in any spelling (key in [repo.gates], dotted gates.<key>, inline
    # gates = { ... }), or that names a preset (which may set one) is refused
    # (fails closed). An explicit empty string sets nothing and is ignored.
    ic_set="$(printf '%s\n' "$toml" | awk '
        /^[ \t]*#/ { next }
        /independent_check_context["\047]?[ \t]*=[ \t]*("""|\047\047\047|"[^"]|\047[^\047])/ { print "x"; exit }')"
    if [ -n "$ic_set" ]; then cadence_unresolved="independent_check_context"; fi
    # protected_paths and the older door_paths both count: the list is their union.
    door_paths_new="$(printf '%s\n' "$toml" | toml_list protected_paths)" || cfg_bad="protected_paths"
    door_paths_old="$(printf '%s\n' "$toml" | toml_list door_paths)" || cfg_bad="door_paths"
    door_paths="${door_paths_new}${door_paths_new:+${door_paths_old:+$'\n'}}${door_paths_old}"
    maintainers="$(printf '%s\n' "$toml" | toml_list maintainers)" || cfg_bad="maintainers"
    agent_author_raw="$(printf '%s\n' "$toml" | toml_list agent_author string)" || cfg_bad="agent_author"
    agent_author="$(lower "$agent_author_raw")"
    case "$agent_author" in
    "") ;;
    *[[:space:]#@]*) cfg_bad="agent_author" ;;
    esac
    preset="$(printf '%s\n' "$toml" | toml_list preset string)" || cfg_bad="preset"
    if [ -n "$preset" ]; then cadence_unresolved="${cadence_unresolved:+$cadence_unresolved and }preset"; fi
    raw_cd="$(printf '%s\n' "$toml" | toml_list changelog_dir string)" || cfg_bad="changelog_dir"
    if [ -n "$raw_cd" ]; then
        norm_cd="${raw_cd%/}"
        norm_cd="${norm_cd#./}"
        [ -z "$norm_cd" ] || BASE_CHANGELOG_DIR="${norm_cd}/"
    fi
    if [ -n "$cfg_bad" ]; then
        door_unreadable="$cfg_bad in $door_cfg_name"
        toml="the value is not in the form this script reads"
        door_fix="on the base branch, $(toml_fix "$cfg_bad"), then run again"
    elif [ -n "$maintainers" ] && [ "$(printf '%s\n' "$maintainers" | wc -l | tr -d ' ')" -eq 1 ]; then
        # Exactly one maintainer declared: a sole maintainer (MRG-04 needs no second yes).
        solo="$maintainers"
    fi
fi
# The CI mode decides the behind-base rule: ci = "local" runs no CI on the base
# branch. It is the string ci = "local", or mode = "local" in [repo.ci] of
# kit.toml ([ci] of repokit.toml).
ci_mode="github"
if [ -n "$door_cfg_name" ] && [ -z "$door_unreadable" ]; then
    if ci_v="$(printf '%s\n' "$toml" | toml_list ci string)"; then
        [ "$ci_v" != "local" ] || ci_mode="local"
    else
        ci_table="[repo.ci]"
        [ "$door_cfg_name" != "repokit.toml" ] || ci_table="[ci]"
        ci_v="$(printf '%s\n' "$toml" | awk -v want="$ci_table" '
            /^[ \t]*\[/ { t = $0; sub(/#.*/, "", t); gsub(/[ \t]/, "", t); in_ci = (t == want); next }
            in_ci && /^[ \t]*mode[ \t]*=/ { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*(#.*)?$/, "", v); gsub(/"/, "", v); print v; exit }')"
        [ "$ci_v" != "local" ] || ci_mode="local"
    fi
fi
refusals=""
refuse() { refusals="${refusals}  refused: $1
"; }

# #40.4, #112, and docs-only overlap carve-out: evaluate behind-base before
# matching preset/doors so stacked PRs match against PR-owned paths only.
if [ -n "$base" ] && [ -n "$head" ]; then
    behind="$(gh api "repos/{owner}/{repo}/compare/$base...$head" --jq '.behind_by // 0' 2>/dev/null || true)"
    behind_tmp="$(mktemp "$PR_MERGE_TMP/behind.XXXXXX")"
    behind_rc=0
    behind_base_check "$behind" "$mergeable" "$base" "$head" "$number" "$ci_mode" "$head_ref" "$is_cross_repo" >"$behind_tmp" || behind_rc=$?
    behind_msg="$(cat "$behind_tmp")"
    rm -f "$behind_tmp"
    if [ "$behind_rc" -eq 0 ]; then
        if [ -n "$behind_msg" ]; then echo "pr-merge: $behind_msg"; fi
    else
        refuse "$behind_msg"
    fi
fi

if [ -z "$files_unread" ] && [ "$STACK_ACTIVE" -eq 1 ] && [ "${#STACK_OWNED_FILES[@]}" -gt 0 ]; then
    harness_hits=""
    door_candidates=("${STACK_OWNED_FILES[@]}")
    for path in "${door_candidates[@]}"; do
        [ -n "$path" ] || continue
        case "$path" in
        .repokit/doc-state.json) ;;
        scripts/* | .github/* | .githooks/* | .claude/* | .agents/* | .codex/* | .gemini/* | .repokit/* | .cursor/rules/* | _meta/next-id | .gitattributes | */.gitattributes | kit.toml | repokit.toml) harness_hits="${harness_hits}${harness_hits:+, }$path" ;;
        esac
    done
fi

# The preset file holds CI levels the checks read, so it is harness too (MRG-06).
# A roundabout path (a//b, a/../b) cannot be compared: its file name decides.
while [ "${preset#./}" != "$preset" ]; do preset="${preset#./}"; done
case "$preset" in
'' | /*) ;;
*)
    if [ "${#door_candidates[@]}" -gt 0 ]; then
        for path in "${door_candidates[@]}"; do
            hit=0
            if [ "$path" = "$preset" ]; then hit=1; fi
            case "$preset" in
            *..* | *//* | */./*) if [ "${path##*/}" = "${preset##*/}" ]; then hit=1; fi ;;
            esac
            if [ "$hit" -eq 1 ]; then harness_hits="${harness_hits}${harness_hits:+, }$path (the preset)"; fi
        done
    fi
    ;;
esac
if [ -n "$door_paths" ] && [ "${#door_candidates[@]}" -gt 0 ]; then
    for path in "${door_candidates[@]}"; do
        [ -n "$path" ] || continue
        while IFS= read -r door; do
            [ -n "$door" ] || continue
            case "$path" in
            "$door"*) door_hits="${door_hits}${door_hits:+, }$path" ;;
            esac
        done <<EOF
$door_paths
EOF
    done
fi

# #40.4: --expect-head refuses if the live PR head moved.
if [ -n "$expect_head" ] && [ "$head" != "$expect_head" ]; then
    refuse "expected head $expect_head, but PR #$number head is now $head. Fix: inspect the new commits (gh pr diff $number) and pass --expect-head=$head"
fi

# The head, the check rollup and the file list came from separate calls. Read the
# head once more: if it moved, none of them describes the head that would merge.
# An unreadable head fails closed too.
live_head="$(view headRefOid .headRefOid 2>/dev/null || true)"
if [ "$live_head" != "$head" ]; then
    refuse "the PR head moved while it was judged (read ${head:0:7}, now ${live_head:0:7}). Fix: run this again so the checks and files are read at one head"
fi

# #19b: duplicate check producers on the PR head.
if [ -n "$dup_list" ]; then
    refuse "duplicate check producers on PR head: $dup_list. Fix: remove or rename the duplicate workflow or GitHub App so each check name has one producer"
fi

# #19a & #19c: stale check runs (started before newest base commit touching CI rules) and --refresh.
base_ci_at=""
if [ -n "$base" ] && { [ "${latest_count:-0}" -gt 0 ] || [ -n "$require_checks" ]; }; then
    for ci_path in .github/workflows scripts/pr-shape.sh scripts/secret-scan.sh scripts/check-no-tenant-leak.sh scripts/check-no-private-data.sh scripts/negative-control.sh .repokit/tenant-denylist.txt .repokit/tenant-allowlist.txt .repokit/private-data-denylist.txt .repokit/private-data-allowlist.txt kit.toml repokit.toml; do
        ci_date="$(gh api "repos/{owner}/{repo}/commits?sha=$base&path=$ci_path&per_page=1" --jq '.[0].commit.committer.date // empty' 2>/dev/null || true)"
        case "$ci_date" in
        '' | null | 0001-*) continue ;;
        esac
        if [ -z "$base_ci_at" ] || [[ "$base_ci_at" < "$ci_date" ]]; then
            base_ci_at="$ci_date"
        fi
    done
fi
if [ -n "$base_ci_at" ] && [ "${latest_count:-0}" -gt 0 ]; then
    # shellcheck disable=SC2016 # jq program: $n and $st are jq variables, not shell expansions
    stale_expr="[${latest_checks}"'[] | (.name // .context // "") as $n | ([.startedAt, .createdAt] | map(select(. != null and . != "" and (startswith("0001-") | not))) | first // "") as $st | select($st != "") | "\($n)\t\($st)\t\(.detailsUrl // "")\t\(.workflowName // "")"] | .[]'
        stale_rows="$(jq -r "$stale_expr" <<<"$rollup_json" 2>/dev/null || true)"
        stale_names=""
        stale_run_ids=""
        stale_wfs=""
        while IFS=$'\t' read -r s_name s_start s_url s_wf; do
            [ -n "$s_name" ] || continue
            if [ -n "$require_checks" ] && ! printf '%s\n' "$require_checks" | grep -Fxq -- "$s_name"; then
                continue
            fi
            if [[ "$s_start" < "$base_ci_at" ]]; then
                stale_names="${stale_names}${stale_names:+, }$s_name"
                if [ -n "$s_wf" ]; then
                    stale_wfs="${stale_wfs}${stale_wfs:+
}$s_wf"
                fi
                case "$s_url" in
                */actions/runs/*)
                    rid="${s_url#*/actions/runs/}"
                    rid="${rid%%/*}"
                    case "$rid" in
                    '' | *[!0-9]*) ;;
                    *)
                        if ! printf '%s\n' "$stale_run_ids" | grep -Fxq -- "$rid"; then
                            stale_run_ids="${stale_run_ids}${stale_run_ids:+
}$rid"
                        fi
                        ;;
                    esac
                    ;;
                esac
            fi
        done <<EOF
$stale_rows
EOF
        if [ -n "$stale_names" ]; then
            if [ "$refresh" -eq 1 ]; then
                if [ -z "$stale_run_ids" ] && [ -n "$head" ]; then
                    run_rows="$(gh run list --commit "$head" --json databaseId,workflowName --jq '.[] | "\(.databaseId)\t\(.workflowName)"' 2>/dev/null || true)"
                    while IFS=$'\t' read -r rid rwf; do
                        [ -n "$rid" ] || continue
                        if [ -z "$stale_wfs" ] || printf '%s\n' "$stale_wfs" | grep -Fxq -- "$rwf"; then
                            if ! printf '%s\n' "$stale_run_ids" | grep -Fxq -- "$rid"; then
                                stale_run_ids="${stale_run_ids}${stale_run_ids:+
}$rid"
                            fi
                        fi
                    done <<EOF
$run_rows
EOF
                fi
                if [ -n "$stale_run_ids" ]; then
                    rerun_list=""
                    while IFS= read -r rid; do
                        [ -n "$rid" ] || continue
                        gh run rerun "$rid" >/dev/null || {
                            echo "pr-merge: gh run rerun $rid failed" >&2
                            exit 1
                        }
                        rerun_list="${rerun_list}${rerun_list:+, }$rid"
                    done <<EOF
$stale_run_ids
EOF
                    echo "pr-merge: re-run requested for stale runs on PR #$number ($stale_names): $rerun_list" >&2
                    exit 1
                else
                    refuse "stale checks (started before base CI change at $base_ci_at): $stale_names, and no Actions run ID could be re-requested. Fix: gh pr update-branch $number or rerun the checks"
                fi
            else
                refuse "stale checks (started before base CI change at $base_ci_at): $stale_names. Fix: gh pr update-branch $number or rerun the checks (or run with --refresh)"
            fi
        fi
fi

if [ "$draft" = "true" ]; then refuse "the PR is a draft. Fix: gh pr ready $number"; fi
if [ -n "$not_green" ]; then refuse "checks are red or pending: $not_green. Fix: gh pr checks $number, fix the failure or wait (or run this again with --wait)"; fi
# No check at all is not green: right after a push no check has registered, and
# nothing has tested the head. ci = "local" registers no check on GitHub.
if [ "${latest_count:-0}" -eq 0 ] && [ "$ci_mode" != "local" ]; then refuse "no check has registered on the PR head yet, so nothing has tested it. Fix: wait for CI to start (gh pr checks $number), or run this again with --wait"; fi
CARRIED_REFUSE=""

# The final trailer block of a commit message: its last paragraph, when every
# line is an unindented "Token:" trailer; otherwise nothing. A paragraph break
# is a line of spaces and tabs only. One trailing CR per line is dropped. The
# same rule as internal/trailers.Final.
final_trailer_block() {
    printf '%s\n' "$1" | LC_ALL=C awk '
        { sub(/\r$/, ""); lines[NR] = $0 }
        END {
            end = NR
            while (end > 0 && lines[end] ~ /^[ \t]*$/) end--
            if (end == 0) exit
            start = end
            while (start > 1 && lines[start - 1] !~ /^[ \t]*$/) start--
            for (i = start; i <= end; i++) if (lines[i] !~ /^[A-Za-z0-9-]+:/) exit
            for (i = start; i <= end; i++) print lines[i]
        }'
}

# The Repokit-Stack-Source value in the final trailer block of a message, or
# nothing. The last valid line wins; lines above the block never count.
stack_source_of() {
    final_trailer_block "$1" | LC_ALL=C awk '
        /^Repokit-Stack-Source:/ {
            v = $0
            sub(/^Repokit-Stack-Source:[ \t]*/, "", v)
            sub(/[ \t]*$/, "", v)
            if (v ~ /^[0-9a-fA-F]+$/ && length(v) >= 7 && length(v) <= 64) val = v
        }
        END { if (val != "") print val }'
}

find_carried_check() {
    local head_oid="$1" req="$2" cands="" cand src_msg rev_cands cr_rows cr_meta st conc best_start slug_cnt slug_raw slug_list
    CARRIED_REFUSE=""
    [ -n "$base" ] && [ -n "$head_oid" ] || return 1
    if git cat-file -e "${head_oid}^{commit}" 2>/dev/null; then
        src_msg="$(git log -1 --format=%B "$head_oid" 2>/dev/null || true)"
        cand="$(stack_source_of "$src_msg")"
        [ -z "$cand" ] || cands="$cand"
    fi
    rev_cands="$(view reviews '(.reviews // []) | map(select(.state == "APPROVED" and (.commit.oid // "") != "")) | sort_by(.submittedAt) | reverse | .[].commit.oid' 2>/dev/null || true)"
    while IFS= read -r cand; do
        [ -n "$cand" ] && [ "$cand" != "unknown" ] && [ "$cand" != "$head_oid" ] || continue
        if ! printf '%s\n' "$cands" | grep -Fxq -- "$cand"; then
            cands="${cands}${cands:+
}$cand"
        fi
    done <<EOF
$rev_cands
EOF
    while IFS= read -r cand; do
        [ -n "$cand" ] || continue
        diff_identical_carry_over "$base" "$cand" "$head_oid" "$number" || continue
        cr_rows="$(gh api "repos/{owner}/{repo}/commits/$cand/check-runs" --paginate --jq '.check_runs[] | "\(.name)\t\(.conclusion // .state // "")\t\(.completed_at // .started_at // "")\t\(.started_at // .completed_at // "")\t\(.app.slug // "")"' 2>/dev/null || true)"
        cr_meta="$(printf '%s\n' "$cr_rows" | awk -F'\t' -v r="$req" '
            $1 == r {
                rank = $3
                if (!found || rank >= best_ts) {
                    best_ts = rank
                    best_c = $2
                    best_start = ($4 != "" ? $4 : $3)
                    found = 1
                }
                if ($5 != "" && !seen_slug[$5]++) {
                    slug_cnt++
                    slugs = (slugs == "" ? $5 : slugs "\n" $5)
                }
            }
            END {
                if (!found) {
                    print "MISSING"
                    print ""
                    print ""
                    print "0"
                    print ""
                } else {
                    printf "FOUND\n%s\n%s\n%d\n", best_c, best_start, slug_cnt + 0
                    if (slugs != "") {
                        gsub(/\n/, ",", slugs)
                        print slugs
                    } else {
                        print ""
                    }
                }
            }')"
        {
            IFS= read -r st
            IFS= read -r conc
            IFS= read -r best_start
            IFS= read -r slug_cnt
            IFS= read -r slug_raw
        } <<<"$cr_meta"
        [ "$st" = "FOUND" ] || continue
        if [ "${slug_cnt:-0}" -gt 1 ]; then
            slug_list="$(printf '%s' "$slug_raw" | tr ',' '\n' | awk 'NF' | LC_ALL=C sort -u | paste -sd ',' - | sed 's/,/, /g')"
            if [ -z "$CARRIED_REFUSE" ]; then
                CARRIED_REFUSE="duplicate check producers on the reused commit $(short_oid "$cand") for \"$req\" ($slug_list). Fix: remove or rename the duplicate workflow or GitHub App so each check name has one producer"
            fi
            continue
        fi
        case "$(lower "$conc")" in
        success | skipped | neutral)
            if [ "$ci_mode" = "local" ]; then
                if [ -z "$CARRIED_REFUSE" ]; then
                    CARRIED_REFUSE="required check \"$req\" cannot be reused from $(short_oid "$cand") with ci = \"local\" (no CI runs on $base to catch a bad combination). Fix: run \"$req\" on the PR head, or drop --require-check"
                fi
                continue
            fi
            if [ -n "${base_ci_at:-}" ] && [ -n "$best_start" ] && [[ "$best_start" < "$base_ci_at" ]]; then
                if [ -z "$CARRIED_REFUSE" ]; then
                    CARRIED_REFUSE="stale reused check \"$req\" on $(short_oid "$cand") (started at $best_start, before base CI change at $base_ci_at). Fix: gh pr update-branch $number or rerun the checks"
                fi
                continue
            fi
            echo "pr-merge: reused the green check \"$req\" from the approved parent $(short_oid "$cand") on $(short_oid "$head_oid") (diff sha256=$(short_oid "$CARRIED_DIFF_HASH"))"
            return 0
            ;;
        esac
    done <<EOF
$cands
EOF
    return 1
}

if [ -n "$require_checks" ]; then
    latest_status_expr="[${latest_checks}"'[] | "\(.name // .context // "")\t\(.conclusion // .state // "")"] | .[]'
    latest_statuses="$(jq -r "$latest_status_expr" <<<"$rollup_json" 2>/dev/null || true)"
    while IFS= read -r req; do
        [ -n "$req" ] || continue
        req_state="$(printf '%s\n' "$latest_statuses" | awk -F'\t' -v r="$req" '$1 == r { print $2; found=1; exit } END { if (!found) print "__MISSING__" }')"
        case "$req_state" in
        __MISSING__)
            if ! find_carried_check "$head" "$req"; then
                if [ -n "$CARRIED_REFUSE" ]; then
                    refuse "$CARRIED_REFUSE"
                else
                    refuse "required check \"$req\" has not registered on the PR. Fix: name a check GitHub reports on the PR, or drop --require-check"
                fi
            fi
            ;;
        SUCCESS | SKIPPED | NEUTRAL) ;;
        *) refuse "required check \"$req\" is not green. Fix: gh pr checks $number, fix the failure or wait (or run this again with --wait)" ;;
        esac
    done <<EOF
$require_checks
EOF
fi
case "$mergeable" in
MERGEABLE) ;;
CONFLICTING)
    if [ "$STACK_ACTIVE" -ne 1 ]; then
        refuse "the PR has a merge conflict. Fix: gh pr update-branch $number, or merge main into the branch and resolve"
    fi
    ;;
*) refuse "GitHub has not computed mergeability yet ($mergeable). Fix: wait a minute and run again, or run with --wait" ;;
esac
if [ -n "$files_unread" ]; then refuse "MRG-04 $files_unread, so a door or harness path could be missed; --allow-harness-change does not clear this. Fix: gh auth status, then run again; a PR over the 3000 files GitHub lists has to be split"; fi
author=""
is_agent_pr=0
is_solo_author=0
owner_eligible=0
owner_fix=""
head_approvers=""
owner_yes=0
if { [ -n "$harness_hits" ] || [ -n "$door_hits" ]; } && [ -z "$door_unreadable" ]; then
    author="$(view author '.author.login // empty')"
    author_low="$(lower "$author")"
    solo_low="$(lower "$solo")"
    if [ -n "$agent_author" ] && [ -n "$author_low" ] && [ "$author_low" = "$agent_author" ]; then
        is_agent_pr=1
    fi
    if [ -n "$solo_low" ] && [ -n "$author_low" ] && [ "$author_low" = "$solo_low" ]; then
        is_solo_author=1
    fi
    if [ -n "$maintainers" ] && [ -n "$author_low" ] && { [ "$is_solo_author" -eq 1 ] || [ "$is_agent_pr" -eq 1 ]; }; then
        owner_eligible=1
        owner_fix=", or a maintainer reads the diff (gh pr diff $number) and comments on the PR: Second yes: $head"
    fi
    listed_json="$(printf '%s' "$(lower "$maintainers")" | jq -Rs 'split("\n") | map(select(. != ""))')"
    reviews_json="$(view reviews '(.reviews // [])' 2>/dev/null || echo '[]')"
    # shellcheck disable=SC2016 # jq program: $head, $author, $listed, $who, $tie are jq variables, not shell expansions
    head_approvers="$(printf '%s\n' "$reviews_json" | jq -r --arg head "$head" --arg author "$author_low" --argjson listed "$listed_json" '
        [ .[]
          | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED")
          | select((.author.login // "") != "")
        ]
        | group_by(.author.login | ascii_downcase)
        | map(sort_by(.submittedAt) | last)
        | map(select(.state == "APPROVED" and (.commit.oid // "") == $head))
        | map(
            (.author.login | ascii_downcase) as $who
            | (.authorAssociation // "NONE") as $tie
            | select($who != $author and (
                if ($listed | length) > 0 then ($listed | index($who) != null)
                else ($tie == "OWNER" or $tie == "MEMBER" or $tie == "COLLABORATOR")
                end
              ))
            | $who
          )
        | sort
        | join(" ")
    ' 2>/dev/null || true)"
    if [ "$owner_eligible" -eq 1 ] && [ -n "$head" ]; then
        # An unreadable comment list or an edited comment is never a yes.
        if comments_raw="$(gh api "repos/{owner}/{repo}/issues/$number/comments" --paginate 2>/dev/null)"; then
            # shellcheck disable=SC2016 # jq program: $head, $author, $solo, $listed, $who are jq variables, not shell expansions
            owner_yes="$(printf '%s\n' "$comments_raw" | jq -rs --arg head "$head" --arg author "$author_low" --arg solo "$solo_low" --argjson listed "$listed_json" '
                [ (add // [])[]
                  | (.user.login // "" | ascii_downcase) as $who
                  | select($who != "" and ($listed | index($who) != null) and ($who != $author or ($solo != "" and $who == $solo)))
                  | select(.created_at != null and .created_at != "" and .updated_at == .created_at)
                  | select((.body // "") | split("\n") | map(sub("[ \t\r]+$"; "")) | index("Second yes: " + $head) != null)
                ] | if length > 0 then 1 else 0 end
            ' 2>/dev/null || echo 0)"
        fi
    fi
fi

if [ -n "$allow" ] && [ "$allow" != "$head" ]; then
    refuse "MRG-06 the flag names $allow but the PR head is now $head, so the PR changed after it was read. Fix: read the new diff (gh pr diff $number), then pass the new head sha"
fi
if [ -n "$harness_hits" ] && [ "$allow" != "$head" ] && [ -z "$head_approvers" ] && [ "$owner_yes" != "1" ]; then
    if [ -z "$allow" ]; then
        refuse "MRG-06 the PR changes the harness: $harness_hits. Fix: a person reads the diff (gh pr diff $number), then runs bash scripts/pr-merge.sh --allow-harness-change=<head sha> $number (the head is $head: --allow-harness-change=$head), or another maintainer approves commit $head$owner_fix"
    fi
fi

if [ -n "$cadence_unresolved" ]; then
    refuse "MRG-03 the base $door_cfg_name sets $cadence_unresolved, which this Bash fallback cannot resolve into the required checks of the PR cadence. Fix: put a repokit binary with pr-merge contract 6 on PATH; --require-check does not clear this refusal"
fi

second_yes=""
if [ -n "$door_unreadable" ]; then
    refuse "MRG-04 $door_unreadable could not be read from the base branch, so the door paths are unknown: $toml. Fix: $door_fix"
elif [ -n "$door_hits" ] && [ -n "$solo" ] && [ "$is_agent_pr" -eq 0 ]; then
    echo "pr-merge: #$solo is the sole maintainer (maintainers in $door_cfg_name), so the door change ($door_hits) needs no second yes (MRG-04)"
elif [ -n "$door_hits" ] && [ "$owner_yes" = "1" ]; then
    echo "pr-merge: a maintainer commented Second yes: $head on this agent PR, so the door change ($door_hits) has its second yes (MRG-04)"
elif [ -n "$door_hits" ]; then
    second=""
    while IFS= read -r line; do
        line="${line%$'\r'}"
        if [[ "$line" =~ ^Protected\ path:\ .+\.\ Second\ approver:\ \#([A-Za-z0-9][A-Za-z0-9-]*)[[:space:]]*$ ]] ||
            [[ "$line" =~ ^One-way\ door:\ .+\.\ Second\ yes:\ \#([A-Za-z0-9][A-Za-z0-9-]*)[[:space:]]*$ ]]; then
            second="${BASH_REMATCH[1]}"
            break
        fi
    done <<EOF
$body
EOF
    second_yes="$second"
    # The latest decision of each reviewer counts; a comment does not change it.
    # One line per approver: login, the commit they approved, their tie to the repo.
    approvers="$(view reviews '(.reviews // []) | map(select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED")) | group_by(.author.login)[] | sort_by(.submittedAt) | last | select(.state == "APPROVED") | "\(.author.login) \(.commit.oid // "unknown") \(.authorAssociation // "NONE")"')"
    door_fix="add one body line: Protected path: <name>. Second approver: #<github-login>, and ask that person to approve the PR$owner_fix"
    if [ -z "$second" ]; then
        refuse "MRG-04 the PR changes a one-way door ($door_hits) and the body has no line \"Protected path: <name>. Second approver: #<login>\" (the older line \"One-way door: <name>. Second yes: #<login>\" counts too). Fix: $door_fix"
    elif [ "$(lower "$second")" = "$(lower "$author")" ]; then
        refuse "MRG-04 the second yes (#$second) is the author of the PR. Fix: a different person says yes: $door_fix"
    elif [ -n "$maintainers" ] && ! printf '%s\n' "$maintainers" | grep -Fixq -- "$second"; then
        refuse "MRG-04 the second yes (#$second) is not in maintainers of $door_cfg_name. Fix: name one of these: $(printf '%s' "$maintainers" | tr '\n' ' ')"
    else
        yes_sha=""
        yes_tie=""
        while read -r who sha tie; do
            if [ "$(lower "$who")" = "$(lower "$second")" ]; then
                yes_sha="$sha"
                yes_tie="$tie"
            fi
        done <<EOF
$approvers
EOF
        if [ -z "$yes_sha" ]; then
            refuse "MRG-04 #$second has not approved the PR (door paths changed: $door_hits). Fix: ask #$second to approve it (their latest review must be an approval)$owner_fix, then run again"
        elif [ "$yes_sha" != "$head" ]; then
            if diff_identical_carry_over "$base" "$yes_sha" "$head" "$number"; then
                echo "pr-merge: MRG-04 reused the #$second approval from $(short_oid "$yes_sha") on $(short_oid "$head") (diff sha256=$(short_oid "$CARRIED_DIFF_HASH"))"
                if [ -z "$maintainers" ]; then
                    case "$yes_tie" in
                    OWNER | MEMBER | COLLABORATOR) ;;
                    *) refuse "MRG-04 #$second is not an owner, member or collaborator of this repo (GitHub says $yes_tie). Fix: ask a person with access to approve, or list maintainers in $door_cfg_name" ;;
                    esac
                fi
            else
                refuse "MRG-04 #$second approved an older commit ($yes_sha), and the PR head is now $head. Fix: ask #$second to read the new commits and approve again$owner_fix"
            fi
        elif [ -z "$maintainers" ]; then
            case "$yes_tie" in
            OWNER | MEMBER | COLLABORATOR) ;;
            *) refuse "MRG-04 #$second is not an owner, member or collaborator of this repo (GitHub says $yes_tie). Fix: ask a person with access to approve, or list maintainers in $door_cfg_name" ;;
            esac
        fi
    fi
fi
if [ -n "$refusals" ]; then
    printf 'pr-merge: PR #%s is not safe to merge\n%s' "$number" "$refusals" >&2
    exit 1
fi
if [ "$dry" -eq 1 ]; then
    if [ "$STACK_ACTIVE" -eq 1 ]; then
        echo "pr-merge: PR #$number would rebuild stack onto $base and merge (green, not a draft, no conflict)"
    else
        echo "pr-merge: PR #$number would merge (green, not a draft, no conflict)"
    fi
    exit 0
fi

merge_head="$head"
stack_trailers=""
if [ "$STACK_ACTIVE" -eq 1 ]; then
    orig_msg="$(git log -1 --format=%B "$head" 2>/dev/null | awk '{ lines[NR] = $0 } END { while (NR > 0 && lines[NR] ~ /^[ \t\r\f\v]*$/) NR--; for (i = 1; i <= NR; i++) print lines[i] }')"
    [ -n "$orig_msg" ] || orig_msg="rebuild stack PR head $(short_oid "$head")"
    orig_author_name="$(git log -1 --format=%an "$head" 2>/dev/null || true)"
    [ -n "$orig_author_name" ] || orig_author_name="repokit-merge"
    orig_author_email="$(git log -1 --format=%ae "$head" 2>/dev/null || true)"
    [ -n "$orig_author_email" ] || orig_author_email="repokit-merge@localhost"
    stack_trailers="Repokit-Stack-Source: $head
Repokit-Stack-Base: $STACK_BASE
Repokit-Diff-Sha256: $STACK_REBUILT_DIFF_SHA"
    rebuilt_sha="$(git -c "user.name=$orig_author_name" -c "user.email=$orig_author_email" commit-tree "$STACK_REBUILT_TREE" -p "$STACK_BASE_OID" -m "$orig_msg" -m "$stack_trailers")" || {
        echo "pr-merge: git commit-tree $STACK_REBUILT_TREE failed" >&2
        exit 1
    }
    remote="${PR_MERGE_REMOTE:-origin}"
    push_out=""
    if ! push_out="$(git push --quiet --force-with-lease="refs/heads/${head_ref}:${head}" "$remote" "${rebuilt_sha}:refs/heads/${head_ref}" 2>&1)"; then
        echo "pr-merge: git push --force-with-lease ${rebuilt_sha}:refs/heads/${head_ref} failed: $push_out" >&2
        exit 1
    fi
    merge_head="$rebuilt_sha"
    echo "pr-merge: rebuilt stack PR #$number head $(short_oid "$head") -> $(short_oid "$rebuilt_sha") onto $base (diff sha256=$(short_oid "$STACK_REBUILT_DIFF_SHA"))"
fi

# SPEC-002 A4: append Repokit-* trailers to the squash commit body.
trailers="Repokit-Merge: pr-merge bash
Repokit-Head: $merge_head"
if [ -n "$harness_hits" ] && { [ "$allow" = "$head" ] || [ -n "$head_approvers" ] || [ "$owner_yes" = "1" ]; }; then
    if [ "$STACK_ACTIVE" -eq 0 ] || [ "$STACK_REBUILT_DIFF_SHA" = "$STACK_OWNED_DIFF_SHA" ]; then
        trailers="${trailers}
Repokit-Harness-Ok: $merge_head"
    fi
fi
if [ -n "$door_hits" ] && { [ -z "$solo" ] || [ "$is_agent_pr" -eq 1 ]; } && [ "$owner_yes" != "1" ] && [ -n "$second_yes" ]; then
    trailers="${trailers}
Repokit-Second-Yes: $second_yes"
fi
if [ -n "$stack_trailers" ]; then
    trailers="${trailers}
${stack_trailers}"
fi
# Repokit-* lines in the PR body are dropped: only this script writes trailers.
# A leading run of Unicode whitespace does not hide one, and trailing
# whitespace-only lines go, the same as BuildSquashBody in Go. The awk reads
# bytes, so the UTF-8 forms of the Unicode spaces are passed in, | separated.
unicode_ws="$(printf '\xc2\x85|\xc2\xa0|\xe1\x9a\x80|\xe2\x80\x80|\xe2\x80\x81|\xe2\x80\x82|\xe2\x80\x83|\xe2\x80\x84|\xe2\x80\x85|\xe2\x80\x86|\xe2\x80\x87|\xe2\x80\x88|\xe2\x80\x89|\xe2\x80\x8a|\xe2\x80\xa8|\xe2\x80\xa9|\xe2\x80\xaf|\xe2\x81\x9f|\xe3\x80\x80')"
trimmed_body="$(printf '%s' "$body" | LC_ALL=C awk -v uws="$unicode_ws" '
    function lstrip(s,   i, changed) {
        do {
            changed = 0
            if (match(s, /^[ \t\r\f\v]+/)) { s = substr(s, RLENGTH + 1); changed = 1 }
            for (i = 1; i <= nseq; i++) if (index(s, seqs[i]) == 1) { s = substr(s, length(seqs[i]) + 1); changed = 1 }
        } while (changed)
        return s
    }
    BEGIN { nseq = split(uws, seqs, "|") }
    { if (lstrip($0) ~ /^Repokit-/) next; lines[++n] = $0 }
    END { while (n > 0 && lstrip(lines[n]) == "") n--; for (i = 1; i <= n; i++) print lines[i] }')"
if [ -n "$trimmed_body" ]; then
    squash_body="${trimmed_body}

${trailers}"
else
    squash_body="$trailers"
fi

merge_out=""
if ! merge_out="$(gh pr merge "$number" --squash --delete-branch --match-head-commit "$merge_head" --body "$squash_body" 2>&1)"; then
    if [ "$(view state '.state // empty')" = "MERGED" ]; then
        printf '%s\n' "$merge_out"
        echo "pr-merge: PR #$number merged, but branch cleanup failed: $merge_out" >&2
    else
        printf '%s\n' "$merge_out" >&2
        exit 1
    fi
else
    if [ -n "$merge_out" ]; then
        printf '%s\n' "$merge_out"
    fi
fi

# #40.4: post-merge readback verifies the merge commit exists on GitHub.
merge_oid="$(view mergeCommit '.mergeCommit.oid // empty')"
if [ -z "$merge_oid" ] || [ "$merge_oid" = "null" ]; then
    echo "pr-merge: PR #$number merge returned, but post-merge readback found no merge commit. Fix: inspect gh pr view $number --json state,mergeCommit" >&2
    exit 1
fi
