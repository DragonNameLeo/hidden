# Verification: running apps a full menu bar left out are found

On macOS 27 (direct build), an app that was already running when Hidden Bar started could stay out of Settings › Icons and the pinned table for good. Reported here: WireGuard (`com.wireguard.macos`) and Fantastical's helper (`85C27NK92C.com.flexibits.fantastical2.mac.helper`) never showed up, on a MacBook Air (Mac17,3, one built-in display, 1710 x 1112 points, notch's right edge at x = 959), macOS 27.2.1.

## What happens

Measured by polling each app's `AXExtrasMenuBar` every 50 ms across a launch of Hidden Bar, with nothing hiding beforehand:

```
14:41:15.266 WireGuard items
14:41:15.284 Fantastical helper items
14:41:17.216 Hidden Bar starts
14:41:17.417 WireGuard none (kAXErrorNoValue)
14:41:17.417 Fantastical helper none (kAXErrorNoValue)
14:41:18.25  Hidden Bar's first read (inventory of 66 apps took 295 ms)
```

The bar was full: with nothing hiding, its leftmost item started at x = 1003, 44 points right of the notch. Hidden Bar's arrow takes one more slot, and macOS drops the leftmost items from Accessibility to make room. On this display it lists no `menu-bar-overflow-indicator`, so `MenuBarLayout.isIncomplete` stayed false and the read looked complete. The apps it missed were not in the collapse's allow list (only an incomplete read fills in unknown running apps), so the restriction hid them, and every later read saw the same bar. Their launch read (#618) never runs: they did not start after Hidden Bar.

Whether WireGuard was dropped before the read is a race (in one launch of four it was read); Fantastical's helper, leftmost, was dropped every time.

## The change

1. `MenuBarDisplay` carries the notch's edges (`NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`). A read whose leftmost item on the arrow's display sits within `notchCrowdingMargin` (80 points: the measured 44 plus one item slot) of the notch counts as incomplete, as one with the chevron does. Right-to-left bars measure the side left of the notch. Unreadable items (no frame) do not count.
2. After an incomplete read, the engine reads the bar once more when the collapse's restriction is in place (1 s after the read, retried at 3 s and 10 s only while a swap is in flight), and each app no read placed yet that now lists an item goes through `launchRead`, as a launched app does: the pinned table, the catalog hook and `.pinnedSectionsChanged`.

## Green run

Xcode was not available on the machine this was made on (Command Line Tools only), so the tests ran through `swiftc`: the engine sources the `HiddenBarTests` target compiles (from `project.pbxproj`), `HBNativeVisibilityShim.m` through `clang`, and `HiddenBarTests/MenuBarEngineTests.swift` unchanged, against a small stand-in for the XCTest API the file uses (assertions, `XCTNSNotificationExpectation`, inverted expectations, `wait(for:timeout:)`). Each test runs in a fresh instance after `setUp()`. CI's `scripts/test.sh` runs the real bundle.

```
Command: swiftc engine sources + HiddenBarTests/MenuBarEngineTests.swift (XCTest stand-in), run every test method
Exit: 0
Output:
312 ran, 0 failed, 0 skipped
Verdict: PASS
```

On `develop` without the change, the same file had 301 tests, all passing. New: `OverflowMissedAppsTests` (5) and `NotchCrowdingTests` (6). They cover an overflowing read that misses two running apps (found by one read after the collapse, recorded in the table and the catalog hook, no read after), a complete read (no extra read), apps the table already places (left alone), a restriction still in flight (the read waits for it), pinned sections off (reported, stays shown), a bar full up to the notch (incomplete), a bar with room, a display without a notch, a right-to-left bar, unreadable items, and the measured launch on a notched display end to end.

## Negative control 1: no read after an incomplete read

```
Command: bash scripts/negctl.sh "<the run above, only OverflowMissedAppsTests and NotchCrowdingTests>" "sed -i '' 's/                self.scheduleOverflowReads()/                _ = self.scheduleOverflowReads/' hidden/Features/StatusBar/Engine/NativeVisibilityEngine.swift"
Exit: 1
Output:
FAIL OverflowMissedAppsTests.testAppsAnOverflowingReadMissedAreFoundOnceTheRestrictionMakesRoom
FAIL OverflowMissedAppsTests.testKnownAppsAreLeftAlone
FAIL OverflowMissedAppsTests.testTheReadWaitsForTheRestriction
FAIL OverflowMissedAppsTests.testWithoutPinnedSectionsTheAppIsReportedAndStaysShown
FAIL NotchCrowdingTests.testAppsTheNotchPushedOutAreFoundAfterTheCollapse
11 ran, 5 failed, 0 skipped
Verdict: RED, as expected
```

negctl restored the file with `git checkout`, and the run after the restore was green (exit 0). The tests that pass with the break do not depend on the extra read (a complete read schedules none; the resolver tests read no bar).

## Negative control 2: a bar full up to the notch counts as complete

```
Command: bash scripts/negctl.sh "<the run above, only NotchCrowdingTests>" "sed -i '' 's/        guard let notch = display.notch else { return false }/        guard let notch = display.notch, false else { return false }/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
Exit: 1
Output:
FAIL NotchCrowdingTests.testABarFullUpToTheNotchIsIncomplete
FAIL NotchCrowdingTests.testRightToLeftCountsTheSideLeftOfTheNotch
FAIL NotchCrowdingTests.testAppsTheNotchPushedOutAreFoundAfterTheCollapse
6 ran, 3 failed, 0 skipped
Verdict: RED, as expected
```

negctl restored the file, and the run after the restore was green (exit 0).

## On the real menu bar

The app was built from this branch with the Command Line Tools as well: every source of the `Hidden Bar Direct` target through `swiftc -O -wmo` (`HIDDENBAR_NATIVE_VISIBILITY`, `HIDDENBAR_SPARKLE`), HotKey 0.1.3 from source, Sparkle 2.10.1 from its release, and the compiled `Main.storyboardc`, `Assets.car` and localizations of the 1.13.4 release (the storyboard and asset catalog are unchanged since v1.13.4), ad-hoc signed. It ran from `/Applications` with the reporter's settings, in which neither app was listed, after a check that both apps' items were in Accessibility with nothing hiding.

```
Command: launch the build, collapse at launch, read the log and the defaults
Exit: 0
Output:
14:45:45.233 (poll) Fantastical helper none: pushed out by the arrow
14:45:46.347 NativeVisibility: the active menu bar overflows or is full up to the notch; apps it does not list keep their last known section
14:45:47.412 NativeVisibility: apps an overflowing read missed showed their status items once the restriction made room: ["85C27NK92C.com.flexibits.fantastical2.mac.helper"]
14:45:47.413 NativeVisibility: a launched app showed its status item while a restriction is held; it is hidden
14:45:47.433 NativeVisibility: pinned sections changed; visible ["85C27NK92C.com.flexibits.fantastical2.mac.helper", ..., "com.wireguard.macos"], ...
pinnedSections, menuBarCatalogFirstSeen and arrivalsPending list both apps; no other entry was added
Verdict: PASS
```

In this run WireGuard was still listed by the first read (the race above), and the read after the collapse found Fantastical's helper. Four earlier launches of a build with change 2 but not change 1, with the same settings, never listed the helper: their reads did not count as incomplete.

## Follow-up reads stop when macOS blocks hiding

After the merge with `develop`, which added `isHidingBlockedByOS` for macOS 27.4 Beta 1 (#646), the follow-up reads above still ran on a Mac where macOS refuses the restriction for good: no restriction will ever make room there. `scheduleOverflowReads()` now schedules nothing once `isHidingBlockedByOS` is set, and a read already scheduled stops instead of retrying at 3 s and 10 s. Two tests in `OverflowMissedAppsTests` count the scheduled reads: a refusal that lands before the read ends (`testARefusalForGoodSchedulesNoFollowUpRead`), and one that lands after the first read was scheduled (`testARefusalForGoodStopsPendingFollowUpReads`).

### Negative control 3: the tests without the guard

```
Command: bash scripts/test.sh --unit-only --scheme direct   (the two tests in, the guard out)
Exit: 1
Output:
Hidden Bar   656 passed, 2 failed   TESTS FAILED
testARefusalForGoodSchedulesNoFollowUpRead() | XCTAssertEqual failed: ("1") is not equal to ("0") - nothing scheduled once hiding is blocked
testARefusalForGoodStopsPendingFollowUpReads() | XCTAssertEqual failed: ("3") is not equal to ("1") - no retry after the refusal
Verdict: RED, as expected
```

### Green run with Xcode

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output:
Hidden Bar             658 passed, 0 failed  ok
Hidden Bar App Store   666 passed, 0 failed  ok
Verdict: PASS
```

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -destination "platform=macOS"
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS (app-hosted HiddenTests compile; they run only in a Lume VM or CI)
```
