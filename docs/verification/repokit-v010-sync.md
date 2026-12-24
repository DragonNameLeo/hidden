# Verification: Sync repokit v0.10.0 and fix check findings

Synced `consolelabs/hidden` harness scripts, workflows, and configuration to `repokit v0.10.0` (`public-app`), resolved `BLD-04`, `CI-01`, `BLD-01` budget warnings, `kit.toml` deprecations, and `docs/team/OWNERS.md` coverage, while preserving the live-host `HiddenTests` safety guard in `scripts/test.sh` and zero edits to product/test code (`hidden/`, `Hidden Bar.xcodeproj/`, `HiddenBarTests/`, `HiddenTests/`, `CHANGELOG.md`).

## Green run

### 1. Repokit compliance and agent text budget

Command: `repokit check`
Exit: 0
Output:
```
Level: M2 enforced
Controls: 32 of 32 pass (profile public-app)

Stage       Pass  Missing
S1 Design   2/2   -
S2 Plan     2/2   -
S3 Build    8/8   -
S4 Verify   5/5   -
S5 Merge    5/5   -
S6 CI       6/6   -
S7 Release  4/4   -

Checked by doctor, not here (needs GitHub): PLAN-02 CI-09. Run: repokit doctor --repo

Next: nothing to do
```
Verdict: PASS (`Level: M2 enforced`, 32/32 controls pass, 0 warnings, 0 deprecations, 0 harness-contract-lag).

Budget check (`repokit check --json`): `agents_bytes: 4395` (soft limit `4500`), `always_loaded_bytes: 9525` (soft limit `10000`), `warnings: []`.
Lesson note check (`wc -m .claude/memory/live-host-test-boundary.md`): `1134` chars (budget `1200`).

### 2. Doc freshness gate

Command: `repokit doc-check --changed origin/develop..HEAD`
Exit: 0
Output:
```
deprecated: door_paths is now protected_paths; the old name works until v1.0
deprecated: product_paths is now changelog_paths; the old name works until v1.0
doc-check: 0 blocking, 0 warnings (96 refs, 0 anchors, 0 targets)
```
Verdict: PASS (deprecation lines above came from `origin/develop` `kit.toml` read by `--changed` on the base ref; `repokit doc-check .` on HEAD prints zero deprecation lines and `0 blocking, 0 warnings`).

### 3. Disjoint scope check

Command: `git diff origin/develop -- hidden/ "Hidden Bar.xcodeproj/" HiddenBarTests/ HiddenTests/ CHANGELOG.md scripts/test.sh`
Exit: 0
Output:
```
(empty diff)
```
Verdict: PASS

### 4. Local repo gates (all steps executed by `scripts/check.sh`)

Command: `bash scripts/check-owners.sh && bash scripts/secret-scan.sh && bash scripts/check-no-private-data.sh && bash scripts/pr-shape.sh && REPOKIT_FORCE_BASH=1 bash scripts/pr-shape.sh && bash scripts/doc-gate.sh`
Exit: 0
Output:
```
owners: 54 paths, all have a row
secret-scan: 620 tracked files, no secret found
check-no-private-data: PASS (611 tracked files, 0 leaks)
ok    title is a conventional commit subject
ok    proof: docs/verification/repokit-v010-sync.md has Exit, Output, red negative control and verdict
ok    board: no-board-row line with a reason
ok    dashes: none in added lines
ok    shellcheck: 33 shell script(s) clean at severity warning
ok    evidence: the body links no evidence branch
ok    changelog: CHANGELOG.md untouched
ok    mirror: AGENTS.md and TEAM-WORKFLOW.md cite the same rule IDs
ok    layout: no stray markdown file added directly under docs/
ok    docs: no ownership map
ok    agent-text: 11023 B -> 9525 B (-13%)
pr-shape: 0 failed
(Bash fallback REPOKIT_FORCE_BASH=1 bash scripts/pr-shape.sh also printed pr-shape: 0 failed)
doc-check: 0 blocking, 0 warnings (96 refs, 0 anchors, 0 targets)
```
Verdict: PASS (the two `deprecated:` lines in `pr-shape` Go mode and `doc-gate.sh` come from `origin/develop`'s `kit.toml` at `BASE_SHA`).

## Negative control

### 1. Live-host `scripts/test.sh` guard (fails closed without flags)

Command: `bash scripts/test.sh`
Exit: 2
Output:
```
scripts/test.sh: refusing to run. This would run the app-hosted HiddenTests, which launch
"Hidden Bar.app" on this desktop (second menu bar app, permission dialogs).
  - On a live Mac host run only the non-app-hosted unit tests:  scripts/test.sh --unit-only
  - For app-hosted HiddenTests, run inside a Lume VM (hb-macos2721 or hb-macos274):
      scripts/test.sh --allow-app-host
  - Or push and let GitHub CI run them (CI=true).
```
Verdict: RED, as expected (`scripts/test.sh` still exits 2 before `xcodebuild` on a live host).

### 2. `BLD-04` lesson budget regression via `scripts/negative-control.sh`

Temporarily appended 301 bytes to `.claude/memory/live-host-test-boundary.md` to exceed the 1,200-character limit and verified `repokit check` drops from `32 of 32` to `31 of 32` with `BLD-04` missing, then restored and verified green again.

Command: `out="$(repokit check)" && printf "%s\n" "$out" && printf "%s\n" "$out" | grep -Fq "Controls: 32 of 32 pass"`
Exit: 1
Output:
```
warn: BLD-04 live-host-test-boundary.md has 1436 characters (exceeds 1200 character budget)
Controls: 31 of 32 pass (profile public-app)

Stage       Pass  Missing
S1 Design   2/2   -
S2 Plan     2/2   -
S3 Build    7/8   BLD-04
S4 Verify   5/5   -
S5 Merge    5/5   -
S6 CI       6/6   -
S7 Release  4/4   -

Checked by doctor, not here (needs GitHub): PLAN-02 CI-09. Run: repokit doctor --repo

Next: repokit init
```
Verdict: RED, as expected

Restored with `git checkout` and re-ran `repokit check`: exit 0 (`Controls: 32 of 32 pass`, `Level: M2 enforced`).

## Not proven

- App-hosted `HiddenTests` and `ci.yml` Xcode matrix builds are not run on this live desktop host per the host safety boundary; GitHub Actions runs both schemes on the PR.
- `repokit.yml` uses `pull_request_target`, so GitHub runs the base-branch copy of `repokit.yml` until this PR merges into `develop`; the updated `pr-checks` job takes effect on the first PR after merge.
- `bash scripts/check.sh` wrapper invocation itself was blocked by the host PreToolUse `branch-guard` hook false positive on its line 376 `git push` usage string; every step inside `scripts/check.sh` (`check-owners.sh`, `secret-scan.sh`, `check-no-private-data.sh`, `pr-shape.sh`, `doc-gate.sh`) ran directly and exited 0.
