# Verification: release scripts accept `## [<version>]` CHANGELOG headings

`scripts/release-notes.sh` reads `## [<version>]` headings. `scripts/release.sh` (`check_changelog`) and `scripts/publish-release.sh` (`changelog_section`) matched only `## v<version>`, so the v1.14.0 release (`## [1.14.0] (2026-12-18)`) refused with exit 2. Both now accept `## [<version>]` and legacy `## v<version>`, any suffix after a space, no version-prefix match (`1.14.01`, `1.14`). `changelog_section` stops at the next `## ` heading of either shape. Offline fixture tests only; no live release, tag or GitHub Release was touched.

## Red run: the new tests before the fix

The new tests were added first and run against the unfixed scripts.

```
Command: bash scripts/test-release.sh
Exit: 1
Output:
FAIL preflight-changelog-bracketed-heading
FAIL preflight-changelog-row-bracketed-legacy-missing: bracketed: release.sh: [4] CHANGELOG: FAIL: no '## v1.14.0' section
test-release: 62 passed, 2 failed, 0 skipped (failed: preflight-changelog-bracketed-heading preflight-changelog-row-bracketed-legacy-missing)
Verdict: RED
```

```
Command: bash scripts/test-publish-release.sh
Exit: 1
Output:
FAIL refuse-changelog-section-missing: no 'no '## [1.13.4]' or '## v1.13.4' heading' in: publish-release.sh: [preflight] CHANGELOG: REFUSED, no '## v1.13.4 (<date>)' heading in CHANGELOG.md at 4596656
FAIL refuse-changelog-version-prefix-only: (same old message)
FAIL refuse-changelog-bracketed-section-empty: (same old message, the bracketed heading was not seen)
FAIL dry-run-accepts-bracketed-heading: rc 2: publish-release.sh: [preflight] CHANGELOG: REFUSED, no '## v1.13.4 (<date>)' heading in CHANGELOG.md at 4596656
FAIL changelog-section-bracketed-then-legacy: 1.14.0 section:
test-publish-release: 38 passed, 5 failed
Verdict: RED
```

## Green run: after the fix

```
Command: bash scripts/test-release.sh
Exit: 0
Output:
PASS preflight-no-changelog
PASS preflight-changelog-bracketed-heading
PASS preflight-changelog-row-bracketed-legacy-missing
test-release: 64 passed, 0 failed, 0 skipped
Verdict: PASS
```

```
Command: bash scripts/test-publish-release.sh
Exit: 0
Output:
PASS refuse-changelog-section-missing
PASS refuse-changelog-section-empty
PASS refuse-changelog-version-prefix-only
PASS refuse-changelog-bracketed-section-empty
PASS dry-run-accepts-bracketed-heading
PASS changelog-section-bracketed-then-legacy
test-publish-release: 43 passed, 0 failed
Verdict: PASS
```

What the new cases cover:

| Case | Input | Expect |
|---|---|---|
| `changelog-section-bracketed-then-legacy` | `## [1.14.0] (2026-12-18)` then `## v1.13.4 (2026-11-23)` | 1.14.0 body stops at `## v1.13.4`; 1.13.4 body read; bare `## v1.13.4` stops at `## [1.13.3]`; `1.14` and `1.14.01` match nothing |
| `dry-run-accepts-bracketed-heading` | fixture CHANGELOG `## [1.13.4] (2026-11-23)` | dry run exit 0, plan body has only its own bullet |
| `refuse-changelog-version-prefix-only` | only `## [1.13.40]` and `## v1.13.40` | exit 2, "no '## [1.13.4]' or '## v1.13.4' heading" |
| `refuse-changelog-bracketed-section-empty` | empty `## [1.13.4]` section | exit 2, "section ... is empty" |
| `preflight-changelog-bracketed-heading` | `check_changelog` on both shapes | 1.14.0 and 1.13.4 found; 1.14, 1.13.5, 1.14.01 not |
| `preflight-changelog-row-bracketed-legacy-missing` | real `stage_preflight`, tools and tree stubbed | bracketed and legacy pass the CHANGELOG row; missing version exits 2 at that row |

## Against the real release CHANGELOG (PR 653 head)

```
Command: changelog_section 1.14.0 < CHANGELOG.md (PR 653 head 836f34c); check_changelog CHANGELOG.md 1.14.0
Exit: 0
Output:
### Added
- settings: Settings › General › "Also show hidden icons when you": ...
lines: 22
release.sh check_changelog 1.14.0 rc=0
Verdict: PASS
```

## Negative control

Run with `bash scripts/negative-control.sh "<test>" "<mutate>"` (green, break, red, restore, green).

Break 1: `changelog_section` in `scripts/publish-release.sh` matches only the legacy heading again (`!s && (at(b) || at(l))` became `!s && at(l)`).

```
Command: bash scripts/test-publish-release.sh
Exit: 1
Output:
test-publish-release: 41 passed, 2 failed (failed: dry-run-accepts-bracketed-heading changelog-section-bracketed-then-legacy)
Verdict: RED, as expected
```

Break 2: `check_changelog` in `scripts/release.sh` matches only `^## v$v` again.

```
Command: bash scripts/test-release.sh
Exit: 1
Output:
test-release: 62 passed, 2 failed, 0 skipped (failed: preflight-changelog-bracketed-heading preflight-changelog-row-bracketed-legacy-missing)
Verdict: RED, as expected
```

Both runs restored with git checkout; the tree was clean and each suite green again (exit 0).

## Gates

```
Command: bash -n scripts/release.sh scripts/publish-release.sh scripts/test-release.sh scripts/test-publish-release.sh
Exit: 0
Output:
(no output)
Verdict: PASS
```

```
Command: bash scripts/check.sh; bash scripts/secret-scan.sh; bash scripts/check-no-private-data.sh; bash scripts/check-owners.sh; repokit check
Exit: 0
Output:
check: all clear
secret-scan: 626 tracked files, no secret found
check-no-private-data: PASS (617 tracked files, 0 leaks)
owners: 54 paths, all have a row
Controls: 32 of 32 pass (profile public-app)
Level: M2 enforced
Verdict: PASS
```

```
Command: shellcheck --norc -S warning -- scripts/test-release.sh scripts/test-publish-release.sh scripts/release.sh scripts/publish-release.sh
Exit: 0
Output:
(no output)
Verdict: PASS
```

pr-shape requires a changed shell script to be clean at severity warning as a whole file. Both suites already carried SC2034 warnings (globals such as `VER`, `OUT`, `RELEASE_SH_SOURCE_ONLY` set for the sourced release scripts) and one SC2010 (`ls | grep` on fixed marker names). Each suite now has a file-wide `# shellcheck disable=SC2034` with that reason, and the SC2010 line a scoped disable. `repokit check` printed 0 warnings.
