# Owners

## Rule

- Every script and workflow has one owner (CI-05).
- An owner is a GitHub login (`@login`) or a named agent. An agent owner also names a sponsor: the human who answers for that agent.
- The owner keeps it working, reviews changes to it, and retires it.
- A PR that adds a script or a workflow adds its row in the same PR.
- `bash scripts/check-owners.sh` fails CI when a tracked file under `scripts/`, `.githooks/` or `.github/workflows/` has no row, or a row has no owner.

## Repokit harness scripts

| Path | What it does | Owner | Sponsor |
|---|---|---|---|
| `scripts/agent-guard.sh` | Claude Code hook: block a bare gh pr merge, a push to default branch, and a commit on default branch | @tieubao | |
| `scripts/agent-lessons.sh` | Print the lesson index `.claude/memory/MEMORY.md` at session start | @tieubao | |
| `scripts/check-features-sync.sh` | Keep a features inventory true to the code when present | @tieubao | |
| `scripts/check-no-private-data.sh` | Fail when a tracked file holds a personal home path, personal email, or optional denylist match | @tieubao | |
| `scripts/check-no-tenant-leak.sh` | Deprecated wrapper for `scripts/check-no-private-data.sh`: prints a warning, then runs it | @tieubao | |
| `scripts/check-owners.sh` | Fail when a script, hook, or workflow has no owner row | @tieubao | |
| `scripts/check.sh` | Local pre-push check: owners, secret scan, private-data leak, doc gate, and PR shape | @tieubao | |
| `scripts/ci-summary.sh` | Say if a change touches the app, and judge a run of `ci.yml` | @tieubao | |
| `scripts/test-ci-summary.sh` | Self-test of ci-summary.sh | @tieubao | |
| `scripts/doc-gate.sh` | Doc freshness gate of a PR: runs `repokit doc-check --changed` over the diff when a trusted repokit is on PATH, else skips | @tieubao | |
| `scripts/doctor.sh` | Check local git, bash, gh, git hooks path, and hook exec bits; `--fix` enables hooks | @tieubao | |
| `scripts/negative-control.sh` | Negative control runner: test, break, require red, restore, require green | @tieubao | |
| `scripts/negctl.sh` | Deprecated wrapper for `scripts/negative-control.sh`: prints a warning, then runs it | @tieubao | |
| `scripts/pr-merge.sh` | Merge guard: squash-merge green, non-draft, conflict-free PRs; enforces harness/door checks | @tieubao | |
| `scripts/pr-shape.sh` | PR shape check: title, proof file and marker, issue link, dashes, shellcheck, changelog, layout, rule mirror | @tieubao | |
| `scripts/proof-index.sh` | Generate verification proof index from `docs/verification/*.md` so PRs never edit shared index lines | @tieubao | |
| `scripts/release-notes.sh` | Print release notes of one `CHANGELOG.md` section from tagged lines | @tieubao | |
| `scripts/secret-scan.sh` | Fail when a tracked file holds a secret value or credential file | @tieubao | |

## Hidden Bar build, test, and release scripts

| Path | What it does | Owner | Sponsor |
|---|---|---|---|
| `scripts/app-memory` | Print footprint and CPU of a built app copy | @tieubao | |
| `scripts/asc-release.py` | App Store Connect metadata and submission helper | @tieubao | |
| `scripts/hb-cmd` | Local CLI helper for interacting with Hidden Bar during testing | @tieubao | |
| `scripts/install-local.sh` | Build and install a local Hidden Bar copy for manual verification | @tieubao | |
| `scripts/pr-proof-check.sh` | Enforce UI screenshot/recording or no-UI-change checkbox on UI PRs | @tieubao | |
| `scripts/publish-release.sh` | Publish Direct GitHub release assets and Sparkle appcast | @tieubao | |
| `scripts/release-helper.swift` | Swift helper used during Direct release packaging and appcast generation | @tieubao | |
| `scripts/release-mas.sh` | Build and package Mac App Store archive | @tieubao | |
| `scripts/release.sh` | Build, sign, notarize, and archive Direct release | @tieubao | |
| `scripts/size-budget` | Fail a build over its size budget | @tieubao | |
| `scripts/test-asc-release.py` | Unit tests for `scripts/asc-release.py` | @tieubao | |
| `scripts/test-install-local.sh` | Tests for `scripts/install-local.sh` | @tieubao | |
| `scripts/test-pr-proof-check.sh` | Tests for `scripts/pr-proof-check.sh` | @tieubao | |
| `scripts/test-publish-release.sh` | Tests for `scripts/publish-release.sh` | @tieubao | |
| `scripts/test-release-mas.sh` | Tests for `scripts/release-mas.sh` | @tieubao | |
| `scripts/test-release.sh` | Tests for `scripts/release.sh` | @tieubao | |
| `scripts/test.sh` | Build and run Xcode tests for Direct and App Store schemes | @tieubao | |

