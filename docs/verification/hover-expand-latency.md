# Verification: hover-to-expand reveals the bar quickly

With "Rest the pointer on the menu bar" on, resting the pointer on the menu bar could take well over a second to reveal the hidden icons, or not reveal them until the pointer moved again.

## Root causes (on `develop` 6e69958)

| # | Where | Defect |
|---|---|---|
| 1 | `hidden/Features/StatusBar/StatusBarController.swift`, `syncHoverToExpand()` | Only `NSEvent.addGlobalMonitorForEvents(.mouseMoved)` was installed. A global monitor gets no events for the app's own windows, so a pointer arriving on the arrow or a separator never started the dwell timer; the bar expanded only after the pointer moved onto another app's part of the bar. |
| 2 | same function | The dwell timer was created with `Timer.scheduledTimer`, which runs in the default run loop mode only, so it stalls while the run loop is in event tracking mode. |
| 3 | same function | The dwell was 0.5 s on top of the above. |

## The fix

- A local `.mouseMoved` monitor next to the global one; both call one handler, `handleHoverMouseMoved()`. Both are removed when the preference is turned off and in `deinit`.
- The dwell timer is added to `RunLoop.main` in `.common` modes.
- The dwell is read from `Preferences.hoverToExpandDelay`: 0.3 s by default, set from the "Wait before showing" popup in Settings › General (see Settings rows) or to any value from 0 to 5 s with `defaults write com.dwarvesv.minimalbar hoverToExpandDelay -float <s>`. 0 expands on the first move into the bar, with no timer. A value out of range or of the wrong type reads as the default.
- The default lives in `HoverDelayChoice.defaultDelay` (0.3 s), a pure value that `HiddenBarTests` compiles; `Preferences.defaultHoverToExpandDelay` reads it.
- When the dwell timer fires it checks `Preferences.hoverToExpand` again. The monitors stay installed while `collapseWhenPointerLeaves` is on, so turning hover to expand off during a dwell no longer lets the stale timer expand the bar.
- Unit tests: `HoverPointerPreferenceTests` in `HiddenTests/RevealSettingsTests.swift` (unset, 0, in range, out of range and wrong type, setter posts `prefsChanged`). `Preferences` and `UserDefaults.Key` are compiled only into the app, so these tests sit in the app-hosted `HiddenTests` bundle, in an existing file so the Xcode project file is untouched.
- With the default, a pointer passing through the bar still does not expand it: the timer is cancelled on the first move out of the band, and the band is checked again when the timer fires.

## Collapse when the pointer leaves

- New option, off by default: `collapseWhenPointerLeaves` (Bool), the "Hide when the pointer leaves the menu bar" switch in Settings › General (see Settings rows). The grace, `collapseWhenPointerLeavesDelay` (0 to 5 s, default 0), has no Settings row and is set with `defaults write` only.
- On a move out of the menu bar band with the bar expanded, the bar collapses through the same path as `hideOffMenuBar` (`userChangedBar()` then `collapseMenuBar()`), only if the pointer has been on the bar since the expand (`pointerVisitedBarSinceExpand`, set in `expandMenubar()`), so a keyboard expand with the pointer elsewhere is not closed by the next move.
- It waits while `isShowingOwnMenu` or `defersCollapseApartFromPointer` holds (Settings window, arrivals prompt, Notification Center, palette, a popup from an icon), retrying every 0.5 s rather than on every move, so the window list is not read per mouse event.
- The mouse monitors are installed when either hover to expand or this option is on.
- Each visit to the bar allows one collapse: `pointerVisitedBarSinceExpand` is cleared just before `collapseMenuBar()`. The native collapse is async and macOS can refuse it, so `isCollapsed` can stay false; without the reset, every move off the bar would read the window list and call collapse again.
- Turning one of the two options off while the other stays on cancels that option's pending timer at once (`syncHoverToExpand()`), and the dwell timer also checks `Preferences.hoverToExpand` when it fires.
- Unit tests: `HoverPointerPreferenceTests` in `HiddenTests/RevealSettingsTests.swift` (off by default, round trip, grace in and out of range).

## Settings rows

