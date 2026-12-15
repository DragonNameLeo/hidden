# Verification: a read without the always-hidden boundary no longer moves pinned sections

With Pinned sections and the Always Hidden section on (macOS 27, direct build), an app that starts while a restriction is held is read without the always-hidden separator, which is out of the bar then. That read can only tell that the icon is left of the arrow, but it was recorded as `hidden` in the observed sections. macOS often puts the new icon far left, in the Always Hidden section. After the user pinned the app Hidden in Settings › Icons, the next read from an unrestricted bar (after an Option-click) found it in the Always Hidden section, took the difference for a ⌘-drag, and moved the pinned choice to Always Hidden.

`PinnedSectionResolver.resolve` now takes `knowsAlwaysHidden`. The launch read and the drag read under a restriction pass `!alwaysHiddenEnabled`; the full read passes whether the separator frame was trusted. Without the boundary, `.hidden` means "left of the arrow": an observed section left of it is kept, one right of it is forgotten, and a move across the arrow keeps a pinned choice left of it. A section first seeded from the read itself is still recorded, so `testAFirstLaunchMisreadHealsAtTheNextGoodRead` keeps passing.

## Green run

Command: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -derivedDataPath <scratch> -only-testing:HiddenBarTests -resultBundlePath <scratch>/hbt.xcresult CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Exit: 0
Output:
** TEST SUCCEEDED **
xcresulttool summary: {'result': 'Passed', 'totalTestCount': 616, 'passedTests': 616, 'failedTests': 0, 'skippedTests': 0}
Verdict: PASS

## Negative control

Generated with `bash scripts/negctl.sh`, the "negative control": the fix is turned off by making every read count as knowing the boundary.

Command: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -derivedDataPath <scratch> -only-testing:HiddenBarTests/PinnedSectionsTests -only-testing:HiddenBarTests/AlwaysHiddenBoundaryTests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= 2>&1 | grep -E "Executed|failed|TEST (SUCCEEDED|FAILED)" | tail -6; test ${PIPESTATUS[0]} -eq 0
Exit: 1
Output:
** TEST FAILED **
Test case 'PinnedSectionsTests.testALaunchReadWithoutTheAlwaysHiddenBoundaryDoesNotTurnIntoADrag()' failed on 'My Mac - xctest (24182)' (0.157 seconds)
Test case 'PinnedSectionsTests.testAReadWithoutTheAlwaysHiddenBoundaryOnlySeesTheArrowSide()' failed on 'My Mac - xctest (24182)' (0.003 seconds)
Verdict: RED, as expected

Broke: sed -i '' 's/let leftOfArrowOnly = !knowsAlwaysHidden \&\& position == .hidden/let leftOfArrowOnly = false/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift (changed: hidden/Features/StatusBar/Layout/MenuBarLayout.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).

## Live check (macOS 27.2, menu bar set to auto-hide)

- Before: ziniao (`com.ziniao.fzzixun`) started while collapsed; its icon sat left of the always-hidden separator (Accessibility read: icon midX 887, separator midX 958, arrow 1256). Pinned Hidden in Settings › Icons, observed `hidden`. After one Option-click and collapse, `pinnedSections` held `2` (Always Hidden).
- After, with this build: pinned set back to Hidden; ⌘-dragged right of the separator, then collapsed. `pinnedSections` and `nativeVisibilityLastSections` both hold `1` for it, and the new log line names every section a full read changes.

## Not proven

- The launch read itself was not replayed on a live bar with this build: the unit tests drive the resolver with the read shapes taken from the log.
- A Settings › Icons edit still never moves the icon. An Option-click shows the icon where it sits until it is ⌘-dragged; that is unchanged.

## Rollback

Revert the commit. Nothing is migrated: `nativeVisibilityLastSections` only loses entries this change chose not to write.