## Diagnostic tools and test fixtures under `scripts/`

| Path | What it does | Owner | Sponsor |
|---|---|---|---|
| `scripts/fixtures/release/item-1.12.0.expected` | Expected Sparkle appcast item fixture for release tests | @tieubao | |
| `scripts/fixtures/release/notes-1.12.0.html` | Sample HTML release notes fixture for release tests | @tieubao | |
| `scripts/fixtures/release/payload.bin` | Synthetic binary payload fixture for signature tests | @tieubao | |
| `scripts/fixtures/release/payload.sig.b64` | Synthetic EdDSA signature fixture for release tests | @tieubao | |
| `scripts/fixtures/release/prior-1-nonl.xml` | Appcast fixture without trailing newline for release tests | @tieubao | |
| `scripts/fixtures/release/prior-1.xml` | Single-item prior appcast fixture for release tests | @tieubao | |
| `scripts/fixtures/release/prior-2.xml` | Two-item prior appcast fixture for release tests | @tieubao | |
| `scripts/fixtures/release/pub.b64` | Synthetic EdDSA public key fixture for release tests | @tieubao | |
| `scripts/fixtures/release/wrongkey.pub.b64` | Mismatched EdDSA public key fixture for negative signature tests | @tieubao | |
| `scripts/memory-soak/README.md` | Documentation for long-running memory soak harness | @tieubao | |
| `scripts/memory-soak/install` | Install memory soak sampling agent | @tieubao | |
| `scripts/memory-soak/sample` | Record periodic memory footprint samples for Hidden Bar | @tieubao | |
| `scripts/memory-soak/summarize` | Summarize memory soak samples into a report | @tieubao | |
| `scripts/memory-soak/test-heartbeat` | Verify memory soak heartbeat behavior | @tieubao | |
| `scripts/overflow-probe/README.md` | Documentation for macOS 27 menu bar overflow probe | @tieubao | |
| `scripts/overflow-probe/main.swift` | Source for macOS 27 menu bar overflow probe utility | @tieubao | |
| `scripts/overflow-probe/run.sh` | Build and run macOS 27 menu bar overflow probe | @tieubao | |

## Git hooks

| Path | What it does | Owner | Sponsor |
|---|---|---|---|
| `.githooks/pre-commit` | Refuse commits directly on the default branch | @tieubao | |
| `.githooks/pre-push` | Run `scripts/check.sh --static` before a push leaves the machine | @tieubao | |

## Workflows

| Path | What it does | Owner | Sponsor |
|---|---|---|---|
| `.github/workflows/ci.yml` | Build and test both Xcode schemes (Direct and App Store) on GitHub-hosted runners, when the app changed. "Build and test both schemes" always reports | @tieubao | |
| `.github/workflows/pr-proof.yml` | Run `scripts/pr-proof-check.sh` on pull requests targeting `develop` | @tieubao | |
| `.github/workflows/repokit-docs.yml` | Reconcile roadmap rows with issue state and run doc precheck on schedule or dispatch | @tieubao | |
| `.github/workflows/site-deploy.yml` | Upload the website to Cloudflare Pages and check it, started by hand from `develop` | @tieubao | |
| `.github/workflows/site-test.yml` | Test the website for a pull request that changes it | @tieubao | |
| `.github/workflows/repokit.yml` | Judge each pull request on `pull_request_target` with the settings of the base branch: shape, doc gate, owners, secrets, and private data | @tieubao | |
