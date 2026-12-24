# Verification: release 1.14.0 build 26

Release prep only. The `## [Unreleased]` entries move under `## [1.14.0] (2026-12-18)` in `CHANGELOG.md`, two untagged bullets get a tag (`l10n:` and `notch:`), and `Hidden Bar.xcodeproj/project.pbxproj` moves to `MARKETING_VERSION = 1.14.0` and `CURRENT_PROJECT_VERSION = 26` in all eight build configurations. `changelog.d/` held no fragments besides `README.md`, so nothing was folded or deleted. No Swift, test, locale or App Store metadata file changed.

All runs below are on a live host, so only host-safe commands ran. App-hosted `HiddenTests` run in CI on both schemes.

## Green run

### 1. Release notes

Command: `bash scripts/release-notes.sh 1.14.0`
Exit: 0
Output:
```
### Added
- settings: Settings › General › "Also show hidden icons when you": "Wait before showing" ...
- l10n: Brazilian Portuguese (pt-BR) translation: every string, the app menu, ...
- l10n: Korean (ko) translation of every string and the app menu, ...
- status-bar: on macOS 27 (direct build), double-click the arrow or press the keyboard shortcut twice ...

### Fixed
- status-bar: hover-to-expand now reveals hidden icons in about 0.3 seconds. ...
- status-bar: keep the "Find a hidden icon" search palette and menu-bar popovers ...
- status-bar: keep auto-collapse pointer deferral, hover-to-expand, and reveal gestures ...
- autostart: adopt an existing macOS Login Items registration at launch ...
- native: on macOS 27 (direct build), an app that starts while icons are hidden now shows up ...
- clock: on macOS 27 (direct build), a click on the clock that lands while Hidden Bar is swapping ...
- notch: "Show Notch Items" (notch Macs, macOS 26 and earlier, direct build): the list opens at once. ...
- status-bar: the menu of the separator and of a right-click on the arrow opens in full ...
- notch: "Show Notch Items" lists the icons macOS left out for the notch, and only those. ...
- clock: on macOS 27 (direct build), a click on the clock in the top or bottom 4 points ...
- native: on macOS 27 (direct build), with Pinned sections on, the "macOS extras" row ...
- native: on macOS 27 (direct build), an app whose icon shows up long after the app starts ...
- native: on macOS 27 (direct build), with Pinned sections and the Always Hidden section on ...
- native: on macOS 27 (direct build), with the Always Hidden section on, the pause switch ...
- native: on macOS 27 (direct build), an app that was already running when Hidden Bar started ...
- native: on macOS 27.4 Beta 1 (direct build), when macOS refuses to let Hidden Bar hide icons ...
```
Verdict: PASS (23 lines, 4 Added and 16 Fixed entries, every entry tagged; lines cut here for length).

Before this PR, `bash scripts/release-notes.sh Unreleased` exited 1 with `an entry in [Unreleased] has no tag`.

### 2. Version bump

Command: `grep -c 'MARKETING_VERSION = 1.14.0;' "Hidden Bar.xcodeproj/project.pbxproj"; grep -c 'CURRENT_PROJECT_VERSION = 26;' "Hidden Bar.xcodeproj/project.pbxproj"; grep -c '1\.13\.4\|= 25;' "Hidden Bar.xcodeproj/project.pbxproj"`
Exit: 0
Output:
```
8
8
0
```
Verdict: PASS (8 of 8 configurations before and after; no old value left).

### 3. Locale files

Command: `plutil -lint hidden/*.lproj/*.strings`
Exit: 0
Output:
```
29 files, every line ends ": OK"
```
Verdict: PASS.

### 4. Unit tests, both schemes

Command: `bash scripts/test.sh --unit-only`
Exit: 0
Output:
```
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   68.1     32.9    101.0     662       0  ok
Hidden Bar App Store         66.0     31.3     97.3     670       0  ok
```
Verdict: PASS.

### 5. Repo gates

Command: `repokit check`
Exit: 0
Output:
```
Level: M2 enforced
Controls: 32 of 32 pass (profile public-app)
Next: nothing to do
```
Verdict: PASS (`repokit check --json` reports `warnings: []`).

Command: `bash scripts/secret-scan.sh; bash scripts/check-no-private-data.sh; bash scripts/check-owners.sh`
Exit: 0
Output:
```
secret-scan: 626 tracked files, no secret found
check-no-private-data: PASS (617 tracked files, 0 leaks)
owners: 54 paths, all have a row
```
Verdict: PASS.

## Negative control

The release notes gate must refuse an untagged entry in the new section. The break strips the `l10n:` tag from the Korean bullet.

Command: `bash scripts/negative-control.sh "bash scripts/release-notes.sh 1.14.0 >/dev/null" "sed -i '' 's/^- l10n: Korean/- Korean/' CHANGELOG.md"`
Exit: 1
Output:
```
release-notes: an entry in [1.14.0] has no tag (a lowercase word and a colon, for example: - app: ...)
```
Verdict: RED, as expected. The script restored `CHANGELOG.md` with git checkout; the tree was clean and the test green again (exit 0).
