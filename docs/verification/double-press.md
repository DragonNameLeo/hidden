# Verification: also open « on a double click or double press (#589)

On macOS 27, icons that do not fit in the menu bar go into macOS's own « button. This PR adds the setting Settings › General › "Also open « on a double click" (off by default, macOS 27 direct build). With it on, a second click on the arrow or a second press of the keyboard shortcut within the system double-click interval leaves the bar expanded and opens « with AXPress. The « pressed is the one under MenuBarAgent's `AXExtrasMenuBar`, the active menu bar on the Space shown there: MenuBarAgent keeps one « per display and Space, all of one display's at the same frame, so a search from the app element pressed the leftmost Space's « and nothing opened on other Spaces.

The maintainer's conditions in #589, and where each is shown:

| Condition | Shown by |
|---|---|
| 1. Behind a setting that is off by default | `SettingsWindowTests.test_doublePressRevealsSystemOverflow_isOffUnlessSet`; the screenshots below show the row off |
| 2. A single press or click stays instant | `DoublePressDetectorTests.testFirstPressIsSingle`; real menu bar B1, B2 and the recording |
| 3. « missing or AXPress failing: do nothing, one log line, no synthetic click | `SystemOverflowTests` (`...DoesNothingWhenNoButtonAppears`, `...DoesNotRetryWhenPressFails`); real menu bar C2 and D2 |
| 4. Unit tests for the timing and for a missing « | `DoublePressDetectorTests` (5 tests), `SystemOverflowTests` (the « tests below) |
| 5. A screen recording | Uploaded in the PR description |

## Green run

All runs on macOS 27.2.1, branch `feat/double-press` at `de6f3ad`.

Both schemes, full suite (the command CI runs):

```
Command: scripts/test.sh
Exit: 0
Output:
selection: full suite   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    4.4     27.2     31.6     971       0  ok
Hidden Bar App Store          4.9     13.7     18.6     627       0  ok
wall clock                                     31.9
Verdict: PASS
```

The test classes this PR adds to or changes, on their own (HiddenTests: `SettingsWindowTests` 29, `LocaleCoverageTests` 3, `SystemOverflowTests` 43; HiddenBarTests: `DoublePressDetectorTests` 5, `ExpandCollapseActionTests` 20, all passed):

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -only-testing:HiddenBarTests/DoublePressDetectorTests -only-testing:HiddenBarTests/ExpandCollapseActionTests -only-testing:HiddenTests/SystemOverflowTests -only-testing:HiddenTests/SettingsWindowTests -only-testing:HiddenTests/LocaleCoverageTests
Exit: 0
Output (the summary lines; per-test lines cut):
	 Executed 29 tests, with 0 failures (0 unexpected) in 3.638 (3.645) seconds
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.064 (0.065) seconds
	 Executed 43 tests, with 0 failures (0 unexpected) in 3.156 (3.173) seconds
	 Executed 75 tests, with 0 failures (0 unexpected) in 6.858 (6.884) seconds
