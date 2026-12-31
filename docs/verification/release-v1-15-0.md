# Verification: release 1.15.0 build 27

Release prep only. The four fragments in `.changes/` move under `## [1.15.0] (2026-12-27)` in `CHANGELOG.md` and are deleted. `Hidden Bar.xcodeproj/project.pbxproj` moves to `MARKETING_VERSION = 1.15.0` and `CURRENT_PROJECT_VERSION = 27` in all eight build configurations. `docs/appstore/listing.json` gets a new `whatsNew`. No Swift, test or locale file changed. `hidden/AppIcon.icon/icon.json` gets one more fill per layer, for the clear and tinted looks only (section 5).

The App Store text names only what the App Store version has on macOS 13 to 26: the icon styles and the smaller app. The Icons tab is left out, because `SettingsTab.visibleTabs` shows it only in the direct build on macOS 27. The drag repair is left out for the same reason.

All runs below are on a live host, so only host-safe commands ran. App-hosted `HiddenTests` run in CI on both schemes.

## Green run

### 1. Release notes

Command: `bash scripts/release-notes.sh 1.15.0`
Exit: 0
Output:
```
### Added
- app: add Icon Composer app icon supporting macOS default, dark, clear (glass), and tinted styles.

### Changed
- app: the download and the installed app are a little smaller.

### Fixed
- native: on macOS 27 (direct build), with Pinned sections and the Always Hidden section both on, ...
- app: the Icons tab in Settings opens at once with a long list of apps.
```
Verdict: PASS (four fragments, four entries; one line cut here for length).

### 2. Version bump

Command: `for p in MARKETING_VERSION 'MARKETING_VERSION = 1.15.0;' CURRENT_PROJECT_VERSION 'CURRENT_PROJECT_VERSION = 27;'; do grep -c "$p" "Hidden Bar.xcodeproj/project.pbxproj"; done`
Exit: 0
Output:
```
8
8
8
8
```
Verdict: PASS (8 of 8 configurations).

### 3. Unit tests, both schemes

Command: `bash scripts/test.sh --unit-only`
Exit: 0
Output:
```
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   55.9     10.9     66.8     666       0  ok
Hidden Bar App Store         55.1      9.9     65.0     674       0  ok
```
Verdict: PASS.

### 4. Release scripts, offline

Command: `bash scripts/test-release-mas.sh; bash scripts/test-release.sh; bash scripts/test-publish-release.sh; python3 -I scripts/test-asc-release.py`
Exit: 0
Output:
```
test-release-mas: 25 passed, 0 failed
test-release: 64 passed, 0 failed, 0 skipped
test-publish-release: 43 passed, 0 failed
test-asc-release: 30 passed, 0 failed
```
Verdict: PASS.

### 5. Icon in the clear and tinted looks

The mark was faint there, because those looks used the grey fills of the light look. Each layer now has its own `tinted` fill, which macOS uses for clear and tinted. The old and the new file were rendered with `ictool` from Icon Composer at 512x512, in the macOS 26 and 27 designs, and compared pixel by pixel.

Command: `ictool AppIcon.icon --export-image --platform macOS --rendition <look> --design-generation <26|27> ...`, old against new
Exit: 0
Output:
```
26 Default max diff 0
26 Dark max diff 0
26 ClearLight max diff 227
26 ClearDark max diff 160
26 TintedLight max diff 245
26 TintedDark max diff 104
27 Default max diff 0
27 Dark max diff 0
```
Verdict: PASS (light and dark are the same pictures; clear and tinted changed).

Command: `bash scripts/size-budget "Hidden Bar.app"` (unsigned universal Release-Direct)
Exit: 0
Output:
```
size-budget: app 7568493 bytes (budget 7700000)
size-budget: ok
```
Verdict: PASS (448 bytes more than with the old icon file).

## Negative control

The release notes gate must refuse an untagged entry in the new section. The break strips the `app:` tag from one bullet.

Command: `bash scripts/negative-control.sh "bash scripts/release-notes.sh 1.15.0 >/dev/null" "sed -i '' 's/^- app: the download/- the download/' CHANGELOG.md"`
Exit: 1
Output:
```
release-notes: an entry in [1.15.0] has no tag (a lowercase word and a colon, for example: - app: ...)
```
Verdict: RED, as expected. The script restored `CHANGELOG.md` with git checkout; the tree was clean and the test green again (exit 0).