- Settings › General, section "Also show hidden icons when you", under "Rest the pointer on the menu bar": a "Wait before showing" popup (`HoverDelayChoice.delays`: Instantly, 0.1, 0.2, 0.3, 0.5, 1 s; titles from `MeasurementFormatter`, so only "Instantly" is a new string), disabled while hover to expand is off, and a "Hide when the pointer leaves the menu bar" switch with the caption "Waits while a menu from an icon is open."
- A value set from the command line that is not in the list selects the nearest row and is not rewritten until the user picks one.
- Four new strings, in all 15 `Localizable.strings` tables (`LocaleCoverageTests`). The word for "icon" follows each table's existing term.
- Unit tests: `HoverDelayChoiceTests` in `HiddenBarTests/SettingsModelTests.swift` (default offered, row per value, nearest row, titles). In `HiddenTests/SettingsWindowTests.swift`, `test_hoverDelayPopup_writesItsKeyAndFollowsHover` and `test_collapseWhenPointerLeavesSwitch_inEveryBuild` drive both controls in the direct and App Store builds, and `collapseWhenPointerLeaves` joins the switches `test_everyOldSwitch_stillWritesItsKey` clicks.
- Screenshots of the section (light, dark, German) are in `docs/verification/hover-expand-latency/` and the PR description.

## Checks

Unit tests, both schemes, `HiddenBarTests` only (no app host, never launches `Hidden Bar.app`):

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output:
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   16.7     17.9     34.6     662       0  ok
Hidden Bar App Store         16.5     16.9     33.4     670       0  ok
wall clock                                     34.8
Verdict: PASS
```

The app-hosted `HiddenTests` (`HoverPointerPreferenceTests`, the two new `SettingsWindowTests`) compile without running. Only the direct scheme holds `HiddenTests`; the App Store scheme compiles `HiddenBarTests`:

```
Command: nice -n 10 xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -destination "platform=macOS"
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

```
Command: nice -n 10 xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -destination "platform=macOS"
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

### Negative control

Run with `bash scripts/negctl.sh`. Broke one thing: put the default wait back to the old 0.5 s. `HoverDelayChoiceTests.testTheDefaultAndZeroAreOffered` failed in both schemes. One line cut (the local results path).

```
Command: bash scripts/test.sh --unit-only
Exit: 1
Output:
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    9.8     28.4     38.2     648       1  TESTS FAILED (direct-test.log)
Hidden Bar App Store          7.7     30.6     38.3     656       1  TESTS FAILED (appstore-test.log)
wall clock                                     38.6
Test case 'HoverDelayChoiceTests.testTheDefaultAndZeroAreOffered()' failed on 'My Mac - xctest (60730)' (4.964 seconds)
Test case 'HoverDelayChoiceTests.testTheDefaultAndZeroAreOffered()' failed on 'My Mac - xctest (65703)' (2.399 seconds)
Verdict: RED, as expected

Broke: sed -i '' 's/static let defaultDelay: TimeInterval = 0.3/static let defaultDelay: TimeInterval = 0.5/' hidden/Features/Settings/SettingsModel.swift (changed: hidden/Features/Settings/SettingsModel.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

Repo gates. `bash scripts/check.sh` is blocked on this host by a local hook that matches a `git push` hint it prints, so its steps ran one by one (`check-features-sync.sh` is skipped, as in `check.sh`, because `docs/FEATURES.md` does not exist). `pr-shape.sh` ran with this PR's title, body and merge base:

```
Command: bash scripts/check-owners.sh && bash scripts/secret-scan.sh && bash scripts/check-no-tenant-leak.sh
Exit: 0
Output:
owners: 49 paths, all have a row
secret-scan: 580 tracked files, no secret found
check-no-tenant-leak: PASS (572 tracked files, 0 leaks)
Verdict: PASS
```

```
Command: BASE_SHA=<merge base> HEAD_SHA=<head> PR_TITLE=<title> PR_BODY=<body> bash scripts/pr-shape.sh
Exit: 0
Output:
ok    title is a conventional commit subject
ok    proof: docs/verification/hover-expand-latency.md has Exit, Output, Verdict: RED and a negative control
ok    dashes: none in added lines
ok    changelog: CHANGELOG.md adds tagged Unreleased entries
pr-shape: 0 failed
Verdict: PASS
```

The 4 new strings are in all 15 `Localizable.strings` tables.

## Hand check

On a build of this branch, installed on macOS 15.7.7 with `hoverToExpandDelay` 0 and `collapseWhenPointerLeaves` true: see the PR description for what was tried.

## Not proven

- The app-hosted `HiddenTests`, including `HoverPointerPreferenceTests` and the two new `SettingsWindowTests`, were compiled but not run here: they launch `Hidden Bar.app`, so they run only in CI or a Lume VM (VER-01). CI on this PR runs them.
- No unit test drives `NSEvent` monitors or the timers, so the timing (0.3 s dwell, the hover-off guard on the dwell timer, the pointer-left collapse) is shown by code review and the hand check, not by a test.