** TEST SUCCEEDED **
Verdict: PASS
```

The new strings in every locale still parse:

```
Command: plutil -lint hidden/*.lproj/Localizable.strings
Exit: 0
Output:
15 files, each "OK" (list cut)
Verdict: PASS
```

Repo gates, run after this file was committed (`pr-shape` reads commits), with the PR's title and Bookkeeping line:

```
Command: CHECK_PR_TITLE='feat(status-bar): also open « on a double click or double press' CHECK_PR_BODY='Closes #589' bash scripts/check.sh
Exit: 0
Output:
owners: 49 paths, all have a row
secret-scan: 560 tracked files, no secret found
check-no-tenant-leak: PASS (552 tracked files, 0 leaks)
ok    title is a conventional commit subject
ok    proof: docs/verification/double-press.md has Exit, Output, Verdict: RED and a negative control
ok    board: body has a Closes #<n> line
ok    dashes: none in added lines
ok    shellcheck: no shell script changed
ok    evidence: the body links no evidence branch
ok    changelog: CHANGELOG.md adds tagged Unreleased entries
ok    mirror: neither AGENTS.md nor TEAM-WORKFLOW.md changed
pr-shape: 0 failed
check: all clear
(section headers cut)
Verdict: PASS
```

## Negative control

One break for each part the maintainer asked tests for, each run with `scripts/negctl.sh`: green, break, red, restore, green.

### Break the double-press timing

The detector's "within the interval" check is reversed.

```
Command: set -o pipefail; xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -only-testing:HiddenBarTests/DoublePressDetectorTests 2>&1 | grep -E "^Test case|TEST (SUCCEEDED|FAILED)|Executed [0-9]+ tests?"
Exit: 65
Output:
** TEST FAILED **
Test case 'DoublePressDetectorTests.testFirstPressIsSingle()' passed on 'My Mac - xctest (7896)' (0.001 seconds)
Test case 'DoublePressDetectorTests.testSecondPressAfterIntervalStartsOver()' failed on 'My Mac - xctest (7896)' (0.483 seconds)
Test case 'DoublePressDetectorTests.testSecondPressExactlyAtIntervalIsDouble()' failed on 'My Mac - xctest (7896)' (0.001 seconds)
Test case 'DoublePressDetectorTests.testSecondPressWithinIntervalIsDouble()' failed on 'My Mac - xctest (7896)' (0.001 seconds)
Test case 'DoublePressDetectorTests.testThirdPressIsSingleAgain()' failed on 'My Mac - xctest (7896)' (0.001 seconds)
Verdict: RED, as expected

Broke: sed -i '' 's/date.timeIntervalSince(pending) <= interval/date.timeIntervalSince(pending) > interval/' hidden/Features/StatusBar/ExpandCollapseAction.swift (changed: hidden/Features/StatusBar/ExpandCollapseAction.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

### Break the choice of «

`openWhenShown` searches the whole MenuBarAgent tree (`root`) again instead of the active menu bar (`openRoot`), as the fork's first version did. `test_openWhenShownPressesTheButtonUnderOpenRoot` lists another Space's closed « first at the same frame, as MenuBarAgent does, so this break presses the wrong one. The other five fail because they give the fake tree only as `openRoot`. "12 failures" counts failed assertions in these 6 tests.

```
Command: set -o pipefail; xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -only-testing:HiddenTests/SystemOverflowTests 2>&1 | grep -E "Test [Cc]ase .*failed \(|TEST (SUCCEEDED|FAILED)|Executed [0-9]+ tests?" | sort -u
Exit: 65
Output:
	 Executed 43 tests, with 12 failures (0 unexpected) in 14.566 (14.578) seconds
	 Executed 43 tests, with 12 failures (0 unexpected) in 14.566 (14.579) seconds
** TEST FAILED **
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownDoesNothingWhenShouldPressIsFalse]' failed (2.068 seconds).
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownDoesNotRetryWhenPressFails]' failed (2.308 seconds).
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownIgnoresAnOlderRequest]' failed (2.311 seconds).
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownPressesAButtonThatAppearsWithinTheWaitLimit]' failed (2.008 seconds).
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownPressesTheButtonUnderOpenRoot]' failed (2.020 seconds).
Test Case '-[HiddenTests.SystemOverflowTests test_openWhenShownPressesTheClosedButton]' failed (2.009 seconds).
Verdict: RED, as expected

Broke: sed -i '' 's/self.openRoot().flatMap/self.root().flatMap/' hidden/Features/SystemOverflow/SystemOverflowIndicator.swift (changed: hidden/Features/SystemOverflow/SystemOverflowIndicator.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

## Real menu bar

A MacBook Air (M2, notch) and an external display without a notch (the main display), macOS 27.2.1. With the icons hidden on this Mac, expanding overflows the MacBook's menu bar but fits on the external display. The build was the branch before the commit rewrite (`48577e8` in the old history); from there to `1025c49` only comments, the text of one log line and seven translations changed. The setting was on unless a row says otherwise; "quickly twice" means at the usual double-click speed.

| # | Action | Expected | Result |
|---|---|---|---|
| A1, A2 | Setting off: click the arrow, or press the shortcut, quickly twice | First press expands; the second is dropped by the 0.3 s guard (#247); « does not open | Pass |
| B1, B2 | One click on the arrow, collapsed and then expanded | Expands at once, then collapses at once | Pass |
| B3, B5 | Collapsed: double-click the arrow, or press the shortcut twice | Expands and « opens; the pointer does not move | Pass |
| B4, B6 | Expanded (« closed): the same | Ends expanded with « open | Pass |
| B7 | Shift-click the arrow quickly twice | « does not open | Pass |
| C1, C2 | On the display whose bar fits, double-click its arrow | Expands; no « opens on either display; after about 2 s one `SystemOverflow:` line | Pass |
| D1, D2 | Make each display active in turn, double-press the shortcut | MacBook active: its « opens. External display active: nothing opens on either display, and one more log line | Pass |
| E1 to E3 | Second desktop, then back to the first: double-click and double-press | « opens on each | Pass |

The log line from C2 (the wording then; now `SystemOverflow: no closed « in the active menu bar; it fits, or « is open already`):

```
Hidden Bar[29811:50677479] SystemOverflow: no closed « on the menu bar in use; it fits, or « is open already
```

When « opens on 27.2, the arrow turns into » and the icons that did not fit appear at the left end of the menu bar. The recording in the PR description is from a build of `de6f3ad`: one click each way, a double click, a single and a double press of ^⌥H, and a double press on the second desktop.

## UI proof

Drawn with the Debug-Direct `-settingsSnapshotDir` hook from `de6f3ad`, launched with `-AppleLanguages '(en)'` or `'(ja)'` and `-doublePressRevealsSystemOverflow NO`. The last argument only overrides the value read (argument domain), so the row shows its default; nothing is written to the preferences.

| | Light | Dark |
|---|---|---|
| English | ![General, English, light](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/double-press/general-light.png?raw=true) | ![General, English, dark](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/double-press/general-dark.png?raw=true) |
| Japanese | ![General, Japanese, light](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/double-press/general-ja-light.png?raw=true) | ![General, Japanese, dark](https://github.com/consolelabs/hidden/blob/1c9585ad3deee6be82bacc10dc733320f3b0f344/docs/verification/double-press/general-ja-dark.png?raw=true) |

## Not proven

- Only macOS 27.2.1 was run. On 27.0 MenuBarAgent refused AXPress on « (seen in the fork in September 2026, not re-run), so « does not open there and the log gets one line.
- A notched external display was not available.
- With a display other than the active one under the pointer, nothing opens on that display: « is taken from the active menu bar only. This is the intended behavior, checked in D2.
- `NSEvent.doubleClickInterval` is read once, so a change to the system's double-click speed applies after Hidden Bar restarts.
- On one boot the collapse took about 600 to 700 ms, so the second click of a double click landed during the collapse; the bar still ended expanded with « open. After a restart the collapse finished first. The cause was not looked into, and whether `develop` shows the same delay was not checked.
- The CI runners were not used; `scripts/test.sh` ran on the Mac above.
